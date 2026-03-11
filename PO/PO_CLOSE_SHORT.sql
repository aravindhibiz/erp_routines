CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.PO_CLOSE_SHORT("P_COMPANY_IDENTIFIER" VARCHAR, "P_PURCHASE_ORDER_NUMBER" VARCHAR, "P_PO_LINE_ID" VARCHAR, "P_ACTION_MODE" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    V_COMPANY_ID     VARCHAR;
    V_PO_ID          VARCHAR;
    V_PO_STATUS      VARCHAR;
    V_LINE_STATUS    VARCHAR;
    V_ORDER_QTY      NUMBER(12,6);
    V_RECEIVED_QTY   NUMBER(12,6);
    V_OPEN_LINES     NUMBER;

    V_RESPONSE_JSON  VARCHAR;
    V_PARSED_JSON    VARIANT;
    V_STATUS         VARCHAR;

BEGIN

    BEGIN TRANSACTION;

    -- Company
    CALL GET_COMPANY_DETAILS(:P_COMPANY_IDENTIFIER)
    INTO :V_RESPONSE_JSON;

    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;

    IF (V_STATUS = ''SUCCESS'') THEN
        V_COMPANY_ID := V_PARSED_JSON[''data''][''company_id'']::VARCHAR;
    ELSE
        ROLLBACK;
        RETURN ''ERROR: Company id cannot be extracted'';
    END IF;

    /* ============================================================
       VALIDATE PURCHASE ORDER
    ============================================================ */

    SELECT ID, STATUS__C
    INTO :V_PO_ID, :V_PO_STATUS
    FROM PURCHASE_ORDER__C
    WHERE PURCHASE_ORDER_NUMBER__C = :P_PURCHASE_ORDER_NUMBER
      AND COMPANY__C = :V_COMPANY_ID
      AND ISDELETED = FALSE;

    IF (V_PO_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Purchase Order not found'';
    END IF;

    IF (V_PO_STATUS = ''Closed'') THEN
        ROLLBACK;
        RETURN ''ERROR: Purchase Order already Closed'';
    END IF;

    IF (V_PO_STATUS NOT IN (''Vendor Notified'',''Partially Received'',''Fully Received'')) THEN
        ROLLBACK;
        RETURN ''ERROR: PO not eligible for Close Short'';
    END IF;

    /* ============================================================
       ACTION 1 — LINE LEVEL CLOSE SHORT
    ============================================================ */

    IF (UPPER(P_ACTION_MODE) = ''LINE'') THEN

        IF (:P_PO_LINE_ID IS NULL) THEN
            ROLLBACK;
            RETURN ''ERROR: PO Line ID required for LINE mode'';
        END IF;

        SELECT STATUS__C,
               ORDER_QUANTITY__C,
               NVL(QUANTITY_RECEIVED__C,0)
        INTO :V_LINE_STATUS,
             :V_ORDER_QTY,
             :V_RECEIVED_QTY
        FROM PURCHASE_ORDER_LINE__C
        WHERE ID = :P_PO_LINE_ID
          AND PURCHASE_ORDER__C = :V_PO_ID
          AND ISDELETED = FALSE;

        IF (V_LINE_STATUS = ''Closed'') THEN
            ROLLBACK;
            RETURN ''ERROR: PO Line already Closed'';
        END IF;

        /* Close Short Logic */
        UPDATE PURCHASE_ORDER_LINE__C
           SET REMAINING_QUANTITY__C = 0,
               REQUIRED_QUANTITY__C = ACCEPTED_QUANTITY__C,
               STATUS__C = ''Closed'',
               DATE_CLOSED__C = CURRENT_DATE(),
               LASTMODIFIEDDATE = CURRENT_TIMESTAMP()
         WHERE ID = :P_PO_LINE_ID;

        /* Check if all lines are now closed */
        SELECT COUNT(*)
        INTO :V_OPEN_LINES
        FROM PURCHASE_ORDER_LINE__C
        WHERE PURCHASE_ORDER__C = :V_PO_ID
          AND STATUS__C <> ''Closed''
          AND ISDELETED = FALSE;

        /* If this was the last open line, close the PO header */
        IF (V_OPEN_LINES = 0) THEN
            UPDATE PURCHASE_ORDER__C
               SET STATUS__C = ''Closed'',
                   PURCHASE_ORDER_CLOSED__C = TRUE,
                   DATE_CLOSED__C = CURRENT_DATE(),
                   LASTMODIFIEDDATE = CURRENT_TIMESTAMP()
             WHERE ID = :V_PO_ID;

            COMMIT;
            RETURN ''SUCCESS: Last Line Closed Short & PO Closed'';
        ELSE
            COMMIT;
            RETURN ''SUCCESS: Line Closed Short'';
        END IF;

    END IF;

    /* ============================================================
       ACTION 2 — HEADER LEVEL CLOSE ALL LINES SHORT
    ============================================================ */

    IF (UPPER(P_ACTION_MODE) = ''HEADER'') THEN

        /* Ensure at least one open line exists */
        SELECT COUNT(*)
        INTO :V_OPEN_LINES
        FROM PURCHASE_ORDER_LINE__C
        WHERE PURCHASE_ORDER__C = :V_PO_ID
          AND STATUS__C <> ''Closed''
          AND ISDELETED = FALSE;

        IF (V_OPEN_LINES = 0) THEN
            ROLLBACK;
            RETURN ''ERROR: No Open Lines to Close'';
        END IF;

        /* Apply Line-Level Logic in Bulk */
        UPDATE PURCHASE_ORDER_LINE__C
           SET REMAINING_QUANTITY__C = 0,
               REQUIRED_QUANTITY__C = ACCEPTED_QUANTITY__C,
               STATUS__C = ''Closed'',
               DATE_CLOSED__C = CURRENT_DATE(),
               LASTMODIFIEDDATE = CURRENT_TIMESTAMP()
         WHERE PURCHASE_ORDER__C = :V_PO_ID
           AND STATUS__C <> ''Closed''
           AND ISDELETED = FALSE;

        /* Close Header */
        UPDATE PURCHASE_ORDER__C
           SET STATUS__C = ''Closed'',
               PURCHASE_ORDER_CLOSED__C = TRUE,
               DATE_CLOSED__C = CURRENT_DATE(),
               LASTMODIFIEDDATE = CURRENT_TIMESTAMP()
         WHERE ID = :V_PO_ID;

        COMMIT;

        RETURN ''SUCCESS: All Open Lines Closed Short & PO Closed'';

    END IF;

    ROLLBACK;
    RETURN ''ERROR: Invalid Action Mode'';

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN ''ERROR: '' || SQLERRM;
END;
';