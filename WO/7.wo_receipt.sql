CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.WORK_ORDER_RECEIPT("P_WORK_ORDER_IDENTIFIER" VARCHAR, "P_LOCATION_IDENTIFIER" VARCHAR, "P_TRANSACTION_DATE" DATE, "P_QTY_TO_ACCEPT" NUMBER(16,6), "P_LOT_NO" VARCHAR DEFAULT null, "P_LOT_EXPIRATION_DATE" DATE DEFAULT null, "P_SERIAL_NO" VARCHAR DEFAULT null, "P_OVER_RECEIPT_ALLOWED" BOOLEAN DEFAULT FALSE)
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    -- Work Order Header fields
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
    V_WO_NAME               VARCHAR;
    V_SITE_ID               VARCHAR;
    
    -- Operation fields
    V_OP_ACTIVE             BOOLEAN;
    V_MAX_OP_NUMBER         NUMBER(10,0);

    -- Computed values
    V_REMAINING_QTY         NUMBER(16,6);
    V_NEW_QTY_ACCEPTED      NUMBER(16,6);
    V_NEW_QTY_REQUIRED      NUMBER(16,6);
    V_NEW_QTY_IN_PROGRESS   NUMBER(16,6);
    V_NEW_STATUS            VARCHAR;
    V_UNIT_COST             NUMBER(18,2);
    V_EXTENDED_COST         NUMBER(18,2);

    -- Ledger mapping
    V_CREDIT_ACCOUNT        VARCHAR;
    V_DEBIT_ACCOUNT         VARCHAR;
    V_TRANSACTION_SUB_ID    VARCHAR;

    -- Inventory check
    V_INV_RECORD_EXISTS     BOOLEAN DEFAULT FALSE;
    V_INV_RECORD_ID         VARCHAR;

    -- Outside-operation check
    V_HAS_OUTSIDE_OPS       BOOLEAN DEFAULT FALSE;

    -- Cost method / costing variables
    V_COST_METHOD           VARCHAR;
    V_STD_COST              NUMBER(18,6);
    V_IP_CURRENT_AVG_COST   NUMBER(18,6);
    V_IP_CURRENT_TOTAL_COST NUMBER(18,5);
    V_IP_CURRENT_QTY        NUMBER(18,6);
    V_IP_NEW_TOTAL_COST     NUMBER(18,5);
    V_IP_NEW_AVG_COST       NUMBER(18,6);

    -- Timestamps
    V_CURRENT_TS            TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()::TIMESTAMP_NTZ;

    -- *** NEW v2 variables ***
    V_GL_PERIOD_ID          VARCHAR;
    V_GL_YEAR_ID            VARCHAR;
    V_DEBIT_AMOUNT          NUMBER(18,2);
    V_CREDIT_AMOUNT         NUMBER(18,2);
    V_EFFECTIVE_PROJECT_ID  VARCHAR;
    V_ITEM_PROJECT_EXISTS   NUMBER;

    V_RESPONSE_JSON           VARCHAR;
    V_PARSED_JSON             VARIANT;
    V_STATUS                  VARCHAR;
    V_MESSAGE                 VARCHAR;
BEGIN


    -- =========================================================================
    -- PRECONDITION 1: Work Order exists (exclude deleted records)
    -- =========================================================================
    
    CALL GET_WORK_ORDER_DETAILS(:P_WORK_ORDER_IDENTIFIER) INTO :V_RESPONSE_JSON;
        
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
        
    IF (V_STATUS = ''SUCCESS'') THEN
        v_wo_id := V_PARSED_JSON[''data''][''work_order_id'']::VARCHAR;
        v_wo_status := V_PARSED_JSON[''data''][''status'']::VARCHAR;
        v_qty_required := V_PARSED_JSON[''data''][''quantity_required'']::NUMBER;
        v_qty_accepted := V_PARSED_JSON[''data''][''quantity_accepted__c'']::NUMBER;
        v_inventory_item := V_PARSED_JSON[''data''][''inventory_item'']::VARCHAR;
        v_wo_project_id := V_PARSED_JSON[''data''][''project_id__c'']::VARCHAR;
        v_parent_item := V_PARSED_JSON[''data''][''parent_item'']::VARCHAR;
        v_wo_total_cost := V_PARSED_JSON[''data''][''wo_total_cost'']::NUMBER;
        v_wo_closed   := V_PARSED_JSON[''data''][''wo_closed'']::BOOLEAN;
        v_division_id := V_PARSED_JSON[''data''][''division_id'']::VARCHAR;
        v_wo_name     := V_PARSED_JSON[''data''][''work_order_name'']::VARCHAR;
        v_site_id     := V_PARSED_JSON[''data''][''site_id'']::VARCHAR;
    ELSE
        ROLLBACK;
        RETURN COALESCE(V_MESSAGE,''ERROR: Work Order does not exist'');
    END IF;
    
    IF (V_WO_ID IS NULL) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order not found or has been deleted.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER
        );
    END IF;

    /* Get Location details */
    
    CALL GET_LOCATION_DETAILS(:v_division_id, :P_LOCATION_IDENTIFIER)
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
    
    SELECT company_id__c, cost_method__c
      INTO :v_company_id, :v_cost_method
      FROM division__c
     WHERE Id = :v_division_id;
     
    -- =========================================================================
    -- PRECONDITION 2: Work Order is not Closed
    -- =========================================================================
    IF (V_WO_CLOSED = TRUE OR V_WO_STATUS = ''Closed'') THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order is Closed. Receipt not allowed.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''current_status'',    :V_WO_STATUS
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 3: Status must be eligible for Receipt
    -- =========================================================================
    IF (V_WO_STATUS NOT IN (''Pick List records generated'',
                             ''Partial Receipt'',
                             ''Receipt completed'')) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Work Order Status is not eligible for Receipt. Must be "Pick List records generated", "Partial Receipt", or "Receipt completed".'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''current_status'',    :V_WO_STATUS
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 4: Operation is final OR Operation_Active__c = TRUE
    -- =========================================================================
    SELECT MAX(OPERATION_NUMBER__C)
    INTO   :V_MAX_OP_NUMBER
    FROM   WORK_ORDER_OPERATION__C
    WHERE  WORK_ORDER_ID__C = :V_WO_ID
      AND  ISDELETED = FALSE;

    IF (V_OP_ACTIVE = FALSE) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''WO Operation is not active '',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''final_operation'',   :V_MAX_OP_NUMBER
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 5: Quantity to accept > 0
    -- =========================================================================
    IF (P_QTY_TO_ACCEPT <= 0) THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Quantity to accept must be greater than zero.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''qty_to_accept'',     :P_QTY_TO_ACCEPT
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION 6: Quantity vs Remaining + Outside Ops check
    -- =========================================================================
    V_REMAINING_QTY := V_QTY_REQUIRED - NVL(V_QTY_ACCEPTED, 0);

    SELECT CASE WHEN COUNT(*) > 0 THEN TRUE ELSE FALSE END
    INTO   :V_HAS_OUTSIDE_OPS
    FROM   WORK_ORDER_OPERATION__C
    WHERE  WORK_ORDER_ID__C = :V_WO_ID
      AND  ISDELETED = FALSE
      AND  SCHEDULE_TYPE__C = ''Outside'';

    IF (P_QTY_TO_ACCEPT > V_REMAINING_QTY) THEN

        IF (V_HAS_OUTSIDE_OPS = TRUE) THEN
            ROLLBACK;
            RETURN OBJECT_CONSTRUCT(
                ''status'',            ''ERROR'',
                ''message'',           ''Over-Receipt is not allowed when Outside Operations exist.'',
                ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
                ''qty_to_accept'',     :P_QTY_TO_ACCEPT,
                ''remaining_qty'',     :V_REMAINING_QTY
            );
        END IF;

        IF (P_OVER_RECEIPT_ALLOWED = FALSE) THEN
            ROLLBACK;
            RETURN OBJECT_CONSTRUCT(
                ''status'',            ''ERROR'',
                ''message'',           ''Quantity to accept exceeds remaining quantity. Over-Receipt is not enabled.'',
                ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
                ''qty_to_accept'',     :P_QTY_TO_ACCEPT,
                ''remaining_qty'',     :V_REMAINING_QTY
            );
        END IF;

    END IF;

    -- =========================================================================
    -- STEP 1: Handle Over-Receipt – adjust Qty_Required if needed
    -- =========================================================================
    V_NEW_QTY_REQUIRED := V_QTY_REQUIRED;

    IF (P_QTY_TO_ACCEPT > V_REMAINING_QTY AND P_OVER_RECEIPT_ALLOWED = TRUE) THEN
        V_NEW_QTY_REQUIRED := NVL(V_QTY_ACCEPTED, 0) + P_QTY_TO_ACCEPT;
    END IF;

    -- =========================================================================
    -- STEP 2: Compute new Work Order quantities and status
    -- =========================================================================
    V_NEW_QTY_ACCEPTED    := NVL(V_QTY_ACCEPTED, 0) + P_QTY_TO_ACCEPT;
    V_NEW_QTY_IN_PROGRESS := V_NEW_QTY_REQUIRED - V_NEW_QTY_ACCEPTED;

    IF (V_NEW_QTY_ACCEPTED >= V_NEW_QTY_REQUIRED) THEN
        V_NEW_STATUS := ''Receipt completed'';
    ELSE
        V_NEW_STATUS := ''Partial Receipt'';
    END IF;

    -- Resolve effective project (input overrides WO-level)
    V_EFFECTIVE_PROJECT_ID := :v_wo_project_id;

    -- =========================================================================
    -- STEP 3: Update Inventory Item by Location (upsert)
    -- =========================================================================
    BEGIN TRANSACTION;

    BEGIN
        SELECT ID
        INTO   :V_INV_RECORD_ID
        FROM   INVENTORY_ITEM_BY_LOCATION__C
        WHERE  DIVISION__C  = :v_division_id
          AND  ITEM_NO__C   = :V_INVENTORY_ITEM
          AND  LOCATION__C  = :V_LOCATION_ID
          AND  NVL(LOT_NO__C,       ''N/A'') = NVL(:P_LOT_NO,       ''N/A'')
          AND  NVL(SERIAL_NO__C,    ''N/A'') = NVL(:P_SERIAL_NO,    ''N/A'')
          AND  NVL(PROJECT__C, ''N/A'') = NVL(:v_wo_project_id,   ''N/A'')
          AND  ISDELETED = FALSE
        LIMIT 1;

        V_INV_RECORD_EXISTS := TRUE;
    EXCEPTION
        WHEN OTHER THEN
            V_INV_RECORD_EXISTS := FALSE;
    END;

    IF (V_INV_RECORD_EXISTS = TRUE) THEN

        UPDATE INVENTORY_ITEM_BY_LOCATION__C
        SET    QUANTITY__C      = QUANTITY__C + :P_QTY_TO_ACCEPT,
               LASTMODIFIEDDATE = :V_CURRENT_TS,
               SYSTEMMODSTAMP   = :V_CURRENT_TS
        WHERE  ID = :V_INV_RECORD_ID;

    ELSE

        INSERT INTO INVENTORY_ITEM_BY_LOCATION__C (
            DIVISION__C,
            ITEM_NO__C,
            PROJECT__C,
            LOCATION__C,
            QUANTITY__C,
            LOT_NO__C,
            LOT_EXPIRATION_DATE__C,
            SERIAL_NO__C,
            SERIAL_STATUS__C,
            CREATEDDATE,
            LASTMODIFIEDDATE,
            SYSTEMMODSTAMP,
            ISDELETED
        )
        VALUES (
            :v_division_id,
            :V_INVENTORY_ITEM,
            :v_wo_project_id,
            :V_LOCATION_ID,
            :P_QTY_TO_ACCEPT,
            :P_LOT_NO,
            :P_LOT_EXPIRATION_DATE,
            :P_SERIAL_NO,
            CASE WHEN :P_SERIAL_NO IS NOT NULL THEN ''Active'' ELSE NULL END,
            :V_CURRENT_TS,
            :V_CURRENT_TS,
            :V_CURRENT_TS,
            FALSE
        );

    END IF;

    -- Ensure V_INV_RECORD_ID is populated (covers the new-insert path)
    SELECT ID INTO :V_INV_RECORD_ID
    FROM INVENTORY_ITEM_BY_LOCATION__C
    WHERE DIVISION__C = :v_division_id
      AND ITEM_NO__C  = :V_INVENTORY_ITEM
      AND LOCATION__C = :V_LOCATION_ID
      AND NVL(LOT_NO__C,    ''N/A'') = NVL(:P_LOT_NO,    ''N/A'')
      AND NVL(SERIAL_NO__C, ''N/A'') = NVL(:P_SERIAL_NO, ''N/A'')
      AND NVL(PROJECT__C,   ''N/A'') = NVL(:v_wo_project_id, ''N/A'')
      AND ISDELETED = FALSE
    LIMIT 1;

    -- =========================================================================
    -- STEP 3B (NEW): Resolve Unit Cost from Division Cost Method
    --          Standard Cost → ITEM_STD__C.STANDARD_TOTAL_COST__C (active)
    --          Weighted Avg  → ITEM_PROJECT__C.AVERAGE_COST__C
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
                   NVL(TOTAL_COST_VALUE__C, 0),
                   NVL(ONHAND_QUANTITY__C, 0)
              INTO :V_IP_CURRENT_AVG_COST,
                   :V_IP_CURRENT_TOTAL_COST,
                   :V_IP_CURRENT_QTY
              FROM ITEM_PROJECT__C
             WHERE PROJECT__C = :V_EFFECTIVE_PROJECT_ID
               AND ITEM__C    = :V_INVENTORY_ITEM
               AND ISDELETED  = FALSE
             LIMIT 1;
        EXCEPTION
            WHEN OTHER THEN
                V_IP_CURRENT_AVG_COST   := 0;
                V_IP_CURRENT_TOTAL_COST := 0;
                V_IP_CURRENT_QTY        := 0;
        END;

        -- For receipt under weighted avg, use WO total cost / qty
        -- to derive the unit cost being added to inventory
        IF (NVL(V_QTY_ACCEPTED, 0) = 0) THEN
            IF (V_NEW_QTY_REQUIRED > 0) THEN
                V_UNIT_COST := NVL(V_WO_TOTAL_COST, 0) / V_NEW_QTY_REQUIRED;
            ELSE
                ROLLBACK;
                RETURN OBJECT_CONSTRUCT(
                    ''status'',            ''ERROR'',
                    ''message'',           ''Cannot determine unit cost – required quantity is zero.'',
                    ''work_order_number'', :P_WORK_ORDER_IDENTIFIER
                );
            END IF;
        ELSE
            V_UNIT_COST := NVL(V_WO_TOTAL_COST, 0) / V_QTY_ACCEPTED;
        END IF;

    END IF;

    V_EXTENDED_COST := V_UNIT_COST * P_QTY_TO_ACCEPT;
    V_DEBIT_AMOUNT  := V_EXTENDED_COST;
    V_CREDIT_AMOUNT := V_EXTENDED_COST;

    -- =========================================================================
    -- STEP 3C: ITEM PROJECT — increment on-hand and update cost balances
    --          Standard Cost → increment qty and total cost; avg unchanged
    --          Weighted Avg  → increment qty, total cost; recalculate avg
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
            SET ONHAND_QUANTITY__C  = NVL(ONHAND_QUANTITY__C, 0) + :P_QTY_TO_ACCEPT,
                TOTAL_COST_VALUE__C = NVL(TOTAL_COST_VALUE__C, 0) + :V_EXTENDED_COST,
                LAST_RECEIPT_COST__C = :V_UNIT_COST,
                LAST_COST_UPDATE__C = :V_CURRENT_TS,
                LASTMODIFIEDDATE    = :V_CURRENT_TS,
                LASTMODIFIEDBYID    = ''SYSTEM''
            WHERE PROJECT__C = :V_EFFECTIVE_PROJECT_ID
              AND ITEM__C    = :V_INVENTORY_ITEM
              AND ISDELETED  = FALSE;

        ELSE  -- Weighted Average

            V_IP_NEW_TOTAL_COST := NVL(V_IP_CURRENT_TOTAL_COST, 0) + :V_EXTENDED_COST;

            -- New avg = (old_total + receipt_cost) / (old_qty + receipt_qty)
            IF (NVL(V_IP_CURRENT_QTY, 0) + :P_QTY_TO_ACCEPT > 0) THEN
                V_IP_NEW_AVG_COST := V_IP_NEW_TOTAL_COST
                    / (NVL(V_IP_CURRENT_QTY, 0) + :P_QTY_TO_ACCEPT);
            ELSE
                V_IP_NEW_AVG_COST := 0;
            END IF;

            UPDATE ITEM_PROJECT__C
            SET ONHAND_QUANTITY__C  = NVL(ONHAND_QUANTITY__C, 0) + :P_QTY_TO_ACCEPT,
                TOTAL_COST_VALUE__C = :V_IP_NEW_TOTAL_COST,
                AVERAGE_COST__C     = :V_IP_NEW_AVG_COST,
                LAST_RECEIPT_COST__C = :V_UNIT_COST,
                LAST_COST_UPDATE__C = :V_CURRENT_TS,
                LASTMODIFIEDDATE    = :V_CURRENT_TS,
                LASTMODIFIEDBYID    = ''SYSTEM''
            WHERE PROJECT__C = :V_EFFECTIVE_PROJECT_ID
              AND ITEM__C    = :V_INVENTORY_ITEM
              AND ISDELETED  = FALSE;

        END IF;

    ELSE
        INSERT INTO ITEM_PROJECT__C (
            ISDELETED, NAME, CREATEDDATE, CREATEDBYID,
            LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
            ITEM__C, PROJECT__C, ONHAND_QUANTITY__C,
            TOTAL_COST_VALUE__C, AVERAGE_COST__C,
            LAST_RECEIPT_COST__C, LAST_COST_UPDATE__C,
            SALESFORCE_RECORD_ID
        ) SELECT
            FALSE,
            ''IP-'' || :V_INVENTORY_ITEM || ''-'' || :V_EFFECTIVE_PROJECT_ID,
            :V_CURRENT_TS, ''SYSTEM'',
            :V_CURRENT_TS, ''SYSTEM'', :V_CURRENT_TS,
            :V_INVENTORY_ITEM, :V_EFFECTIVE_PROJECT_ID, :P_QTY_TO_ACCEPT,
            :V_EXTENDED_COST, :V_UNIT_COST,
            :V_UNIT_COST, :V_CURRENT_TS,
            NULL;
    END IF;

    -- =========================================================================
    -- STEP 5A: Resolve Ledger Mapping for WORCPT
    -- =========================================================================
    BEGIN
        SELECT CREDIT_ACCOUNT__C,
               DEBIT_ACCOUNT__C,
               TRANSACTION_SUB_ID__C
        INTO   :V_CREDIT_ACCOUNT,
               :V_DEBIT_ACCOUNT,
               :V_TRANSACTION_SUB_ID
        FROM   LEDGER_MAPPING__C
        WHERE  TRANSACTION_ID__C = ''WORCPT''
          AND  ISDELETED = FALSE
        LIMIT 1;
    EXCEPTION
        WHEN OTHER THEN
            ROLLBACK;
            RETURN OBJECT_CONSTRUCT(
                ''status'',            ''ERROR'',
                ''message'',           ''Ledger mapping not found for transaction WORCPT.'',
                ''work_order_number'', :P_WORK_ORDER_IDENTIFIER
            );
    END;

    -- =========================================================================
    -- STEP 5A2 (NEW): GL PERIOD LOOKUP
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
            ''message'',           ''GL Period not found for accounting date.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''transaction_date'',  :P_TRANSACTION_DATE
        );
    END IF;

    -- =========================================================================
    -- STEP 5B: Create Cost Transaction (WORCPT)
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
        :v_division_id,
        :V_INVENTORY_ITEM,
        :V_EFFECTIVE_PROJECT_ID,
        :V_LOCATION_ID,
        :P_QTY_TO_ACCEPT,
        :V_UNIT_COST,
        :V_EXTENDED_COST,
        ''I'',
        ''WORCPT'',
        :V_TRANSACTION_SUB_ID,
        :V_CREDIT_ACCOUNT,
        :V_DEBIT_ACCOUNT,
        :V_CURRENT_TS,
        :V_CURRENT_TS,
        :V_CURRENT_TS,
        FALSE,
        ''Receipt''
    );

    -- =========================================================================
    -- STEP 5C (NEW): GL TRANSACTIONS — debit + credit rows
    -- Debit  = Inventory account  (extended cost on debit side)
    -- Credit = WIP account        (extended cost on credit side)
    -- =========================================================================

    -- Debit entry (Inventory)
    INSERT INTO GL_TRANSACTIONS__C (
        COMPANYID, DIVISIONID__C, GLACCOUNT__C,
        ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
        DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
        CREATEDDATE, LASTMODIFIEDDATE,
        ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
    ) SELECT
        :V_COMPANY_ID,
        :v_division_id,
        :V_DEBIT_ACCOUNT,
        :P_TRANSACTION_DATE,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        :V_DEBIT_AMOUNT,
        0,
        :V_CURRENT_TS,
        :V_CURRENT_TS,
        :V_INVENTORY_ITEM,
        :V_EFFECTIVE_PROJECT_ID,
        ''Receipt'';

    -- Credit entry (WIP)
    INSERT INTO GL_TRANSACTIONS__C (
        COMPANYID, DIVISIONID__C, GLACCOUNT__C,
        ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
        DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
        CREATEDDATE, LASTMODIFIEDDATE,
        ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
    ) SELECT
        :V_COMPANY_ID,
        :v_division_id,
        :V_CREDIT_ACCOUNT,
        :P_TRANSACTION_DATE,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        0,
        :V_CREDIT_AMOUNT,
        :V_CURRENT_TS,
        :V_CURRENT_TS,
        :V_INVENTORY_ITEM,
        :V_EFFECTIVE_PROJECT_ID,
        ''Receipt'';

    -- =========================================================================
    -- STEP 5D: INSERT WORK ORDER RECEIPT RECORD
    -- =========================================================================
    INSERT INTO WORK_ORDER_RECEIPT__C (
        ISDELETED, NAME, CREATEDDATE, CREATEDBYID,
        LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
        WORK_ORDER_ID__C, INVENTORY_ITEM_ID__C, SITE_ID__C,
        LOCATION_ID__C, PROJECT_ID__C, DIVISION_ID__C,
        RECEIVED_QUANTITY__C, TRANSACTION_DATE__C, OPERATION_NUMBER__C,
        LOT_NO__C, LOT_EXPIRY__C, SERIAL_NUMBERS__C,
        STATUS__C, CREATED_BY__C, CREATED_DATE__C,
        LAST_MODIFIED_DATE__C, IS_DELETED__C,
        UNIT_COST__C, TOTAL_RECEIPT_COST__C, RECEIPT_TYPE__C
    )
    VALUES (
        FALSE,
        ''WOR-'' || :V_WO_NAME || ''-'' || TO_CHAR(:P_TRANSACTION_DATE, ''YYYYMMDD''),
        :V_CURRENT_TS, CURRENT_USER(),
        :V_CURRENT_TS, CURRENT_USER(), :V_CURRENT_TS,
        :V_WO_ID,
        :V_INVENTORY_ITEM,
        :V_SITE_ID,
        :V_INV_RECORD_ID,
        :V_EFFECTIVE_PROJECT_ID,
        :v_division_id,
        :P_QTY_TO_ACCEPT,
        :P_TRANSACTION_DATE,
        :V_MAX_OP_NUMBER,
        :P_LOT_NO,
        :P_LOT_EXPIRATION_DATE,
        :P_SERIAL_NO,
        :V_NEW_STATUS,
        CURRENT_USER(),
        :V_CURRENT_TS,
        :V_CURRENT_TS,
        FALSE,
        :V_UNIT_COST,
        :V_EXTENDED_COST,
        IFF(:V_NEW_STATUS = ''Receipt completed'', ''Final'', ''Partial'')
    );

    -- =========================================================================
    -- STEP 6: Update Work_Order__c Header
    -- =========================================================================
    UPDATE WORK_ORDER__C
    SET    QUANTITY_ACCEPTED__C = :V_NEW_QTY_ACCEPTED,
           QTY_COMPLETED__C    = :V_NEW_QTY_ACCEPTED,
           QTY_IN_PROGRESS__C  = :V_NEW_QTY_IN_PROGRESS,
           QTY_REQUIRED__C     = :V_NEW_QTY_REQUIRED,
           STATUS__C           = :V_NEW_STATUS,
           WO_CLOSED__C        = IFF(:V_NEW_STATUS = ''Receipt completed'', TRUE, WO_CLOSED__C),
           CLOSED_DATE__C      = IFF(:V_NEW_STATUS = ''Receipt completed'', :P_TRANSACTION_DATE, CLOSED_DATE__C),
           LASTMODIFIEDDATE    = :V_CURRENT_TS,
           LASTMODIFIEDBYID    = CURRENT_USER(),
           SYSTEMMODSTAMP      = :V_CURRENT_TS
    WHERE  ID = :V_WO_ID
      AND  ISDELETED = FALSE;

    -- =========================================================================
    -- STEP 7: Update Work Order Operation
    -- =========================================================================
    UPDATE WORK_ORDER_OPERATION__C
    SET    OPERATION_ACTIVE__C = CASE
               WHEN :V_NEW_STATUS = ''Receipt completed'' THEN FALSE
               ELSE OPERATION_ACTIVE__C
           END,
           OPERATION_STATUS__C = CASE
               WHEN :V_NEW_STATUS = ''Receipt completed'' THEN ''Complete''
               ELSE OPERATION_STATUS__C
           END,
           LASTMODIFIEDDATE    = :V_CURRENT_TS,
           SYSTEMMODSTAMP      = :V_CURRENT_TS
    WHERE  WORK_ORDER_ID__C = :V_WO_ID
      AND  ISDELETED = FALSE;

    -- =========================================================================
    -- COMMIT
    -- =========================================================================
    COMMIT;

    -- =========================================================================
    -- SUCCESS RESPONSE
    -- =========================================================================
    RETURN OBJECT_CONSTRUCT(
        ''status'',                ''SUCCESS'',
        ''message'',               ''Work Order Receipt processed successfully.'',
        ''work_order_number'',     :P_WORK_ORDER_IDENTIFIER,
        ''work_order_id'',         :V_WO_ID,
        ''previous_status'',       :V_WO_STATUS,
        ''new_status'',            :V_NEW_STATUS,
        ''qty_accepted_before'',   :V_QTY_ACCEPTED,
        ''qty_accepted_after'',    :V_NEW_QTY_ACCEPTED,
        ''qty_required'',          :V_NEW_QTY_REQUIRED,
        ''qty_in_progress'',       :V_NEW_QTY_IN_PROGRESS,
        ''unit_cost'',             :V_UNIT_COST,
        ''extended_cost'',         :V_EXTENDED_COST,
        ''transaction_id'',        ''WORCPT'',
        ''gl_period'',             :V_GL_PERIOD_ID,
        ''over_receipt_applied'',  IFF(:V_NEW_QTY_REQUIRED != :V_QTY_REQUIRED, TRUE, FALSE)
    );

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''status'',            ''ERROR'',
            ''message'',           ''Unexpected error during Work Order Receipt processing.'',
            ''work_order_number'', :P_WORK_ORDER_IDENTIFIER,
            ''error_code'',        SQLCODE,
            ''error_message'',     SQLERRM
        );
END;
';