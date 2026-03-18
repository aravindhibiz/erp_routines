/*
================================================================================
  Procedure : SNOWFLAKE_LEARNING_DB.PUBLIC.CLOSE_SHORT_WORK_ORDER
  Purpose   : Close Short a Work Order without generating inventory,
              receipt, or financial transactions.
  Input     : P_WORK_ORDER_IDENTIFIER (VARCHAR) - Work Order Name or Number
  Output    : VARIANT (JSON structured response with status, message, details)

  Spec Ref  : Work Order Close Short – Functional Specification
  Version   : 3.0 – Adapted for SNOWFLAKE_LEARNING_DB.PUBLIC schema
================================================================================
  Valid Work Order Statuses (reference):
    Planned | Firm | Allocated | Ready for activity |
    Pick List records generated | Partial Receipt | Receipt completed | Closed
================================================================================
  Close-Short Eligible Statuses:
    'Pick List records generated' (Level 5)  → QTY_REQUIRED__C set to 0
    'Receipt completed'           (Level 7)  → QTY_REQUIRED__C set to QUANTITY_ACCEPTED__C
================================================================================
*/

CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.CLOSE_SHORT_WORK_ORDER(
    "P_WORK_ORDER_IDENTIFIER" VARCHAR
)
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    -- Work Order Header fields (from GET_WORK_ORDER_DETAILS)
    V_WO_ID             VARCHAR;
    V_WO_STATUS         VARCHAR;
    V_WO_CLOSED         BOOLEAN;
    V_QTY_REQUIRED      NUMBER(12,2);
    V_QTY_ACCEPTED      NUMBER(16,6);

    -- Close-short specific field (not in helper)
    V_CLOSE_SHORT       BOOLEAN;

    -- Counters for affected rows
    V_COMP_COUNT        INTEGER DEFAULT 0;
    V_OP_COUNT          INTEGER DEFAULT 0;

    -- Concurrency recheck
    V_RECHECK_CLOSE_SHORT BOOLEAN;

    -- Timestamps
    V_CURRENT_TS        TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ;
    V_CURRENT_DT        DATE          DEFAULT CURRENT_DATE();

    -- Helper procedure response
    V_RESPONSE_JSON     VARCHAR;
    V_PARSED_JSON       VARIANT;
    V_STATUS            VARCHAR;
    V_MESSAGE           VARCHAR;

BEGIN

    BEGIN TRANSACTION;

    -- =========================================================================
    -- PRECONDITION 1: Work Order exists (via helper procedure)
    -- =========================================================================
    CALL GET_WORK_ORDER_DETAILS(:P_WORK_ORDER_IDENTIFIER) INTO :V_RESPONSE_JSON;

    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS      := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE     := V_PARSED_JSON:"message"::VARCHAR;

    IF (V_STATUS = ''SUCCESS'') THEN
        V_WO_ID        := V_PARSED_JSON[''data''][''work_order_id'']::VARCHAR;
        V_WO_STATUS    := V_PARSED_JSON[''data''][''status'']::VARCHAR;
        V_QTY_REQUIRED := V_PARSED_JSON[''data''][''quantity_required'']::NUMBER;
        V_QTY_ACCEPTED := V_PARSED_JSON[''data''][''quantity_accepted__c'']::NUMBER;
        V_WO_CLOSED    := V_PARSED_JSON[''data''][''wo_closed'']::BOOLEAN;
    ELSE
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           COALESCE(:V_MESSAGE, ''Work Order does not exist or is deleted.''),
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER
        );
    END IF;

    IF (V_WO_ID IS NULL) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order not found or has been deleted.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER
        );
    END IF;

    -- =========================================================================
    -- Fetch CLOSE_SHORT_WO__C (not returned by GET_WORK_ORDER_DETAILS)
    -- =========================================================================
    SELECT CLOSE_SHORT_WO__C
    INTO   :V_CLOSE_SHORT
    FROM   WORK_ORDER__C
    WHERE  ID = :V_WO_ID
      AND  ISDELETED = FALSE;

    -- =========================================================================
    -- PRECONDITION 2: Work Order is active (not Closed)
    -- =========================================================================
    IF (V_WO_STATUS = ''Closed'') THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order is already Closed.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''current_status'',    :V_WO_STATUS
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 3: Work Order is not already flagged as closed
    -- =========================================================================
    IF (V_WO_CLOSED = TRUE) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order is already marked as closed (WO_CLOSED__C = TRUE).'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''wo_closed__c'',      :V_WO_CLOSED
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 4: Work Order has not already been closed short
    -- =========================================================================
    IF (V_CLOSE_SHORT = TRUE) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order has already been closed short.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''close_short_wo__c'', :V_CLOSE_SHORT
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 5: Status must be eligible for Close Short
    --   Valid: ''Pick List records generated'' (Level 5)
    --          ''Receipt completed''           (Level 7)
    -- =========================================================================
    IF (V_WO_STATUS NOT IN (''Pick List records generated'', ''Receipt completed'')) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order Status is not eligible for Close Short. Must be "Pick List records generated" or "Receipt completed".'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''current_status'',    :V_WO_STATUS
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 6: QUANTITY_ACCEPTED__C validation (Receipt completed only)
    -- =========================================================================
    IF (V_WO_STATUS = ''Receipt completed'') THEN

        IF (V_QTY_ACCEPTED IS NULL) THEN
            ROLLBACK;
            RETURN OBJECT_CONSTRUCT(
                ''status'',            ''ERROR'',
                ''message'',           ''QUANTITY_ACCEPTED__C is NULL. Cannot close short without accepted quantity at Receipt stage.'',
                ''work_order_number'', :P_WORK_ORDER_IDENTIFIER
            );
        END IF;

        IF (V_QTY_ACCEPTED > V_QTY_REQUIRED) THEN
            ROLLBACK;
            RETURN OBJECT_CONSTRUCT(
                ''status'',             ''ERROR'',
                ''message'',            ''QUANTITY_ACCEPTED__C exceeds QTY_REQUIRED__C. Data inconsistency detected.'',
                ''work_order_number'',  :P_WORK_ORDER_IDENTIFIER,
                ''qty_accepted'',       :V_QTY_ACCEPTED,
                ''qty_required'',       :V_QTY_REQUIRED
            );
        END IF;

    END IF;

    -- =========================================================================
    -- STEP 1: Update Work Order Header
    --   CASE A: ''Pick List records generated'' → QTY_REQUIRED = 0
    --   CASE B: ''Receipt completed''           → QTY_REQUIRED = QTY_ACCEPTED
    -- =========================================================================
    IF (V_WO_STATUS = ''Pick List records generated'') THEN

        UPDATE WORK_ORDER__C
        SET    QTY_REQUIRED__C    = 0,
               STATUS__C          = ''Closed'',
               CLOSE_SHORT_WO__C  = TRUE,
               WO_CLOSED__C       = TRUE,
               CLOSED_DATE__C     = :V_CURRENT_DT,
               LASTMODIFIEDDATE   = :V_CURRENT_TS,
               LASTMODIFIEDBYID   = CURRENT_USER(),
               SYSTEMMODSTAMP     = :V_CURRENT_TS
        WHERE  ID = :V_WO_ID
          AND  ISDELETED = FALSE;

    ELSEIF (V_WO_STATUS = ''Receipt completed'') THEN

        UPDATE WORK_ORDER__C
        SET    QTY_REQUIRED__C    = :V_QTY_ACCEPTED,
               STATUS__C          = ''Closed'',
               CLOSE_SHORT_WO__C  = TRUE,
               WO_CLOSED__C       = TRUE,
               CLOSED_DATE__C     = :V_CURRENT_DT,
               LASTMODIFIEDDATE   = :V_CURRENT_TS,
               LASTMODIFIEDBYID   = CURRENT_USER(),
               SYSTEMMODSTAMP     = :V_CURRENT_TS
        WHERE  ID = :V_WO_ID
          AND  ISDELETED = FALSE;

    END IF;

    -- =========================================================================
    -- CONCURRENCY SAFEGUARD: Recheck CLOSE_SHORT_WO__C after update
    -- =========================================================================
    SELECT CLOSE_SHORT_WO__C
    INTO   :V_RECHECK_CLOSE_SHORT
    FROM   WORK_ORDER__C
    WHERE  ID = :V_WO_ID
      AND  ISDELETED = FALSE;

    IF (V_RECHECK_CLOSE_SHORT IS NULL OR V_RECHECK_CLOSE_SHORT = FALSE) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Concurrency conflict: Work Order header update did not apply. Another session may have modified this record.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER
        );
    END IF;

    -- =========================================================================
    -- STEP 2: Component Closure
    --   Update all active components linked to the Work Order.
    -- =========================================================================
    SELECT COUNT(*)
    INTO   :V_COMP_COUNT
    FROM   WORK_ORDER_COMPONENTS__C
    WHERE  WORK_ORDERID__C = :V_WO_ID
      AND  ISDELETED = FALSE;

    UPDATE WORK_ORDER_COMPONENTS__C
    SET    COMPONENT_STATUS__C = ''Closed'',
           LASTMODIFIEDDATE    = :V_CURRENT_TS,
           LASTMODIFIEDBYID    = CURRENT_USER(),
           SYSTEMMODSTAMP      = :V_CURRENT_TS
    WHERE  WORK_ORDERID__C = :V_WO_ID
      AND  ISDELETED = FALSE;

    -- =========================================================================
    -- STEP 3: Operation Actual Adjustment
    --   Set QUANTITY_COMPLETED__C = V_QTY_ACCEPTED
    --   Set ACTUAL_COMPLETION_DATE__C = Current Date
    -- =========================================================================
    SELECT COUNT(*)
    INTO   :V_OP_COUNT
    FROM   WORK_ORDER_OPERATION_ACTUAL__C
    WHERE  WORK_ORDER_ID__C = :V_WO_ID
      AND  ISDELETED = FALSE;

    UPDATE WORK_ORDER_OPERATION_ACTUAL__C
    SET    QUANTITY_COMPLETED__C     = :V_QTY_ACCEPTED,
           ACTUAL_COMPLETION_DATE__C = :V_CURRENT_DT,
           LASTMODIFIEDDATE          = :V_CURRENT_TS,
           LASTMODIFIEDBYID          = CURRENT_USER(),
           SYSTEMMODSTAMP            = :V_CURRENT_TS
    WHERE  WORK_ORDER_ID__C = :V_WO_ID
      AND  ISDELETED = FALSE;

    -- =========================================================================
    -- STEP 4: Deactivate Work Order Operations
    --   Set OPERATION_ACTIVE__C = FALSE for all operations
    -- =========================================================================
    UPDATE WORK_ORDER_OPERATION__C
    SET    OPERATION_ACTIVE__C = FALSE,
           OPERATION_STATUS__C = ''Complete'',
           LASTMODIFIEDDATE    = :V_CURRENT_TS,
           LASTMODIFIEDBYID    = CURRENT_USER(),
           SYSTEMMODSTAMP      = :V_CURRENT_TS
    WHERE  WORK_ORDER_ID__C = :V_WO_ID
      AND  ISDELETED = FALSE;

    -- =========================================================================
    -- COMMIT TRANSACTION
    -- =========================================================================
    COMMIT;

    -- =========================================================================
    -- SUCCESS RESPONSE
    -- =========================================================================
    RETURN OBJECT_CONSTRUCT(
        ''status'',                    ''SUCCESS'',
        ''message'',                   ''Work Order closed short successfully.'',
        ''work_order_number'',         :P_WORK_ORDER_IDENTIFIER,
        ''work_order_id'',             :V_WO_ID,
        ''previous_status'',           :V_WO_STATUS,
        ''new_status'',                ''Closed'',
        ''qty_required_before'',       :V_QTY_REQUIRED,
        ''qty_required_after'',        IFF(:V_WO_STATUS = ''Pick List records generated'', 0, :V_QTY_ACCEPTED),
        ''components_closed'',         :V_COMP_COUNT,
        ''operation_actuals_updated'', :V_OP_COUNT
    );

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Unexpected error during Close Short processing.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''error_code'',        SQLCODE,
            ''error_message'',     SQLERRM
        );
END;
';

-- =============================================================================
-- Example Calls
-- =============================================================================
-- CALL SNOWFLAKE_LEARNING_DB.PUBLIC.CLOSE_SHORT_WORK_ORDER('WO-000301');
-- CALL CLOSE_SHORT_WORK_ORDER('WO-000301');