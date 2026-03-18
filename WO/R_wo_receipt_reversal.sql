CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.WORK_ORDER_RECEIPT_REVERSAL("P_WORK_ORDER_IDENTIFIER" VARCHAR, "P_LOCATION_IDENTIFIER" VARCHAR, "P_TRANSACTION_DATE" DATE, "P_QTY_TO_REVERSE" NUMBER(16,6), "P_LOT_NO" VARCHAR DEFAULT null, "P_SERIAL_NO" VARCHAR DEFAULT null, "P_REVERSAL_REASON" VARCHAR DEFAULT null)
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    -- =========================================================================
    -- Work Order Header fields (from GET_WORK_ORDER_DETAILS)
    -- =========================================================================
    V_WO_ID                 VARCHAR;
    V_WO_STATUS             VARCHAR;
    V_WO_CLOSED             BOOLEAN;
    V_QTY_REQUIRED          NUMBER(12,2);
    V_QTY_ACCEPTED          NUMBER(16,6);
    V_INVENTORY_ITEM        VARCHAR;
    V_WO_PROJECT_ID         VARCHAR;
    V_WO_TOTAL_COST         NUMBER(12,2);
    V_PARENT_ITEM           VARCHAR;
    V_DIVISION_ID           VARCHAR;
    V_COMPANY_ID            VARCHAR;
    V_LOCATION_ID           VARCHAR;

    -- =========================================================================
    -- Computed values
    -- =========================================================================
    V_NEW_QTY_ACCEPTED      NUMBER(16,6);
    V_NEW_QTY_IN_PROGRESS   NUMBER(16,6);
    V_NEW_STATUS            VARCHAR;
    V_UNIT_COST             NUMBER(18,2);
    V_EXTENDED_COST         NUMBER(18,2);
    V_DEBIT_AMOUNT          NUMBER(18,2);
    V_CREDIT_AMOUNT         NUMBER(18,2);

    -- =========================================================================
    -- Ledger / GL fields
    -- =========================================================================
    V_CREDIT_ACCOUNT        VARCHAR;
    V_DEBIT_ACCOUNT         VARCHAR;
    V_TRANSACTION_SUB_ID    VARCHAR;
    V_GL_PERIOD_ID          VARCHAR;
    V_GL_YEAR_ID            VARCHAR;

    -- =========================================================================
    -- Inventory check
    -- =========================================================================
    V_INV_RECORD_EXISTS     BOOLEAN DEFAULT FALSE;
    V_INV_RECORD_ID         VARCHAR;
    V_INV_CURRENT_QTY       NUMBER(16,6);
    V_ITEM_PROJECT_EXISTS   NUMBER;

    -- =========================================================================
    -- Cost method / costing variables
    -- =========================================================================
    V_COST_METHOD           VARCHAR;
    V_STD_COST              NUMBER(18,6);
    V_IP_CURRENT_AVG_COST   NUMBER(18,6);
    V_IP_CURRENT_TOTAL_COST NUMBER(18,5);
    V_IP_NEW_TOTAL_COST     NUMBER(18,5);
    V_IP_NEW_AVG_COST       NUMBER(18,6);

    -- =========================================================================
    -- Effective project
    -- =========================================================================
    V_EFFECTIVE_PROJECT_ID  VARCHAR;

    -- =========================================================================
    -- Timestamps
    -- =========================================================================
    V_CURRENT_TS            TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ;

    -- =========================================================================
    -- Helper variables for GET_WORK_ORDER_DETAILS / GET_LOCATION_DETAILS calls
    -- =========================================================================
    V_RESPONSE_JSON         VARCHAR;
    V_PARSED_JSON           VARIANT;
    V_STATUS                VARCHAR;
    V_MESSAGE               VARCHAR;

BEGIN

    -- =========================================================================
    -- PRECONDITION 1 : Work Order exists (via helper procedure)
    -- =========================================================================
    CALL GET_WORK_ORDER_DETAILS(:P_WORK_ORDER_IDENTIFIER) INTO :V_RESPONSE_JSON;

    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS      := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE     := V_PARSED_JSON:"message"::VARCHAR;

    IF (V_STATUS = ''SUCCESS'') THEN
        V_WO_ID          := V_PARSED_JSON[''data''][''work_order_id'']::VARCHAR;
        V_WO_STATUS      := V_PARSED_JSON[''data''][''status'']::VARCHAR;
        V_QTY_REQUIRED   := V_PARSED_JSON[''data''][''quantity_required'']::NUMBER;
        V_QTY_ACCEPTED   := V_PARSED_JSON[''data''][''quantity_accepted__c'']::NUMBER;
        V_INVENTORY_ITEM := V_PARSED_JSON[''data''][''inventory_item'']::VARCHAR;
        V_WO_PROJECT_ID  := V_PARSED_JSON[''data''][''project_id__c'']::VARCHAR;
        V_PARENT_ITEM    := V_PARSED_JSON[''data''][''parent_item'']::VARCHAR;
        V_WO_TOTAL_COST  := V_PARSED_JSON[''data''][''wo_total_cost'']::NUMBER;
        V_WO_CLOSED      := V_PARSED_JSON[''data''][''wo_closed'']::BOOLEAN;
        V_DIVISION_ID    := V_PARSED_JSON[''data''][''division_id'']::VARCHAR;
    ELSE
        ROLLBACK;
        RETURN COALESCE(V_MESSAGE, ''ERROR: Work Order does not exist'');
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
    -- PRECONDITION 2 : Resolve Location via helper procedure
    -- =========================================================================
    CALL GET_LOCATION_DETAILS(:V_DIVISION_ID, :P_LOCATION_IDENTIFIER)
    INTO :V_RESPONSE_JSON;

    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS      := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE     := V_PARSED_JSON:"message"::VARCHAR;

    IF (V_STATUS = ''SUCCESS'') THEN
        V_LOCATION_ID := V_PARSED_JSON[''data''][''location_id'']::VARCHAR;
    ELSE
        ROLLBACK;
        RETURN COALESCE(V_MESSAGE, ''ERROR: Invalid Location'');
    END IF;

    -- Resolve Company and Cost Method from Division
    SELECT COMPANY_ID__C, COST_METHOD__C
      INTO :V_COMPANY_ID, :V_COST_METHOD
      FROM DIVISION__C
     WHERE ID = :V_DIVISION_ID;

    -- =========================================================================
    -- PRECONDITION 3 : Work Order must not be Closed
    -- =========================================================================
    IF (V_WO_CLOSED = TRUE OR V_WO_STATUS = ''Closed'') THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order is Closed. Receipt Reversal is not allowed.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''current_status'',    :V_WO_STATUS
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 4 : Status must indicate that at least one receipt exists
    --                  Only ''Partial Receipt'' or ''Receipt completed'' are eligible.
    -- =========================================================================
    IF (V_WO_STATUS NOT IN (''Partial Receipt'', ''Receipt completed'')) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order Status is not eligible for Receipt Reversal. Must be Partial Receipt or Receipt completed.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''current_status'',    :V_WO_STATUS
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 5 : Quantity to reverse must be > 0
    -- =========================================================================
    IF (P_QTY_TO_REVERSE <= 0) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Quantity to reverse must be greater than zero.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''qty_to_reverse'',    :P_QTY_TO_REVERSE
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 6 : Cannot reverse more than the quantity already accepted
    -- =========================================================================
    IF (P_QTY_TO_REVERSE > NVL(V_QTY_ACCEPTED, 0)) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Quantity to reverse exceeds quantity already accepted.Cannot reverse more than was receipted.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''qty_to_reverse'',    :P_QTY_TO_REVERSE,
            ''qty_accepted'',      :V_QTY_ACCEPTED
        );
    END IF;

    -- =========================================================================
    -- Resolve effective project
    -- =========================================================================
    V_EFFECTIVE_PROJECT_ID := V_WO_PROJECT_ID;

    -- =========================================================================
    -- BEGIN TRANSACTION
    -- =========================================================================
    BEGIN TRANSACTION;

    -- =========================================================================
    -- STEP 1 : Reverse Inventory Item by Location
    --          Reduce on-hand quantity for the reversed receipt.
    --          If record is found — decrement; if the record does not exist,
    --          the reversal is still permitted (inventory may have been moved)
    --          but we flag it in the response.
    -- =========================================================================
    BEGIN
        SELECT ID, QUANTITY__C
          INTO :V_INV_RECORD_ID, :V_INV_CURRENT_QTY
          FROM INVENTORY_ITEM_BY_LOCATION__C
         WHERE DIVISION__C              = :V_DIVISION_ID
           AND ITEM_NO__C               = :V_INVENTORY_ITEM
           AND LOCATION__C              = :V_LOCATION_ID
           AND NVL(LOT_NO__C,    ''N/A'') = NVL(:P_LOT_NO,    ''N/A'')
           AND NVL(SERIAL_NO__C, ''N/A'') = NVL(:P_SERIAL_NO, ''N/A'')
           AND NVL(PROJECT__C,   ''N/A'') = NVL(:V_WO_PROJECT_ID, ''N/A'')
           AND ISDELETED = FALSE
         LIMIT 1;

        V_INV_RECORD_EXISTS := TRUE;
    EXCEPTION
        WHEN OTHER THEN
            V_INV_RECORD_EXISTS := FALSE;
    END;

    IF (V_INV_RECORD_EXISTS = TRUE) THEN
        UPDATE INVENTORY_ITEM_BY_LOCATION__C
           SET QUANTITY__C      = QUANTITY__C - :P_QTY_TO_REVERSE,
               LASTMODIFIEDDATE = :V_CURRENT_TS,
               SYSTEMMODSTAMP   = :V_CURRENT_TS
         WHERE ID = :V_INV_RECORD_ID;
    END IF;
    -- Note: If no inventory record found, we proceed — the GL and WO
    -- correction is still required (e.g. item moved to another location).

    -- =========================================================================
    -- STEP 2 : Resolve Unit Cost from Division Cost Method
    --          Standard Cost → ITEM_STD__C.STANDARD_TOTAL_COST__C (active record)
    --          Weighted Avg  → ITEM_PROJECT__C.AVERAGE_COST__C for this project/item
    -- =========================================================================
    IF (V_COST_METHOD = ''Standard Cost'') THEN

        BEGIN
            SELECT STANDARD_TOTAL_COST__C
              INTO :V_UNIT_COST
              FROM ITEM_STD__C
             WHERE ITEM_ID__C   = :V_INVENTORY_ITEM
               AND IS_ACTIVE__C = TRUE
               AND ISDELETED    = FALSE
             LIMIT 1;
        EXCEPTION
            WHEN OTHER THEN
                V_UNIT_COST := NULL;
        END;

        IF (V_UNIT_COST IS NULL) THEN
            ROLLBACK;
            RETURN OBJECT_CONSTRUCT(
                ''status'',            ''ERROR'',
                ''message'',           ''No active standard cost found for item.'',
                ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
                ''item_id'',           :V_INVENTORY_ITEM
            );
        END IF;

    ELSE  -- Weighted Average

        BEGIN
            SELECT NVL(AVERAGE_COST__C, 0),
                   NVL(TOTAL_COST_VALUE__C, 0)
              INTO :V_IP_CURRENT_AVG_COST,
                   :V_IP_CURRENT_TOTAL_COST
              FROM ITEM_PROJECT__C
             WHERE PROJECT__C = :V_EFFECTIVE_PROJECT_ID
               AND ITEM__C    = :V_INVENTORY_ITEM
               AND ISDELETED  = FALSE
             LIMIT 1;
        EXCEPTION
            WHEN OTHER THEN
                V_IP_CURRENT_AVG_COST   := 0;
                V_IP_CURRENT_TOTAL_COST := 0;
        END;

        V_UNIT_COST := NVL(V_IP_CURRENT_AVG_COST, 0);

    END IF;

    V_EXTENDED_COST := V_UNIT_COST * P_QTY_TO_REVERSE;
    V_DEBIT_AMOUNT  := V_EXTENDED_COST;
    V_CREDIT_AMOUNT := V_EXTENDED_COST;

    -- =========================================================================
    -- STEP 3 : Reverse ITEM_PROJECT__C on-hand quantity and cost balances
    --          Standard Cost → decrement qty and total cost value; avg unchanged
    --          Weighted Avg  → decrement qty and total cost; recalculate avg
    -- =========================================================================
    SELECT COUNT(*)
      INTO :V_ITEM_PROJECT_EXISTS
      FROM ITEM_PROJECT__C
     WHERE PROJECT__C = :V_EFFECTIVE_PROJECT_ID
       AND ITEM__C    = :V_INVENTORY_ITEM
       AND ISDELETED  = FALSE;

    IF (V_ITEM_PROJECT_EXISTS > 0) THEN

        IF (V_COST_METHOD = ''Standard Cost'') THEN
            UPDATE ITEM_PROJECT__C
               SET ONHAND_QUANTITY__C  = NVL(ONHAND_QUANTITY__C, 0) - :P_QTY_TO_REVERSE,
                   TOTAL_COST_VALUE__C = GREATEST(NVL(TOTAL_COST_VALUE__C, 0) - :V_EXTENDED_COST, 0),
                   LAST_COST_UPDATE__C = :V_CURRENT_TS,
                   LASTMODIFIEDDATE    = :V_CURRENT_TS,
                   LASTMODIFIEDBYID    = ''SYSTEM''
             WHERE PROJECT__C = :V_EFFECTIVE_PROJECT_ID
               AND ITEM__C    = :V_INVENTORY_ITEM
               AND ISDELETED  = FALSE;

        ELSE  -- Weighted Average

            V_IP_NEW_TOTAL_COST :=
                GREATEST(NVL(V_IP_CURRENT_TOTAL_COST, 0) - :V_EXTENDED_COST, 0);

            -- Recalculate average cost only when remaining qty > 0
            SELECT CASE
                       WHEN NVL(ONHAND_QUANTITY__C, 0) - :P_QTY_TO_REVERSE > 0
                       THEN :V_IP_NEW_TOTAL_COST / (NVL(ONHAND_QUANTITY__C, 0) - :P_QTY_TO_REVERSE)
                       ELSE 0
                   END
              INTO :V_IP_NEW_AVG_COST
              FROM ITEM_PROJECT__C
             WHERE PROJECT__C = :V_EFFECTIVE_PROJECT_ID
               AND ITEM__C    = :V_INVENTORY_ITEM
               AND ISDELETED  = FALSE
             LIMIT 1;

            UPDATE ITEM_PROJECT__C
               SET ONHAND_QUANTITY__C  = NVL(ONHAND_QUANTITY__C, 0) - :P_QTY_TO_REVERSE,
                   TOTAL_COST_VALUE__C  = :V_IP_NEW_TOTAL_COST,
                   AVERAGE_COST__C      = :V_IP_NEW_AVG_COST,
                   LAST_COST_UPDATE__C  = :V_CURRENT_TS,
                   LASTMODIFIEDDATE     = :V_CURRENT_TS,
                   LASTMODIFIEDBYID     = ''SYSTEM''
             WHERE PROJECT__C = :V_EFFECTIVE_PROJECT_ID
               AND ITEM__C    = :V_INVENTORY_ITEM
               AND ISDELETED  = FALSE;

        END IF;

    END IF;

    -- =========================================================================
    -- STEP 4 : GL Period Lookup
    -- =========================================================================
    SELECT GP.ID, GP.FISCAL_YEAR__C
      INTO :V_GL_PERIOD_ID, :V_GL_YEAR_ID
      FROM GL_PERIOD__C GP
     WHERE :P_TRANSACTION_DATE BETWEEN GP.PERIOD_START_DATE__C AND GP.PERIOD_END_DATE__C
     LIMIT 1;

    IF (V_GL_PERIOD_ID IS NULL OR V_GL_YEAR_ID IS NULL) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''GL Period not found for the provided transaction date.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''transaction_date'',  :P_TRANSACTION_DATE
        );
    END IF;

    -- =========================================================================
    -- STEP 5 : Resolve Ledger Mapping for WORCPTR
    --          WORCPTR is the designated reversal counterpart to WORCPT.
    --          GL direction is the inverse of WORCPT:
    --            WORCPT  → Debit Inventory  (GL008), Credit WIP (GL012)
    --            WORCPTR → Debit WIP (GL012), Credit Inventory (GL008)
    -- =========================================================================
    BEGIN
        SELECT CREDIT_ACCOUNT__C,
               DEBIT_ACCOUNT__C,
               TRANSACTION_SUB_ID__C
          INTO :V_CREDIT_ACCOUNT,
               :V_DEBIT_ACCOUNT,
               :V_TRANSACTION_SUB_ID
          FROM LEDGER_MAPPING__C
         WHERE TRANSACTION_ID__C = ''WORCPTR''
           AND ISDELETED = FALSE
         LIMIT 1;
    EXCEPTION
        WHEN OTHER THEN
            ROLLBACK;
            RETURN OBJECT_CONSTRUCT(
                ''status'',            ''ERROR'',
                ''message'',           ''Ledger mapping not found for transaction WORCPTR.'',
                ''work_order_number'', :P_WORK_ORDER_IDENTIFIER
            );
    END;

    IF (V_DEBIT_ACCOUNT IS NULL OR V_CREDIT_ACCOUNT IS NULL) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Incomplete GL account mapping for WORCPTR (NULL debit or credit account).'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER
        );
    END IF;

    -- =========================================================================
    -- STEP 6 : Create Reversing Cost Transaction (WORCPTR)
    --          Quantity is stored as negative to represent the decrement,
    --          Extended Cost is stored as negative, QTY_IMPACT = ''D'' (decrease).
    -- =========================================================================
    INSERT INTO COST_TRANSACTIONS__C (
        ACCOUNTING_DATE__C,
        DIVISION__C,
        ITEM_ID__C,
        PROJECT_ID__C,
        LOCATION_ID__C,
        TRANSACTION_QUANTITY__C,
        UNIT_COST__C,
        EXTENDED_COST__C,
        QTY_IMPACT__C,
        TRANSACTION_ID__C,
        TRANSACTION_SUB_ID__C,
        CREDIT_ACCOUNT__C,
        DEBIT_ACCOUNT__C,
        CREATEDDATE,
        LASTMODIFIEDDATE,
        SYSTEMMODSTAMP,
        ISDELETED,
        TRANSACTION_TYPE__C
    )
    VALUES (
        :P_TRANSACTION_DATE,
        :V_DIVISION_ID,
        :V_INVENTORY_ITEM,
        :V_EFFECTIVE_PROJECT_ID,
        :V_LOCATION_ID,
        -1 * :P_QTY_TO_REVERSE,        -- negative qty signals reversal
        :V_UNIT_COST,
        -1 * :V_EXTENDED_COST,         -- negative cost signals reversal
        ''D'',                          -- ''D'' = Decrease (inverse of ''I'' in WORCPT)
        ''WORCPTR'',
        :V_TRANSACTION_SUB_ID,
        :V_CREDIT_ACCOUNT,
        :V_DEBIT_ACCOUNT,
        :V_CURRENT_TS,
        :V_CURRENT_TS,
        :V_CURRENT_TS,
        FALSE,
        ''Reversal''
    );

    -- =========================================================================
    -- STEP 7 : Create Reversing GL Transactions
    --          Debit  = WIP account       (put cost back into WIP)
    --          Credit = Inventory account (remove from inventory asset)
    --          This is the exact inverse of WORCPT GL entries.
    -- =========================================================================

    -- Debit entry (WIP — cost returns to WIP)
    INSERT INTO GL_TRANSACTIONS__C (
        COMPANYID, DIVISIONID__C, GLACCOUNT__C,
        ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
        DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
        CREATEDDATE, LASTMODIFIEDDATE,
        ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
    ) SELECT
        :V_COMPANY_ID,
        :V_DIVISION_ID,
        :V_DEBIT_ACCOUNT,           -- WIP account
        :P_TRANSACTION_DATE,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        :V_DEBIT_AMOUNT,
        0,
        :V_CURRENT_TS,
        :V_CURRENT_TS,
        :V_INVENTORY_ITEM,
        :V_EFFECTIVE_PROJECT_ID,
        ''Reversal'';

    -- Credit entry (Inventory — reverse the asset increase from original receipt)
    INSERT INTO GL_TRANSACTIONS__C (
        COMPANYID, DIVISIONID__C, GLACCOUNT__C,
        ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
        DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
        CREATEDDATE, LASTMODIFIEDDATE,
        ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
    ) SELECT
        :V_COMPANY_ID,
        :V_DIVISION_ID,
        :V_CREDIT_ACCOUNT,          -- Inventory account
        :P_TRANSACTION_DATE,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        0,
        :V_CREDIT_AMOUNT,
        :V_CURRENT_TS,
        :V_CURRENT_TS,
        :V_INVENTORY_ITEM,
        :V_EFFECTIVE_PROJECT_ID,
        ''Reversal'';

    -- =========================================================================
    -- STEP 8 : Recompute Work Order quantities and determine new Status
    -- =========================================================================
    V_NEW_QTY_ACCEPTED    := NVL(V_QTY_ACCEPTED, 0) - P_QTY_TO_REVERSE;
    V_NEW_QTY_IN_PROGRESS := V_QTY_REQUIRED - V_NEW_QTY_ACCEPTED;

    -- Guard against rounding drift
    IF (V_NEW_QTY_ACCEPTED < 0) THEN
        V_NEW_QTY_ACCEPTED := 0;
    END IF;
    IF (V_NEW_QTY_IN_PROGRESS < 0) THEN
        V_NEW_QTY_IN_PROGRESS := 0;
    END IF;

    -- Status roll-back rules:
    --   0 accepted remaining   → ''Pick List records generated'' (back to pre-receipt state)
    --   partial qty remaining  → ''Partial Receipt''
    --   Still fully accepted   → ''Receipt completed''  (shouldnt happen but guard anyway)
    IF (V_NEW_QTY_ACCEPTED <= 0) THEN
        V_NEW_STATUS := ''Pick List records generated'';
    ELSEIF (V_NEW_QTY_ACCEPTED < V_QTY_REQUIRED) THEN
        V_NEW_STATUS := ''Partial Receipt'';
    ELSE
        V_NEW_STATUS := ''Receipt completed'';
    END IF;

    -- =========================================================================
    -- STEP 9 : Update Work Order Header
    -- =========================================================================
    UPDATE WORK_ORDER__C
       SET QUANTITY_ACCEPTED__C = :V_NEW_QTY_ACCEPTED,
           QTY_COMPLETED__C     = :V_NEW_QTY_ACCEPTED,
           QTY_IN_PROGRESS__C   = :V_NEW_QTY_IN_PROGRESS,
           STATUS__C            = :V_NEW_STATUS,
           LASTMODIFIEDDATE     = :V_CURRENT_TS,
           SYSTEMMODSTAMP       = :V_CURRENT_TS
     WHERE ID = :V_WO_ID
       AND ISDELETED = FALSE;

    -- =========================================================================
    -- STEP 10 : Re-activate Work Order Operations if necessary
    --           If the original receipt had de-activated operations
    --           (status was ''Receipt completed''), they must be re-activated
    --           so that further bookings / re-receipts remain possible.
    -- =========================================================================
    IF (V_WO_STATUS = ''Receipt completed'') THEN
        UPDATE WORK_ORDER_OPERATION__C
           SET OPERATION_ACTIVE__C  = TRUE,
               OPERATION_STATUS__C  = ''In Progress'',
               LASTMODIFIEDDATE     = :V_CURRENT_TS,
               SYSTEMMODSTAMP       = :V_CURRENT_TS
         WHERE WORK_ORDER_ID__C = :V_WO_ID
           AND ISDELETED        = FALSE;
    END IF;

    -- =========================================================================
    -- COMMIT
    -- =========================================================================
    COMMIT;

    -- =========================================================================
    -- SUCCESS RESPONSE
    -- =========================================================================
    RETURN OBJECT_CONSTRUCT(
        ''status'',                     ''SUCCESS'',
        ''message'',                    ''Work Order Receipt Reversal processed successfully.'',
        ''work_order_number'',          :P_WORK_ORDER_IDENTIFIER,
        ''work_order_id'',              :V_WO_ID,
        ''previous_status'',            :V_WO_STATUS,
        ''new_status'',                 :V_NEW_STATUS,
        ''qty_accepted_before'',        :V_QTY_ACCEPTED,
        ''qty_accepted_after'',         :V_NEW_QTY_ACCEPTED,
        ''qty_reversed'',               :P_QTY_TO_REVERSE,
        ''qty_required'',               :V_QTY_REQUIRED,
        ''qty_in_progress'',            :V_NEW_QTY_IN_PROGRESS,
        ''unit_cost'',                  :V_UNIT_COST,
        ''extended_cost_reversed'',     :V_EXTENDED_COST,
        ''transaction_id'',             ''WORCPTR'',
        ''gl_period'',                  :V_GL_PERIOD_ID,
        ''inventory_record_reversed'',  :V_INV_RECORD_EXISTS,
        ''operations_reactivated'',     IFF(:V_WO_STATUS = ''Receipt completed'', TRUE, FALSE),
        ''reversal_reason'',            :P_REVERSAL_REASON
    );

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Unexpected error during Work Order Receipt Reversal.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''error_code'',        SQLCODE,
            ''error_message'',     SQLERRM
        );
END;
';