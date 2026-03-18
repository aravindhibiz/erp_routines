CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.TIME_AND_QTY_BOOKING("P_WORK_ORDER_IDENTIFIER" VARCHAR, "P_OPERATION_NUMBER" NUMBER(38,0), "P_MFG_USER_IDENTIFIER" VARCHAR, "P_BOOKING_TYPE" VARCHAR, "P_TRANSACTION_DATE" DATE, "P_TIME_ENTRY_METHOD" VARCHAR, "P_HOURS" NUMBER(38,0) DEFAULT null, "P_TIME_IN" TIMESTAMP_NTZ(9) DEFAULT null, "P_TIME_OUT" TIMESTAMP_NTZ(9) DEFAULT null, "P_TIMER_DURATION" NUMBER(38,0) DEFAULT null, "P_QUANTITY" NUMBER(38,0) DEFAULT 0, "P_SETUP_INDICATOR" BOOLEAN DEFAULT FALSE)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE
    -- ---- Work Order fields ----
    V_WO_ID              VARCHAR;
    V_WO_STATUS          VARCHAR;
    V_WO_CLOSED          BOOLEAN;
    V_WO_ITEM_ID         VARCHAR;
    V_WO_PROJECT_ID      VARCHAR;
    V_WO_QTY_REQUIRED    NUMBER(12,2);
    V_WO_TYPE            VARCHAR;
    V_STATUS_NUM         NUMBER;

    -- ---- Work Order Operation fields ----
    V_OP_ID              VARCHAR;
    V_OP_ACTIVE          BOOLEAN;

    -- ---- Work Order Operation Actual fields ----
    V_OA_ID              VARCHAR;
    V_OA_QTY_COMPLETED   NUMBER(16,6) DEFAULT 0;

    -- ---- Resolved / calculated fields ----
    V_HOURS              NUMBER(16,6) DEFAULT 0;
    V_TRANSACTION_TYPE   VARCHAR;
    V_DEBIT_ACCOUNT      VARCHAR;
    V_CREDIT_ACCOUNT     VARCHAR;
    V_UNIT_COST          NUMBER(18,6) DEFAULT 0;
    V_EXTENDED_COST      NUMBER(18,2) DEFAULT 0;

    -- ---- Manufacturing User ----
    V_MFG_USER_VALID     VARCHAR;

    -- ---- NEW v2: GL Transaction fields ----
    V_GL_PERIOD_ID       VARCHAR;
    V_GL_YEAR_ID         VARCHAR;
    V_DEBIT_AMOUNT       NUMBER(18,2);
    V_CREDIT_AMOUNT      NUMBER(18,2);


    V_DIVISION_ID        VARCHAR(18);
    V_COMPANY_ID        VARCHAR(18);
    
    V_RESPONSE_JSON          VARCHAR;
    V_PARSED_JSON            VARIANT;
    V_STATUS                 VARCHAR;
    V_MESSAGE                VARCHAR;
    V_MFG_USER_ID            VARCHAR;
    
BEGIN

    -- ================================================================
    -- STEP 1 : VALIDATE MANUFACTURING USER
    -- ================================================================
    BEGIN
    
        SELECT ID
          INTO :V_MFG_USER_VALID
          FROM MANUFACTURING_USER__C
         WHERE (TRIM(UPPER(NAME)) = TRIM(UPPER(:P_MFG_USER_IDENTIFIER)) OR TRIM(UPPER(USER_NO__C)) = :P_MFG_USER_IDENTIFIER)
           AND USER_STATUS__C = ''Active'' LIMIT 1;
    EXCEPTION
        WHEN OTHER THEN
            V_MFG_USER_VALID := NULL;
    END;

    IF (:V_MFG_USER_VALID IS NULL) THEN
        RETURN ''ERROR: Manufacturing User not found or inactive. ID: '' || NVL(:P_MFG_USER_IDENTIFIER, ''NULL'');
    END IF;

    -- ================================================================
    -- STEP 2 : RESOLVE HOURS
    -- ================================================================
    IF (:P_TIME_ENTRY_METHOD = ''Hours'') THEN
        V_HOURS := NVL(:P_HOURS, 0);

    ELSEIF (:P_TIME_ENTRY_METHOD = ''TimeInOut'') THEN
        IF (:P_TIME_IN IS NULL OR :P_TIME_OUT IS NULL) THEN
            RETURN ''ERROR: Time In and Time Out are required for TimeInOut method.'';
        END IF;
        IF (:P_TIME_OUT <= :P_TIME_IN) THEN
            RETURN ''ERROR: Time Out must be after Time In.'';
        END IF;
        V_HOURS := TIMESTAMPDIFF(SECOND, :P_TIME_IN, :P_TIME_OUT) / 3600.0;

    ELSEIF (:P_TIME_ENTRY_METHOD = ''Timer'') THEN
        V_HOURS := NVL(:P_TIMER_DURATION, 0);

    ELSE
        RETURN ''ERROR: Invalid Time Entry Method. Valid values: Hours, TimeInOut, Timer.'';
    END IF;

    -- ---- Validate hours ----
    IF (:V_HOURS < 0) THEN
        RETURN ''ERROR: Hours cannot be negative. Resolved hours: '' || :V_HOURS;
    END IF;

    -- ---- Validate quantity ----
    IF (NVL(:P_QUANTITY, 0) < 0) THEN
        RETURN ''ERROR: Quantity cannot be negative.'';
    END IF;

    -- ---- At least one must be positive ----
    IF (:V_HOURS = 0 AND NVL(:P_QUANTITY, 0) = 0) THEN
        RETURN ''ERROR: Either Hours or Quantity must be greater than 0.'';
    END IF;

    -- ================================================================
    -- VALIDATE WORK ORDER
    -- ================================================================
    
    CALL GET_WORK_ORDER_DETAILS(:P_WORK_ORDER_IDENTIFIER) INTO :V_RESPONSE_JSON;
        
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
        
    IF (V_STATUS = ''SUCCESS'') THEN
        v_wo_id := V_PARSED_JSON[''data''][''work_order_id'']::VARCHAR;
        v_wo_type := V_PARSED_JSON[''data''][''work_order_type'']::VARCHAR;
        v_wo_status := V_PARSED_JSON[''data''][''status'']::VARCHAR;
        v_wo_qty_required := V_PARSED_JSON[''data''][''quantity'']::NUMBER;
        v_wo_closed := V_PARSED_JSON[''data''][''wo_closed'']::BOOLEAN;
        v_wo_project_id := V_PARSED_JSON[''data''][''project_id__c'']::VARCHAR;
        v_division_id := V_PARSED_JSON[''data''][''division_id'']::VARCHAR;
         v_wo_item_id := V_PARSED_JSON[''data''][''inventory_item'']::VARCHAR; 
            
    ELSE
        ROLLBACK;
        RETURN COALESCE(V_MESSAGE,''ERROR: Work Order does not exist'');
    END IF;

    -- ---- Work Order must not be closed ----
    IF (:V_WO_CLOSED = TRUE) THEN
        RETURN ''ERROR: Work Order is closed. Booking not allowed.'';
    END IF;

    -- ---- Status validation based on actual picklist values ----
    IF (:V_WO_STATUS NOT IN (
            ''Pick List records generated'',
            ''Partial Receipt'',
            ''Receipt completed''
        )) THEN
    
        RETURN ''ERROR: Work Order status ('' || :V_WO_STATUS ||
               '') does not allow booking. Allowed statuses: '' ||
               ''Pick List records generated, Partial Receipt, Receipt completed.'';
    
    END IF;

    SELECT company_id__c
      INTO :v_company_id
      FROM division__c
     WHERE Id = :v_division_id;
     
    -- ================================================================
    -- VALIDATE WORK ORDER OPERATION
    -- ================================================================
    BEGIN
        SELECT ID, OPERATION_ACTIVE__C
          INTO :V_OP_ID, :V_OP_ACTIVE
          FROM WORK_ORDER_OPERATION__C
         WHERE WORK_ORDER_ID__C  = :V_WO_ID
           AND OPERATION_NUMBER__C = :P_OPERATION_NUMBER
           AND ISDELETED = FALSE;
    EXCEPTION
        WHEN OTHER THEN
            RETURN ''ERROR: Work Order Operation not found. WO: ''
                || :V_WO_ID || '', Operation#: '' || :P_OPERATION_NUMBER;
    END;

    IF (:V_OP_ACTIVE = FALSE) THEN
        RETURN ''ERROR: Operation is already completed (inactive).'';
    END IF;

    -- ================================================================
    -- STEP 3 : DETERMINE TRANSACTION TYPE
    -- ================================================================
    IF (:P_BOOKING_TYPE = ''Labor'') THEN
        V_TRANSACTION_TYPE := ''OPLAB'';
    ELSEIF (:P_BOOKING_TYPE = ''Machine'') THEN
        V_TRANSACTION_TYPE := ''OPMACH'';
    ELSE
        RETURN ''ERROR: Invalid Booking Type. Valid values: Labor, Machine.'';
    END IF;

    -- ================================================================
    -- STEP 4 : DUPLICATE CHECK
    -- ================================================================
    -- TODO: COST_TRANSACTIONS__C currently lacks WO_OPERATION_ID and
    --       MFG_USER_ID columns. Add these to enable precise duplicate
    --       detection. For now, duplicate prevention is deferred.
    -- ================================================================

    -- ================================================================
    -- STEP 5 : LOOK UP GL ACCOUNTS (from LEDGER_MAPPING__C)
    -- ================================================================
    BEGIN
        SELECT DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C
          INTO :V_DEBIT_ACCOUNT, :V_CREDIT_ACCOUNT
          FROM LEDGER_MAPPING__C
         WHERE TRANSACTION_ID__C = :V_TRANSACTION_TYPE
           AND ISDELETED = FALSE
         LIMIT 1;
    EXCEPTION
        WHEN OTHER THEN
            RETURN ''ERROR: GL Account mapping not found for transaction type: '' || :V_TRANSACTION_TYPE;
    END;

    IF (:V_DEBIT_ACCOUNT IS NULL OR :V_CREDIT_ACCOUNT IS NULL) THEN
        RETURN ''ERROR: Incomplete GL Account mapping for: '' || :V_TRANSACTION_TYPE;
    END IF;

    -- ================================================================
    -- STEP 5B (NEW): GL PERIOD LOOKUP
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
    -- STEP 6 : CALCULATE COST (Hours × STANDARD_TOTAL_COST__C)
    -- ================================================================
    IF (:V_HOURS > 0) THEN
        BEGIN
            SELECT STANDARD_TOTAL_COST__C
              INTO :V_UNIT_COST
              FROM ITEM_STD__C
             WHERE ITEM_ID__C = :V_WO_ITEM_ID
               AND ISDELETED  = FALSE
             LIMIT 1;
        EXCEPTION
            WHEN OTHER THEN
                RETURN ''ERROR: Standard cost not found for item: '' || :V_WO_ITEM_ID;
        END;

        IF (:V_UNIT_COST IS NULL OR :V_UNIT_COST = 0) THEN
            RETURN ''ERROR: Missing or zero standard cost for item: '' || :V_WO_ITEM_ID;
        END IF;

        V_EXTENDED_COST := :V_HOURS * :V_UNIT_COST;
        V_DEBIT_AMOUNT  := V_EXTENDED_COST;
        V_CREDIT_AMOUNT := V_EXTENDED_COST;
    END IF;

    -- ================================================================
    -- DML OPERATIONS
    -- ================================================================
    BEGIN TRANSACTION;

    -- ----------------------------------------------------------------
    -- STEP 6b : CREATE COST TRANSACTION (only when Hours > 0)
    -- ----------------------------------------------------------------
    IF (:V_HOURS > 0) THEN

        INSERT INTO COST_TRANSACTIONS__C (
            ISDELETED,
            CREATEDDATE,
            CREATEDBYID,
            LASTMODIFIEDDATE,
            LASTMODIFIEDBYID,
            SYSTEMMODSTAMP,
            ACCOUNTING_DATE__C,
            DIVISION__C,
            ITEM_ID__C,
            PROJECT_ID__C,
            TRANSACTION_QUANTITY__C,
            UNIT_COST__C,
            EXTENDED_COST__C,
            QTY_IMPACT__C,
            CREDIT_ACCOUNT__C,
            DEBIT_ACCOUNT__C,
            TRANSACTION_ID__C,
            TRANSACTION_SUB_ID__C,
            LOCATION_ID__C,
            TRANSACTION_TYPE__C
        )
        VALUES (
            FALSE,
            CURRENT_TIMESTAMP(),
            :V_MFG_USER_VALID,
            CURRENT_TIMESTAMP(),
            :V_MFG_USER_VALID,
            CURRENT_TIMESTAMP(),
            :P_TRANSACTION_DATE,
            :v_division_id,
            :V_WO_ITEM_ID,
            :V_WO_PROJECT_ID,
            :V_HOURS,
            :V_UNIT_COST,
            :V_EXTENDED_COST,
            NULL,
            :V_CREDIT_ACCOUNT,
            :V_DEBIT_ACCOUNT,
            :V_TRANSACTION_TYPE,
            NULL,
            NULL,
            :P_BOOKING_TYPE
        );

        -- ----------------------------------------------------------------
        -- STEP 6C (NEW): GL TRANSACTIONS — debit + credit rows
        -- Debit  = WIP account       (extended cost on debit side)
        -- Credit = Clearing account   (extended cost on credit side)
        -- ----------------------------------------------------------------

        -- Debit entry (WIP)
        INSERT INTO GL_TRANSACTIONS__C (
            COMPANYID, DIVISIONID__C, GLACCOUNT__C,
            ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
            DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
            CREATEDDATE, LASTMODIFIEDDATE,
            ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
        ) SELECT
            :v_company_id,
            :v_division_id,
            :V_DEBIT_ACCOUNT,
            :P_TRANSACTION_DATE,
            :V_GL_YEAR_ID,
            :V_GL_PERIOD_ID,
            :V_DEBIT_AMOUNT,
            0,
            CURRENT_TIMESTAMP(),
            CURRENT_TIMESTAMP(),
            :V_WO_ITEM_ID,
            :V_WO_PROJECT_ID,
            :P_BOOKING_TYPE;

        -- Credit entry (Clearing)
        INSERT INTO GL_TRANSACTIONS__C (
            COMPANYID, DIVISIONID__C, GLACCOUNT__C,
            ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
            DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
            CREATEDDATE, LASTMODIFIEDDATE,
            ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
        ) SELECT
            :v_company_id,
            :v_division_id,
            :V_CREDIT_ACCOUNT,
            :P_TRANSACTION_DATE,
            :V_GL_YEAR_ID,
            :V_GL_PERIOD_ID,
            0,
            :V_CREDIT_AMOUNT,
            CURRENT_TIMESTAMP(),
            CURRENT_TIMESTAMP(),
            :V_WO_ITEM_ID,
            :V_WO_PROJECT_ID,
            :P_BOOKING_TYPE;

    END IF;

    -- ----------------------------------------------------------------
    -- STEP 7 : UPDATE WORK ORDER OPERATION (Cumulative hours)
    -- ----------------------------------------------------------------
    IF (:P_BOOKING_TYPE = ''Labor'') THEN
        UPDATE WORK_ORDER_OPERATION__C
           SET LABOR_HOURS_BOOKED__C = NVL(LABOR_HOURS_BOOKED__C, 0) + :V_HOURS,
               SETUP_HOUR__C        = CASE
                                        WHEN :P_SETUP_INDICATOR = TRUE
                                        THEN NVL(SETUP_HOUR__C, 0) + :V_HOURS
                                        ELSE SETUP_HOUR__C
                                      END,
               OPERATION_STATUS__C  = ''In Progress'',
               LASTMODIFIEDDATE     = CURRENT_TIMESTAMP(),
               LASTMODIFIEDBYID     = :V_MFG_USER_VALID,
               SYSTEMMODSTAMP       = CURRENT_TIMESTAMP()
         WHERE ID = :V_OP_ID;

    ELSEIF (:P_BOOKING_TYPE = ''Machine'') THEN
        UPDATE WORK_ORDER_OPERATION__C
           SET MACHINE_HOURS_BOOKED__C = NVL(MACHINE_HOURS_BOOKED__C, 0) + :V_HOURS,
               SETUP_HOUR__C          = CASE
                                          WHEN :P_SETUP_INDICATOR = TRUE
                                          THEN NVL(SETUP_HOUR__C, 0) + :V_HOURS
                                          ELSE SETUP_HOUR__C
                                        END,
               OPERATION_STATUS__C    = ''In Progress'',
               LASTMODIFIEDDATE       = CURRENT_TIMESTAMP(),
               LASTMODIFIEDBYID       = :V_MFG_USER_VALID,
               SYSTEMMODSTAMP         = CURRENT_TIMESTAMP()
         WHERE ID = :V_OP_ID;
    END IF;

    -- ----------------------------------------------------------------
    -- STEP 8 : UPDATE / INSERT WORK ORDER OPERATION ACTUAL (Qty > 0)
    -- ----------------------------------------------------------------
    IF (NVL(:P_QUANTITY, 0) > 0) THEN

        V_OA_ID := NULL;
        V_OA_QTY_COMPLETED := 0;

        BEGIN
            SELECT ID, NVL(QUANTITY_COMPLETED__C, 0)
              INTO :V_OA_ID, :V_OA_QTY_COMPLETED
              FROM WORK_ORDER_OPERATION_ACTUAL__C
             WHERE WORK_ORDER_ID__C   = :V_WO_ID
               AND WO_OPERATION_ID__C = :V_OP_ID
               AND ISDELETED = FALSE
             LIMIT 1;
        EXCEPTION
            WHEN OTHER THEN
                V_OA_ID := NULL;
                V_OA_QTY_COMPLETED := 0;
        END;

        IF (:V_OA_ID IS NOT NULL) THEN
            UPDATE WORK_ORDER_OPERATION_ACTUAL__C
               SET QUANTITY_COMPLETED__C = NVL(QUANTITY_COMPLETED__C, 0) + :P_QUANTITY,
                   LASTMODIFIEDDATE      = CURRENT_TIMESTAMP(),
                   LASTMODIFIEDBYID      = :V_MFG_USER_VALID,
                   SYSTEMMODSTAMP        = CURRENT_TIMESTAMP()
             WHERE ID = :V_OA_ID;
        ELSE
            INSERT INTO WORK_ORDER_OPERATION_ACTUAL__C (
                ISDELETED,
                CREATEDDATE,
                CREATEDBYID,
                LASTMODIFIEDDATE,
                LASTMODIFIEDBYID,
                SYSTEMMODSTAMP,
                WORK_ORDER_ID__C,
                WO_OPERATION_ID__C,
                QUANTITY_COMPLETED__C,
                QUANTITY_MOVED__C,
                QUANTITY_ACCEPTED__C,
                QUANTITY_AVAILABLE__C,
                ACTUAL_START_DATE__C
            )
            VALUES (
                FALSE,
                CURRENT_TIMESTAMP(),
                :V_MFG_USER_VALID,
                CURRENT_TIMESTAMP(),
                :V_MFG_USER_VALID,
                CURRENT_TIMESTAMP(),
                :V_WO_ID,
                :V_OP_ID,
                :P_QUANTITY,
                0,
                0,
                0,
                :P_TRANSACTION_DATE
            );
        END IF;

        V_OA_QTY_COMPLETED := NVL(:V_OA_QTY_COMPLETED, 0) + :P_QUANTITY;
    END IF;

    -- ----------------------------------------------------------------
    -- STEP 9 : CHECK OPERATION COMPLETION STATUS
    -- ----------------------------------------------------------------
    IF (NVL(:P_QUANTITY, 0) > 0
        AND :V_OA_QTY_COMPLETED >= NVL(:V_WO_QTY_REQUIRED, 0)) THEN

        UPDATE WORK_ORDER_OPERATION__C
           SET OPERATION_ACTIVE__C  = FALSE,
               OPERATION_STATUS__C  = ''Complete'',
               LASTMODIFIEDDATE     = CURRENT_TIMESTAMP(),
               LASTMODIFIEDBYID     = :V_MFG_USER_VALID,
               SYSTEMMODSTAMP       = CURRENT_TIMESTAMP()
         WHERE ID = :V_OP_ID;

        UPDATE WORK_ORDER_OPERATION_ACTUAL__C
           SET ACTUAL_COMPLETION_DATE__C = :P_TRANSACTION_DATE,
               LASTMODIFIEDDATE          = CURRENT_TIMESTAMP(),
               LASTMODIFIEDBYID          = :V_MFG_USER_VALID,
               SYSTEMMODSTAMP            = CURRENT_TIMESTAMP()
         WHERE ID = :V_OA_ID;
    END IF;

    -- ----------------------------------------------------------------
    -- STEP 10 : UPDATE WORK ORDER SUMMARY
    -- ----------------------------------------------------------------
    UPDATE WORK_ORDER__C
       SET LASTMODIFIEDDATE = CURRENT_TIMESTAMP(),
           LASTMODIFIEDBYID = :V_MFG_USER_VALID,
           SYSTEMMODSTAMP   = CURRENT_TIMESTAMP()
     WHERE ID = :V_WO_ID;

    -- ----------------------------------------------------------------
    -- STEP 10B : ACCUMULATE WO COST
    -- ----------------------------------------------------------------
    IF (:V_HOURS > 0) THEN
        MERGE INTO WORK_ORDER_COST__C T
        USING (SELECT :V_WO_ID AS WO_ID) S
        ON    T.WORK_ORDER_ID__C = S.WO_ID
          AND T.ISDELETED = FALSE
        WHEN MATCHED THEN UPDATE SET
            LABOR_COST__C   = CASE WHEN :P_BOOKING_TYPE = ''Labor''
                                   THEN NVL(T.LABOR_COST__C, 0) + :V_EXTENDED_COST
                                   ELSE T.LABOR_COST__C END,
            MACHINE_COST__C = CASE WHEN :P_BOOKING_TYPE = ''Machine''
                                   THEN NVL(T.MACHINE_COST__C, 0) + :V_EXTENDED_COST
                                   ELSE T.MACHINE_COST__C END,
            TOTAL_COST__C   = NVL(T.MATERIAL_COST__C, 0)
                            + CASE WHEN :P_BOOKING_TYPE = ''Labor''
                                   THEN NVL(T.LABOR_COST__C, 0) + :V_EXTENDED_COST
                                   ELSE NVL(T.LABOR_COST__C, 0) END
                            + CASE WHEN :P_BOOKING_TYPE = ''Machine''
                                   THEN NVL(T.MACHINE_COST__C, 0) + :V_EXTENDED_COST
                                   ELSE NVL(T.MACHINE_COST__C, 0) END
                            + NVL(T.OVERHEAD_COST__C, 0),
            LASTMODIFIEDDATE = CURRENT_TIMESTAMP(),
            LASTMODIFIEDBYID = :V_MFG_USER_VALID
        WHEN NOT MATCHED THEN INSERT (
            ISDELETED, CREATEDDATE, CREATEDBYID,
            LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
            WORK_ORDER_ID__C,
            LABOR_COST__C, MACHINE_COST__C,
            MATERIAL_COST__C, OVERHEAD_COST__C, TOTAL_COST__C
        ) VALUES (
            FALSE, CURRENT_TIMESTAMP(), :V_MFG_USER_VALID,
            CURRENT_TIMESTAMP(), :V_MFG_USER_VALID, CURRENT_TIMESTAMP(),
            :V_WO_ID,
            CASE WHEN :P_BOOKING_TYPE = ''Labor''   THEN :V_EXTENDED_COST ELSE 0 END,
            CASE WHEN :P_BOOKING_TYPE = ''Machine'' THEN :V_EXTENDED_COST ELSE 0 END,
            0, 0, :V_EXTENDED_COST
        );
    END IF;

    -- ================================================================
    -- SUCCESS RESPONSE
    -- ================================================================
    COMMIT;

    RETURN ''SUCCESS: Time & Quantity Booking completed.''
        || '' | WO: ''           || :V_WO_ID
        || '' | Operation#: ''   || :P_OPERATION_NUMBER
        || '' | Booking Type: '' || :P_BOOKING_TYPE
        || '' | Hours: ''        || :V_HOURS
        || '' | Quantity: ''     || NVL(:P_QUANTITY, 0)
        || '' | Extended Cost: ''|| NVL(:V_EXTENDED_COST, 0)
        || '' | GL Period: ''    || NVL(:V_GL_PERIOD_ID, ''N/A'');

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN ''ERROR: Unexpected failure — '' || SQLERRM;
END;
';