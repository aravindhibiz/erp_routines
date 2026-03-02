CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.WORK_ORDER_ISSUE("P_WORK_ORDER_IDENTIFIER" VARCHAR, "P_WO_COMPONENT_IDENTIFIER" VARCHAR, "P_ISSUE_QUANTITY" NUMBER(16,6), "P_TRANSACTION_DATE" DATE, "P_LOCATION_IDENTIFIER" VARCHAR, "P_LOT_NO" VARCHAR, "P_SERIAL_NUMBERS" VARCHAR, "P_UNIT_MATERIAL_COST" NUMBER(16,6), "P_UNIT_LABOR_COST" NUMBER(16,6), "P_UNIT_OVERHEAD_COST" NUMBER(16,6), "P_ALLOW_OVER_ISSUE" BOOLEAN, "P_ALLOW_ISSUE_WITHOUT_PICKLIST" BOOLEAN)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    V_WO_STATUS                 VARCHAR;
    V_WO_TYPE                   VARCHAR;
    V_WO_CLOSED                 BOOLEAN;
    V_WO_NAME                   VARCHAR;
    v_wo_id                     VARCHAR;
    V_LOCATION_ID               VARCHAR;
    V_LOT_CONTROLLED            BOOLEAN;
    V_SERIAL_CONTROLLED         BOOLEAN;
    V_SITE_ID                   VARCHAR;

    V_QTY_REMAINING             NUMBER(16,6);
    V_QTY_ISSUED                NUMBER(16,6);
    V_QTY_REQUIRED              NUMBER(16,6);
    V_QTY_ALLOCATED             NUMBER(16,6);
    V_COMP_ITEM_ID              VARCHAR;

    V_INV_RECORD_ID             VARCHAR;
    V_INV_QUANTITY              NUMBER(10,0);
    V_LOT_EXPIRY                TIMESTAMP_NTZ;
    V_FIRST_INV_RECORD_ID      VARCHAR;

    V_DEBIT_ACCOUNT             VARCHAR;
    V_CREDIT_ACCOUNT            VARCHAR;

    V_DETAIL_ID                 VARCHAR;
    V_FIRST_DETAIL_ID           VARCHAR;

    V_UNIT_COST                 NUMBER(16,6);
    V_EXTENDED_COST             NUMBER(16,2);
    V_TOTAL_COMPONENT_COST      NUMBER(16,2);

    V_SEQUENCE_NO               NUMBER(16,0);
    V_SERIAL_COUNT              NUMBER;

    V_NEW_QTY_ISSUED            NUMBER(16,6);
    V_NEW_QTY_REMAINING         NUMBER(16,6);
    V_NEW_COMPONENT_STATUS      VARCHAR;

    V_CURRENT_TIMESTAMP         TIMESTAMP_NTZ;
    V_EXISTING_ISSUE_COUNT      NUMBER;

    -- *** NEW v2 variables ***
    V_GL_PERIOD_ID              VARCHAR;
    V_GL_YEAR_ID                VARCHAR;
    V_COMPANY_ID                VARCHAR;
    V_DEBIT_AMOUNT              NUMBER(18,2);
    V_CREDIT_AMOUNT             NUMBER(18,2);
    V_ITEM_PROJECT_EXISTS       NUMBER;
    
    V_WO_DIVISION_ID            VARCHAR;
    V_WO_PROJECT_ID             VARCHAR;
    V_WO_INV_ITEM_ID            VARCHAR;
    V_WO_COMP_ID                VARCHAR;
    
    V_RESPONSE_JSON             VARCHAR;
    V_PARSED_JSON               VARIANT;
    V_STATUS                    VARCHAR;
    V_MESSAGE                   VARCHAR;
    
    V_UNIQ_ID                   VARCHAR;

BEGIN

    V_CURRENT_TIMESTAMP := CURRENT_TIMESTAMP()::TIMESTAMP_NTZ;
    V_UNIT_COST := NVL(:P_UNIT_MATERIAL_COST, 0)
                 + NVL(:P_UNIT_LABOR_COST, 0)
                 + NVL(:P_UNIT_OVERHEAD_COST, 0);

    -- ================================================================
    -- STEP 1: VALIDATE WORK ORDER
    -- ================================================================
    CALL GET_WORK_ORDER_DETAILS(:P_WORK_ORDER_IDENTIFIER) INTO :V_RESPONSE_JSON;
    
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
    
    IF (V_STATUS = ''SUCCESS'') THEN
        v_wo_id := V_PARSED_JSON[''data''][''work_order_id'']::VARCHAR;
        v_wo_name := V_PARSED_JSON[''data''][''work_order_name'']::VARCHAR;
        v_wo_type := V_PARSED_JSON[''data''][''work_order_type'']::VARCHAR;
        v_wo_status := V_PARSED_JSON[''data''][''status'']::VARCHAR;
        v_wo_closed := V_PARSED_JSON[''data''][''wo_closed'']::BOOLEAN;
        v_wo_project_id := V_PARSED_JSON[''data''][''project_id__c'']::VARCHAR;
        v_wo_division_id := V_PARSED_JSON[''data''][''division_id'']::VARCHAR;
        v_wo_inv_item_id := V_PARSED_JSON[''data''][''inventory_item'']::VARCHAR;
        v_site_id := V_PARSED_JSON[''data''][''site_id'']::VARCHAR;
        
    ELSE
        ROLLBACK;
        RETURN COALESCE(V_MESSAGE,''ERROR: Work Order does not exist'');
    END IF;
    
    IF (V_WO_STATUS IS NULL) THEN
        RETURN ''ERROR: Work Order "'' || :v_wo_id || ''" not found or is deleted.'';
    END IF;

    IF (V_WO_CLOSED = TRUE OR V_WO_STATUS = ''Closed'') THEN
        RETURN ''ERROR: Work Order is closed. Material issue is not permitted.'';
    END IF;

    IF (V_WO_STATUS IN (''Planned'', ''Firm'', ''Allocated'', ''Ready for activity'')) THEN
        IF (:P_ALLOW_ISSUE_WITHOUT_PICKLIST = FALSE) THEN
            RETURN ''ERROR: Work Order status is "'' || V_WO_STATUS
                || ''". Issue requires "Pick List records generated" or beyond. ''
                || ''Set P_ALLOW_ISSUE_WITHOUT_PICKLIST = TRUE to override.'';
        END IF;
    END IF;

    /* Get Location details */
    
    CALL GET_LOCATION_DETAILS(:v_wo_division_id, :P_LOCATION_IDENTIFIER)
    INTO :V_RESPONSE_JSON;

    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;

    IF (V_STATUS = ''SUCCESS'') THEN
        V_LOCATION_ID := V_PARSED_JSON[''data''][''location_id'']::VARCHAR;
    ELSE
        ROLLBACK;
        RETURN COALESCE(V_MESSAGE,''ERROR: Invalid To Location'');
    END IF;
    
    SELECT company_id__c
      INTO :V_COMPANY_ID
      FROM division__c
     WHERE Id = :v_wo_division_id;
     
    -- ================================================================
    -- STEP 2: WORK ORDER TYPE
    -- ================================================================
    IF (V_WO_TYPE = ''Labor-Only'') THEN
        RETURN ''SUCCESS: Labor-Only WO. No material issue. No records created.'';
    END IF;
    
    -- ================================================================
    -- STEP 4: VALIDATE COMPONENT
    -- ================================================================
    CALL GET_WORK_ORDER_COMPONENT_DETAILS(:v_wo_id, :P_WO_COMPONENT_IDENTIFIER) INTO :V_RESPONSE_JSON;
        
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
        
    IF (V_STATUS = ''SUCCESS'') THEN
            V_QTY_REQUIRED := V_PARSED_JSON[''data''][''qty_required'']::VARCHAR;
            V_QTY_ISSUED := V_PARSED_JSON[''data''][''qty_issued'']::VARCHAR;
            V_QTY_REMAINING := V_PARSED_JSON[''data''][''qty_remaining'']::VARCHAR;
            V_QTY_ALLOCATED := V_PARSED_JSON[''data''][''qty_allocated'']::VARCHAR;
            V_COMP_ITEM_ID := V_PARSED_JSON[''data''][''inventory_item'']::VARCHAR;
    ELSE
            ROLLBACK;
            RETURN COALESCE(V_MESSAGE,''ERROR: Work Order Component not found or deleted.'');
    END IF;
    
    IF (V_QTY_REQUIRED IS NULL) THEN
        RETURN ''ERROR: Work Order Component "'' || :P_WO_COMPONENT_IDENTIFIER || ''" not found or deleted.'';
    END IF;


    IF (:P_ISSUE_QUANTITY <= 0) THEN
        RETURN ''ERROR: Issue quantity must be > 0.'';
    END IF;

    IF (:P_ISSUE_QUANTITY > V_QTY_REMAINING AND :P_ALLOW_OVER_ISSUE = FALSE) THEN
        RETURN ''ERROR: Issue qty ('' || :P_ISSUE_QUANTITY
            || '') exceeds remaining ('' || V_QTY_REMAINING || ''). Over-issue not allowed.'';
    END IF;

    -- ================================================================
    -- STEP 3: ITEM CONTROL FLAGS
    -- ================================================================
    SELECT LOT_CONTROLLED__C, SERIAL_CONTROLLED__C
    INTO :V_LOT_CONTROLLED, :V_SERIAL_CONTROLLED
    FROM ITEM__C
    WHERE ID = :v_comp_item_id
      AND IS_ACTIVE__C = TRUE
      AND ISDELETED = FALSE
    LIMIT 1;

    IF (V_LOT_CONTROLLED IS NULL) THEN
        RETURN ''ERROR: Component Item "'' || :V_COMP_ITEM_ID || ''" not found, inactive, or deleted.'';
    END IF;

    IF (V_LOT_CONTROLLED = TRUE AND (:P_LOT_NO IS NULL OR TRIM(:P_LOT_NO) = '''')) THEN
        RETURN ''ERROR: Lot number required for lot-controlled item.'';
    END IF;

    IF (V_SERIAL_CONTROLLED = TRUE AND (:P_SERIAL_NUMBERS IS NULL OR TRIM(:P_SERIAL_NUMBERS) = '''')) THEN
        RETURN ''ERROR: Serial numbers required for serial-controlled item.'';
    END IF;


    -- ================================================================
    -- STEP 5: RESOLVE INVENTORY
    -- ================================================================
    IF (V_SERIAL_CONTROLLED = TRUE) THEN

        SELECT COUNT(*)
        INTO :V_SERIAL_COUNT
        FROM TABLE(SPLIT_TO_TABLE(:P_SERIAL_NUMBERS, '',''));

        IF (V_SERIAL_COUNT != :P_ISSUE_QUANTITY) THEN
            RETURN ''ERROR: Serial count ('' || V_SERIAL_COUNT
                || '') != issue qty ('' || :P_ISSUE_QUANTITY || '').'';
        END IF;

        IF (V_LOT_CONTROLLED = TRUE) THEN
            SELECT ibl.ID
            INTO :V_FIRST_INV_RECORD_ID
            FROM INVENTORY_ITEM_BY_LOCATION__C ibl
            WHERE ibl.ITEM_NO__C   = :V_COMP_ITEM_ID
              AND ibl.LOCATION__C  = :V_LOCATION_ID
              AND ibl.LOT_NO__C    = :P_LOT_NO
              AND ibl.SERIAL_NO__C = TRIM(SPLIT_PART(:P_SERIAL_NUMBERS, '','', 1))
              AND ibl.QUANTITY__C  > 0
              AND ibl.ISDELETED    = FALSE
            LIMIT 1;
        ELSE
            SELECT ibl.ID
            INTO :V_FIRST_INV_RECORD_ID
            FROM INVENTORY_ITEM_BY_LOCATION__C ibl
            WHERE ibl.ITEM_NO__C   = :V_COMP_ITEM_ID
              AND ibl.LOCATION__C  = :V_LOCATION_ID
              AND ibl.SERIAL_NO__C = TRIM(SPLIT_PART(:P_SERIAL_NUMBERS, '','', 1))
              AND ibl.QUANTITY__C  > 0
              AND ibl.ISDELETED    = FALSE
            LIMIT 1;
        END IF;

        IF (V_FIRST_INV_RECORD_ID IS NULL) THEN
            RETURN ''ERROR: Inventory not found for first serial at location.'';
        END IF;

    ELSE
        -- NON-SERIAL
        IF (V_LOT_CONTROLLED = TRUE) THEN
            SELECT ibl.ID, ibl.QUANTITY__C, ibl.LOT_EXPIRATION_DATE__C
            INTO :V_INV_RECORD_ID, :V_INV_QUANTITY, :V_LOT_EXPIRY
            FROM INVENTORY_ITEM_BY_LOCATION__C ibl
            WHERE ibl.ITEM_NO__C  = :V_COMP_ITEM_ID
              AND ibl.LOCATION__C = :V_LOCATION_ID
              AND ibl.LOT_NO__C   = :P_LOT_NO
              AND ibl.ISDELETED   = FALSE
            LIMIT 1;
        ELSE
            SELECT ibl.ID, ibl.QUANTITY__C
            INTO :V_INV_RECORD_ID, :V_INV_QUANTITY
            FROM INVENTORY_ITEM_BY_LOCATION__C ibl
            WHERE ibl.ITEM_NO__C  = :V_COMP_ITEM_ID
              AND ibl.LOCATION__C = :V_LOCATION_ID
              AND ibl.ISDELETED   = FALSE
            LIMIT 1;
            V_LOT_EXPIRY := NULL;
        END IF;

        IF (V_INV_RECORD_ID IS NULL) THEN
            RETURN ''ERROR: Inventory not found for item "'' || :V_COMP_ITEM_ID
                || ''" at location "'' || :V_LOCATION_ID || ''"''
                || CASE WHEN V_LOT_CONTROLLED = TRUE THEN '' lot "'' || :P_LOT_NO || ''"'' ELSE '''' END
                || ''.'';
        END IF;

        IF (V_LOT_CONTROLLED = TRUE AND V_LOT_EXPIRY IS NOT NULL
            AND V_LOT_EXPIRY < :V_CURRENT_TIMESTAMP) THEN
            RETURN ''ERROR: Lot "'' || :P_LOT_NO || ''" expired ('' || V_LOT_EXPIRY || '').'';
        END IF;

        IF (V_INV_QUANTITY < :P_ISSUE_QUANTITY AND :P_ALLOW_OVER_ISSUE = FALSE) THEN
            RETURN ''ERROR: Insufficient inventory. Available='' || V_INV_QUANTITY
                || '' Requested='' || :P_ISSUE_QUANTITY || ''.'';
        END IF;

        V_FIRST_INV_RECORD_ID := V_INV_RECORD_ID;
    END IF;

    -- ================================================================
    -- STEP 6: LEDGER MAPPING
    -- ================================================================
    SELECT DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C
    INTO :V_DEBIT_ACCOUNT, :V_CREDIT_ACCOUNT
    FROM LEDGER_MAPPING__C
    WHERE TRANSACTION_ID__C = ''WOISS''
      AND ISDELETED = FALSE
    LIMIT 1;

    IF (V_DEBIT_ACCOUNT IS NULL AND V_CREDIT_ACCOUNT IS NULL) THEN
        RETURN ''ERROR: Ledger mapping not found for "WOISS".'';
    END IF;

    IF (V_DEBIT_ACCOUNT IS NULL OR V_CREDIT_ACCOUNT IS NULL) THEN
        RETURN ''ERROR: Ledger mapping "WOISS" has NULL debit or credit account.'';
    END IF;

    -- ================================================================
    -- STEP 6B (NEW): GL PERIOD LOOKUP
    -- ================================================================
    SELECT GP.ID, GP.FISCAL_YEAR__C
    INTO :V_GL_PERIOD_ID, :V_GL_YEAR_ID
    FROM GL_PERIOD__C GP
    WHERE :P_TRANSACTION_DATE BETWEEN GP.PERIOD_START_DATE__C AND GP.PERIOD_END_DATE__C
    LIMIT 1;

    IF (V_GL_PERIOD_ID IS NULL OR V_GL_YEAR_ID IS NULL) THEN
        RETURN ''ERROR: GL Period not found for accounting date "'' || :P_TRANSACTION_DATE || ''".'';
    END IF;

    -- ================================================================
    -- STEP 7: IDEMPOTENCY
    -- ================================================================
    SELECT COUNT(*)
    INTO :V_EXISTING_ISSUE_COUNT
    FROM WORK_ORDER_ISSUE__C
    WHERE WORK_ORDER_ID__C     = :v_wo_id
      AND COMPONENT_ITEM_ID__C = :V_COMP_ITEM_ID
      AND LOCATION_ID__C       = :V_FIRST_INV_RECORD_ID
      AND ISSUED_QUANTITY__C   = :P_ISSUE_QUANTITY
      AND TRANSACTION_DATE__C  = :P_TRANSACTION_DATE
      AND IS_DELETED__C        = FALSE;

    IF (V_EXISTING_ISSUE_COUNT > 0) THEN
        RETURN ''ERROR: Duplicate issue detected. Already processed.'';
    END IF;

    -- ================================================================
    -- STEP 8: GENERATE IDs & COSTS
    -- ================================================================
    V_EXTENDED_COST := V_UNIT_COST * :P_ISSUE_QUANTITY;
    V_DEBIT_AMOUNT  := V_EXTENDED_COST;
    V_CREDIT_AMOUNT := V_EXTENDED_COST;

    SELECT NVL(MAX(SEQUENCE_NO__C), 0) + 1
    INTO :V_SEQUENCE_NO
    FROM WORK_ORDER_COMPONENT_DETAIL__C
    WHERE WORK_ORDER_ID__C     = :v_wo_id
      AND COMPONENT_ITEM_ID__C = :V_COMP_ITEM_ID;

    -- ================================================================
    -- *** BEGIN TRANSACTION ***
    -- ================================================================
    BEGIN TRANSACTION;

    -- ================================================================
    -- STEP 9: COMPONENT DETAIL + INVENTORY UPDATE
    -- ================================================================
    IF (V_SERIAL_CONTROLLED = TRUE) THEN
        -- =============================================================
        -- SERIAL PATH
        -- =============================================================
        LET serial_cursor CURSOR FOR
            SELECT TRIM(s.VALUE) AS SERIAL_NO
            FROM TABLE(SPLIT_TO_TABLE(:P_SERIAL_NUMBERS, '','')) s;

        LET V_CURR_SEQ NUMBER(16,0) := :V_SEQUENCE_NO;
        LET V_SUB_SEQ  NUMBER       := 1;

        FOR rec IN serial_cursor DO
            LET V_CURR_SERIAL  VARCHAR       := rec.SERIAL_NO;
            LET V_CURR_INV_ID  VARCHAR       := NULL;
            LET V_CURR_INV_QTY NUMBER        := NULL;
            LET V_CURR_LOT_EXP TIMESTAMP_NTZ := NULL;

            IF (V_LOT_CONTROLLED = TRUE) THEN
                SELECT ibl.ID, ibl.QUANTITY__C, ibl.LOT_EXPIRATION_DATE__C
                INTO :V_CURR_INV_ID, :V_CURR_INV_QTY, :V_CURR_LOT_EXP
                FROM INVENTORY_ITEM_BY_LOCATION__C ibl
                WHERE ibl.ITEM_NO__C   = :V_COMP_ITEM_ID
                  AND ibl.LOCATION__C  = :V_LOCATION_ID
                  AND ibl.LOT_NO__C    = :P_LOT_NO
                  AND ibl.SERIAL_NO__C = :V_CURR_SERIAL
                  AND ibl.ISDELETED    = FALSE
                LIMIT 1;

                IF (V_CURR_LOT_EXP IS NOT NULL AND V_CURR_LOT_EXP < :V_CURRENT_TIMESTAMP) THEN
                    ROLLBACK;
                    RETURN ''ERROR: Lot expired for serial "'' || V_CURR_SERIAL || ''".'';
                END IF;
            ELSE
                SELECT ibl.ID, ibl.QUANTITY__C
                INTO :V_CURR_INV_ID, :V_CURR_INV_QTY
                FROM INVENTORY_ITEM_BY_LOCATION__C ibl
                WHERE ibl.ITEM_NO__C   = :V_COMP_ITEM_ID
                  AND ibl.LOCATION__C  = :V_LOCATION_ID
                  AND ibl.SERIAL_NO__C = :V_CURR_SERIAL
                  AND ibl.ISDELETED    = FALSE
                LIMIT 1;
            END IF;

            IF (V_CURR_INV_ID IS NULL) THEN
                ROLLBACK;
                RETURN ''ERROR: Inventory not found for serial "'' || V_CURR_SERIAL || ''".'';
            END IF;

            IF (V_CURR_INV_QTY < 1 AND :P_ALLOW_OVER_ISSUE = FALSE) THEN
                ROLLBACK;
                RETURN ''ERROR: No stock for serial "'' || V_CURR_SERIAL || ''".'';
            END IF;

            LET V_CURR_DETAIL_ID VARCHAR     := SUBSTR(REPLACE(UUID_STRING(), ''-'', ''''), 1, 18);
            LET V_SERIAL_COST    NUMBER(16,2) := V_UNIT_COST * 1;

            IF (V_SUB_SEQ = 1) THEN
                V_FIRST_DETAIL_ID := V_CURR_DETAIL_ID;
                V_UNIQ_ID := V_FIRST_DETAIL_ID;
                V_DETAIL_ID := V_UNIQ_ID;
            ELSE
                V_UNIQ_ID := '''';
            END IF;

            INSERT INTO WORK_ORDER_COMPONENT_DETAIL__C (
                ISDELETED, NAME, CREATEDDATE, CREATEDBYID,
                LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
                WORK_ORDER_ID__C, COMPONENT_ITEM_ID__C, ISSUED_QUANTITY__C,
                SITE_ID__C, LOCATION_ID__C, LOT_NO__C, SERIAL_NUMBER__C,
                PROJECT_ID__C, DIVISION_ID__C,
                UNIT_MATERIAL_COST__C, UNIT_LABOR_COST__C, UNIT_OVERHEAD_COST__C,
                TOTAL_COMPONENT_COST__C, SEQUENCE_NO__C,
                CREATED_BY__C, CREATED_DATE__C, LAST_MODIFIED_DATE__C, UNIQ_ID__C
            ) VALUES (
                FALSE,
                ''WOD-'' || :V_WO_NAME || ''-'' || V_CURR_SEQ,
                CURRENT_TIMESTAMP(), CURRENT_USER(),
                CURRENT_TIMESTAMP(), CURRENT_USER(), CURRENT_TIMESTAMP(),
                :v_wo_id, :V_COMP_ITEM_ID, 1,
                :v_site_id, :V_CURR_INV_ID, :P_LOT_NO, :V_CURR_SERIAL,
                :v_wo_project_id, :v_wo_division_id,
                :P_UNIT_MATERIAL_COST, :P_UNIT_LABOR_COST, :P_UNIT_OVERHEAD_COST,
                :V_SERIAL_COST, V_CURR_SEQ,
                CURRENT_USER(), :V_CURRENT_TIMESTAMP, :V_CURRENT_TIMESTAMP, :V_UNIQ_ID
            );

            UPDATE INVENTORY_ITEM_BY_LOCATION__C
            SET QUANTITY__C      = QUANTITY__C - 1,
                SERIAL_STATUS__C = ''Issued'',
                LASTMODIFIEDDATE = CURRENT_TIMESTAMP(),
                LASTMODIFIEDBYID = CURRENT_USER()
            WHERE ID = :V_CURR_INV_ID;

            V_CURR_SEQ := V_CURR_SEQ + 1;
            V_SUB_SEQ  := V_SUB_SEQ + 1;
        END FOR;

    ELSE
        -- =============================================================
        -- NON-SERIAL PATH
        -- =============================================================
        V_DETAIL_ID            := SUBSTR(REPLACE(UUID_STRING(), ''-'', ''''), 1, 18);
        V_TOTAL_COMPONENT_COST := V_UNIT_COST * :P_ISSUE_QUANTITY;
        V_FIRST_DETAIL_ID     := V_DETAIL_ID;

        INSERT INTO WORK_ORDER_COMPONENT_DETAIL__C (
            ISDELETED, NAME, CREATEDDATE, CREATEDBYID,
            LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
            WORK_ORDER_ID__C, COMPONENT_ITEM_ID__C, ISSUED_QUANTITY__C,
            SITE_ID__C, LOCATION_ID__C, LOT_NO__C, SERIAL_NUMBER__C,
            PROJECT_ID__C, DIVISION_ID__C,
            UNIT_MATERIAL_COST__C, UNIT_LABOR_COST__C, UNIT_OVERHEAD_COST__C,
            TOTAL_COMPONENT_COST__C, SEQUENCE_NO__C,
            CREATED_BY__C, CREATED_DATE__C, LAST_MODIFIED_DATE__C, UNIQ_ID__C
        ) VALUES (
            FALSE,
            ''WOD-'' || :V_WO_NAME || ''-'' || :V_SEQUENCE_NO,
            CURRENT_TIMESTAMP(), CURRENT_USER(),
            CURRENT_TIMESTAMP(), CURRENT_USER(), CURRENT_TIMESTAMP(),
            :v_wo_id, :V_COMP_ITEM_ID, :P_ISSUE_QUANTITY,
            :v_site_id, :V_INV_RECORD_ID, :P_LOT_NO, NULL,
            :v_wo_project_id, :v_wo_division_id,
            :P_UNIT_MATERIAL_COST, :P_UNIT_LABOR_COST, :P_UNIT_OVERHEAD_COST,
            :V_TOTAL_COMPONENT_COST, :V_SEQUENCE_NO,
            CURRENT_USER(), :V_CURRENT_TIMESTAMP, :V_CURRENT_TIMESTAMP, :V_DETAIL_ID
        );

        UPDATE INVENTORY_ITEM_BY_LOCATION__C
        SET QUANTITY__C      = QUANTITY__C - :P_ISSUE_QUANTITY,
            LASTMODIFIEDDATE = CURRENT_TIMESTAMP(),
            LASTMODIFIEDBYID = CURRENT_USER()
        WHERE ID = :V_INV_RECORD_ID;

    END IF;

    -- ================================================================
    -- STEP 9B (NEW): ITEM PROJECT — decrement on-hand for issued item
    -- Issue removes material from inventory, so quantity change is negative.
    -- ================================================================
    SELECT COUNT(*)
    INTO :V_ITEM_PROJECT_EXISTS
    FROM ITEM_PROJECT__C
    WHERE PROJECT__C = :v_wo_project_id
      AND ITEM__C    = :V_COMP_ITEM_ID
      AND ISDELETED  = FALSE;

    IF (V_ITEM_PROJECT_EXISTS > 0) THEN
        UPDATE ITEM_PROJECT__C
        SET ONHAND_QUANTITY__C = NVL(ONHAND_QUANTITY__C, 0) - :P_ISSUE_QUANTITY,
            LASTMODIFIEDDATE   = :V_CURRENT_TIMESTAMP,
            LASTMODIFIEDBYID   = CURRENT_USER()
        WHERE PROJECT__C = :v_wo_project_id
          AND ITEM__C    = :V_COMP_ITEM_ID
          AND ISDELETED  = FALSE;
    ELSE
        INSERT INTO ITEM_PROJECT__C (
            ISDELETED, NAME, CREATEDDATE, CREATEDBYID,
            LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
            ITEM__C, PROJECT__C, ONHAND_QUANTITY__C,
            SALESFORCE_RECORD_ID
        ) VALUES (
            FALSE,
            ''IP-'' || :V_COMP_ITEM_ID || ''-'' || :v_wo_project_id,
            :V_CURRENT_TIMESTAMP, CURRENT_USER(),
            :V_CURRENT_TIMESTAMP, CURRENT_USER(), :V_CURRENT_TIMESTAMP,
            :V_COMP_ITEM_ID, :v_wo_project_id, -1 * :P_ISSUE_QUANTITY,
            NULL
        );
    END IF;

SELECT ID
INTO :V_WO_COMP_ID
FROM WORK_ORDER_COMPONENT_DETAIL__C
WHERE UNIQ_ID__C = :V_DETAIL_ID;

    -- ================================================================
    -- STEP 10: ISSUE HEADER
    -- ================================================================
    INSERT INTO WORK_ORDER_ISSUE__C (
        ISDELETED, NAME, CREATEDDATE, CREATEDBYID,
        LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
        WORK_ORDER_ID__C, COMPONENT_ITEM_ID__C, ISSUED_QUANTITY__C,
        TRANSACTION_DATE__C, SITE_ID__C, LOCATION_ID__C,
        LOT_NO__C, SERIAL_NUMBERS__C,
        PROJECT_ID__C, DIVISION_ID__C, CREATED_BY__C,
        DE_ALLOCATE__C, ALLOCATE__C, ALLOCATED_QUANTITY__C,
        CREATED_DATE__C, LAST_MODIFIED_DATE__C, IS_DELETED__C,
        WORK_ORDER_COMPONENT_DETAIL_ID__C
    ) VALUES (
        FALSE,
        ''WOI-'' || :V_WO_NAME || ''-'' || :V_SEQUENCE_NO,
        CURRENT_TIMESTAMP(), CURRENT_USER(),
        CURRENT_TIMESTAMP(), CURRENT_USER(), CURRENT_TIMESTAMP(),
        :v_wo_id, :V_COMP_ITEM_ID, :P_ISSUE_QUANTITY,
        :P_TRANSACTION_DATE, :v_site_id, :V_FIRST_INV_RECORD_ID,
        :P_LOT_NO, :P_SERIAL_NUMBERS,
        :v_wo_project_id, :v_wo_division_id, CURRENT_USER(),
        FALSE, FALSE, :V_QTY_ALLOCATED,
        :V_CURRENT_TIMESTAMP, :V_CURRENT_TIMESTAMP, FALSE,
        :V_WO_COMP_ID
    );

    -- ================================================================
    -- STEP 11: COST TRANSACTION
    -- ================================================================
    
    INSERT INTO COST_TRANSACTIONS__C (
        ISDELETED, CREATEDDATE, CREATEDBYID,
        LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
        ACCOUNTING_DATE__C, DIVISION__C, ITEM_ID__C, PROJECT_ID__C,
        TRANSACTION_QUANTITY__C, UNIT_COST__C, EXTENDED_COST__C,
        QTY_IMPACT__C, CREDIT_ACCOUNT__C, DEBIT_ACCOUNT__C,
        TRANSACTION_ID__C, TRANSACTION_SUB_ID__C
    ) VALUES (
        FALSE,
        CURRENT_TIMESTAMP(), CURRENT_USER(),
        CURRENT_TIMESTAMP(), CURRENT_USER(), CURRENT_TIMESTAMP(),
        :P_TRANSACTION_DATE::TIMESTAMP_NTZ,
        :v_wo_division_id, :V_COMP_ITEM_ID, :v_wo_project_id,
        -1 * :P_ISSUE_QUANTITY,
        :V_UNIT_COST,
        :V_EXTENDED_COST,
        ''-'',
        :V_CREDIT_ACCOUNT, :V_DEBIT_ACCOUNT,
        ''WOISS'',
        :V_FIRST_DETAIL_ID
    );

    -- ================================================================
    -- STEP 11B (NEW): GL TRANSACTIONS — debit row + credit row
    -- Debit  = WIP account   (extended cost on debit side)
    -- Credit = Inventory account (extended cost on credit side)
    -- ================================================================

    -- Debit entry (WIP)
    INSERT INTO GL_TRANSACTIONS__C (
        COMPANYID, DIVISIONID__C, GLACCOUNT__C,
        ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
        DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
        CREATEDDATE, LASTMODIFIEDDATE,
        ITEMID__C, PROJECT_ID__C
    ) VALUES (
        :V_COMPANY_ID,
        :v_wo_division_id,
        :V_DEBIT_ACCOUNT,
        :P_TRANSACTION_DATE::TIMESTAMP_NTZ,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        :V_DEBIT_AMOUNT,
        0,
        :V_CURRENT_TIMESTAMP,
        :V_CURRENT_TIMESTAMP,
        :V_COMP_ITEM_ID,
        :v_wo_project_id
    );

    -- Credit entry (Inventory)
    INSERT INTO GL_TRANSACTIONS__C (
        COMPANYID, DIVISIONID__C, GLACCOUNT__C,
        ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
        DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
        CREATEDDATE, LASTMODIFIEDDATE,
        ITEMID__C, PROJECT_ID__C
    ) VALUES (
        :V_COMPANY_ID,
        :v_wo_division_id,
        :V_CREDIT_ACCOUNT,
        :P_TRANSACTION_DATE::TIMESTAMP_NTZ,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        0,
        :V_CREDIT_AMOUNT,
        :V_CURRENT_TIMESTAMP,
        :V_CURRENT_TIMESTAMP,
        :V_COMP_ITEM_ID,
        :v_wo_project_id
    );

    -- ================================================================
    -- STEP 12: UPDATE COMPONENT
    -- ================================================================
    V_NEW_QTY_ISSUED    := NVL(V_QTY_ISSUED, 0) + :P_ISSUE_QUANTITY;
    V_NEW_QTY_REMAINING := V_QTY_REQUIRED - V_NEW_QTY_ISSUED;

    IF (V_NEW_QTY_REMAINING < 0) THEN
        V_NEW_QTY_REMAINING := 0;
    END IF;

    IF (V_NEW_QTY_ISSUED >= V_QTY_REQUIRED) THEN
        V_NEW_COMPONENT_STATUS := ''Issued'';
    ELSEIF (V_NEW_QTY_ISSUED > 0) THEN
        V_NEW_COMPONENT_STATUS := ''Partial'';
    ELSE
        V_NEW_COMPONENT_STATUS := ''Open'';
    END IF;

    UPDATE WORK_ORDER_COMPONENTS__C
    SET QUANTITY_ISSUED__C    = :V_NEW_QTY_ISSUED,
        QUANTITY_REMAINING__C = :V_NEW_QTY_REMAINING,
        COMPONENT_STATUS__C   = :V_NEW_COMPONENT_STATUS,
        LASTMODIFIEDDATE      = CURRENT_TIMESTAMP(),
        LASTMODIFIEDBYID      = CURRENT_USER()
    WHERE ID = :P_WO_COMPONENT_IDENTIFIER;

    -- ================================================================
    -- COMMIT
    -- ================================================================
    COMMIT;

    RETURN ''SUCCESS: Work Order Issue completed.''
        || '' | Detail ID: ''        || V_FIRST_DETAIL_ID
        || '' | Work Order: ''       || V_WO_NAME
        || '' | Item: ''             || :V_COMP_ITEM_ID
        || '' | Qty Issued: ''       || :P_ISSUE_QUANTITY
        || '' | Unit Cost: ''        || V_UNIT_COST
        || '' | Extended Cost: ''    || V_EXTENDED_COST
        || '' | Debit (WIP): ''      || V_DEBIT_ACCOUNT
        || '' | Credit (Inv): ''     || V_CREDIT_ACCOUNT
        || '' | GL Period: ''        || V_GL_PERIOD_ID
        || '' | Component Status: '' || V_NEW_COMPONENT_STATUS;

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN ''ERROR: Unexpected failure - '' || SQLERRM;
END;
';