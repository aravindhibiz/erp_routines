CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.TIME_AND_QTY_BOOKING_REVERSAL("P_WORK_ORDER_IDENTIFIER" VARCHAR, "P_OPERATION_NUMBER" NUMBER(38,0), "P_MFG_USER_IDENTIFIER" VARCHAR, "P_BOOKING_TYPE" VARCHAR, "P_TRANSACTION_DATE" DATE, "P_HOURS_TO_REVERSE" NUMBER(16,6) DEFAULT 0, "P_QUANTITY_TO_REVERSE" NUMBER(38,0) DEFAULT 0, "P_SETUP_INDICATOR" BOOLEAN DEFAULT FALSE, "P_REVERSAL_REASON" VARCHAR DEFAULT null)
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

    -- ---- Work Order Operation fields ----
    V_OP_ID              VARCHAR;
    V_OP_ACTIVE          BOOLEAN;
    V_LABOR_HOURS_BOOKED NUMBER(16,6) DEFAULT 0;
    V_MACHINE_HOURS_BOOKED NUMBER(16,6) DEFAULT 0;
    V_SETUP_HOURS_BOOKED NUMBER(16,6) DEFAULT 0;

    -- ---- Work Order Operation Actual fields ----
    V_OA_ID              VARCHAR;
    V_OA_QTY_COMPLETED   NUMBER(16,6) DEFAULT 0;

    -- ---- Resolved / calculated fields ----
    V_HOURS              NUMBER(16,6) DEFAULT 0;
    V_QUANTITY           NUMBER(38,0) DEFAULT 0;
    V_TRANSACTION_TYPE   VARCHAR;
    V_DEBIT_ACCOUNT      VARCHAR;
    V_CREDIT_ACCOUNT     VARCHAR;
    V_UNIT_COST          NUMBER(18,6) DEFAULT 0;
    V_EXTENDED_COST      NUMBER(18,2) DEFAULT 0;

    -- ---- Manufacturing User ----
    V_MFG_USER_VALID     VARCHAR;

    -- ---- GL Transaction fields ----
    V_GL_PERIOD_ID       VARCHAR;
    V_GL_YEAR_ID         VARCHAR;
    V_DEBIT_AMOUNT       NUMBER(18,2);
    V_CREDIT_AMOUNT      NUMBER(18,2);

    -- ---- Division / Company ----
    V_DIVISION_ID        VARCHAR(18);
    V_COMPANY_ID         VARCHAR(18);

    -- ---- Helper procedure response ----
    V_RESPONSE_JSON      VARCHAR;
    V_PARSED_JSON        VARIANT;
    V_STATUS             VARCHAR;
    V_MESSAGE            VARCHAR;

    -- ---- Post-reversal state ----
    V_NEW_QTY_COMPLETED  NUMBER(16,6) DEFAULT 0;

BEGIN

    -- ================================================================
    -- STEP 1 : VALIDATE MANUFACTURING USER
    -- ================================================================
    BEGIN
        SELECT ID
          INTO :V_MFG_USER_VALID
          FROM MANUFACTURING_USER__C
         WHERE (TRIM(UPPER(NAME)) = TRIM(UPPER(:P_MFG_USER_IDENTIFIER))
                OR TRIM(UPPER(USER_NO__C)) = :P_MFG_USER_IDENTIFIER)
           AND USER_STATUS__C = ''Active''
         LIMIT 1;
    EXCEPTION
        WHEN OTHER THEN
            V_MFG_USER_VALID := NULL;
    END;

    IF (:V_MFG_USER_VALID IS NULL) THEN
        RETURN ''ERROR: Manufacturing User not found or inactive. ID: ''
            || NVL(:P_MFG_USER_IDENTIFIER, ''NULL'');
    END IF;

    -- ================================================================
    -- STEP 2 : VALIDATE REVERSAL INPUTS
    -- ================================================================
    V_HOURS    := NVL(:P_HOURS_TO_REVERSE, 0);
    V_QUANTITY := NVL(:P_QUANTITY_TO_REVERSE, 0);

    IF (:V_HOURS < 0) THEN
        RETURN ''ERROR: Hours to reverse cannot be negative. Value: '' || :V_HOURS;
    END IF;

    IF (:V_QUANTITY < 0) THEN
        RETURN ''ERROR: Quantity to reverse cannot be negative. Value: '' || :V_QUANTITY;
    END IF;

    IF (:V_HOURS = 0 AND :V_QUANTITY = 0) THEN
        RETURN ''ERROR: Either Hours or Quantity to reverse must be greater than 0.'';
    END IF;

    -- ================================================================
    -- STEP 3 : VALIDATE WORK ORDER
    -- ================================================================
    CALL GET_WORK_ORDER_DETAILS(:P_WORK_ORDER_IDENTIFIER) INTO :V_RESPONSE_JSON;

    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS      := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE     := V_PARSED_JSON:"message"::VARCHAR;

    IF (V_STATUS = ''SUCCESS'') THEN
        V_WO_ID           := V_PARSED_JSON[''data''][''work_order_id'']::VARCHAR;
        V_WO_TYPE         := V_PARSED_JSON[''data''][''work_order_type'']::VARCHAR;
        V_WO_STATUS       := V_PARSED_JSON[''data''][''status'']::VARCHAR;
        V_WO_QTY_REQUIRED := V_PARSED_JSON[''data''][''quantity'']::NUMBER;
        V_WO_CLOSED       := V_PARSED_JSON[''data''][''wo_closed'']::BOOLEAN;
        V_WO_PROJECT_ID   := V_PARSED_JSON[''data''][''project_id__c'']::VARCHAR;
        V_DIVISION_ID     := V_PARSED_JSON[''data''][''division_id'']::VARCHAR;
        V_WO_ITEM_ID      := V_PARSED_JSON[''data''][''inventory_item'']::VARCHAR;
    ELSE
        RETURN COALESCE(V_MESSAGE, ''ERROR: Work Order does not exist'');
    END IF;

    -- ---- Work Order must not be closed ----
    IF (:V_WO_CLOSED = TRUE) THEN
        RETURN ''ERROR: Work Order is closed. Reversal not allowed.'';
    END IF;

    -- ---- Status validation: same statuses that allow booking ----
    IF (:V_WO_STATUS NOT IN (
            ''Pick List records generated'',
            ''Partial Receipt'',
            ''Receipt completed''
        )) THEN
        RETURN ''ERROR: Work Order status ('' || :V_WO_STATUS
            || '') does not allow reversal. Allowed statuses: ''
            || ''Pick List records generated, Partial Receipt, Receipt completed.'';
    END IF;

    -- ---- Retrieve Company ID from Division ----
    SELECT COMPANY_ID__C
      INTO :V_COMPANY_ID
      FROM DIVISION__C
     WHERE ID = :V_DIVISION_ID;

    -- ================================================================
    -- STEP 4 : VALIDATE WORK ORDER OPERATION
    -- ================================================================
    BEGIN
        SELECT ID,
               OPERATION_ACTIVE__C,
               NVL(LABOR_HOURS_BOOKED__C, 0),
               NVL(MACHINE_HOURS_BOOKED__C, 0),
               NVL(SETUP_HOUR__C, 0)
          INTO :V_OP_ID,
               :V_OP_ACTIVE,
               :V_LABOR_HOURS_BOOKED,
               :V_MACHINE_HOURS_BOOKED,
               :V_SETUP_HOURS_BOOKED
          FROM WORK_ORDER_OPERATION__C
         WHERE WORK_ORDER_ID__C    = :V_WO_ID
           AND OPERATION_NUMBER__C = :P_OPERATION_NUMBER
           AND ISDELETED = FALSE;
    EXCEPTION
        WHEN OTHER THEN
            RETURN ''ERROR: Work Order Operation not found. WO: ''
                || :V_WO_ID || '', Operation#: '' || :P_OPERATION_NUMBER;
    END;

    -- NOTE: Unlike booking, we allow reversal on inactive (completed)
    --       operations since the reversal may need to undo an earlier
    --       booking that caused the completion.

    -- ================================================================
    -- STEP 5 : OVER-REVERSAL GUARD — HOURS
    -- ================================================================
    IF (:P_BOOKING_TYPE = ''Labor'') THEN
        IF (:V_HOURS > :V_LABOR_HOURS_BOOKED) THEN
            RETURN ''ERROR: Cannot reverse '' || :V_HOURS
                || '' labor hours. Only '' || :V_LABOR_HOURS_BOOKED
                || '' hours are currently booked on Operation#'' || :P_OPERATION_NUMBER || ''.'';
        END IF;
        -- Guard setup hours if setup indicator is set
        IF (:P_SETUP_INDICATOR = TRUE AND :V_HOURS > :V_SETUP_HOURS_BOOKED) THEN
            RETURN ''ERROR: Cannot reverse '' || :V_HOURS
                || '' setup hours. Only '' || :V_SETUP_HOURS_BOOKED
                || '' setup hours are currently booked.'';
        END IF;

    ELSEIF (:P_BOOKING_TYPE = ''Machine'') THEN
        IF (:V_HOURS > :V_MACHINE_HOURS_BOOKED) THEN
            RETURN ''ERROR: Cannot reverse '' || :V_HOURS
                || '' machine hours. Only '' || :V_MACHINE_HOURS_BOOKED
                || '' hours are currently booked on Operation#'' || :P_OPERATION_NUMBER || ''.'';
        END IF;
        IF (:P_SETUP_INDICATOR = TRUE AND :V_HOURS > :V_SETUP_HOURS_BOOKED) THEN
            RETURN ''ERROR: Cannot reverse '' || :V_HOURS
                || '' setup hours. Only '' || :V_SETUP_HOURS_BOOKED
                || '' setup hours are currently booked.'';
        END IF;
    ELSE
        RETURN ''ERROR: Invalid Booking Type. Valid values: Labor, Machine.'';
    END IF;

    -- ================================================================
    -- STEP 5B : OVER-REVERSAL GUARD — QUANTITY
    -- ================================================================
    IF (:V_QUANTITY > 0) THEN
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

        IF (:V_OA_ID IS NULL) THEN
            RETURN ''ERROR: No quantity has been booked on this operation. ''
                || ''Cannot reverse '' || :V_QUANTITY || '' units.'';
        END IF;

        IF (:V_QUANTITY > :V_OA_QTY_COMPLETED) THEN
            RETURN ''ERROR: Cannot reverse '' || :V_QUANTITY
                || '' units. Only '' || :V_OA_QTY_COMPLETED
                || '' units are currently booked on Operation#'' || :P_OPERATION_NUMBER || ''.'';
        END IF;
    END IF;

    -- ================================================================
    -- STEP 6 : DETERMINE TRANSACTION TYPE
    -- ================================================================
    IF (:P_BOOKING_TYPE = ''Labor'') THEN
        V_TRANSACTION_TYPE := ''OPLAB'';
    ELSEIF (:P_BOOKING_TYPE = ''Machine'') THEN
        V_TRANSACTION_TYPE := ''OPMACH'';
    END IF;

    -- ================================================================
    -- STEP 7 : LOOK UP GL ACCOUNTS (from LEDGER_MAPPING__C)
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
            RETURN ''ERROR: GL Account mapping not found for transaction type: ''
                || :V_TRANSACTION_TYPE;
    END;

    IF (:V_DEBIT_ACCOUNT IS NULL OR :V_CREDIT_ACCOUNT IS NULL) THEN
        RETURN ''ERROR: Incomplete GL Account mapping for: '' || :V_TRANSACTION_TYPE;
    END IF;

    -- ================================================================
    -- STEP 8 : GL PERIOD LOOKUP (for reversal date)
    -- ================================================================
    SELECT GP.ID, GP.FISCAL_YEAR__C
      INTO :V_GL_PERIOD_ID, :V_GL_YEAR_ID
      FROM GL_PERIOD__C GP
     WHERE :P_TRANSACTION_DATE BETWEEN GP.PERIOD_START_DATE__C AND GP.PERIOD_END_DATE__C
     LIMIT 1;

    IF (V_GL_PERIOD_ID IS NULL OR V_GL_YEAR_ID IS NULL) THEN
        RETURN ''ERROR: GL Period not found for reversal date "''
            || :P_TRANSACTION_DATE || ''".'' ;
    END IF;

    -- ================================================================
    -- STEP 9 : CALCULATE REVERSAL COST (Hours × STANDARD_TOTAL_COST__C)
    --          Cost is negative to offset the original booking.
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

        -- Negative extended cost for the reversal
        V_EXTENDED_COST := -1 * (:V_HOURS * :V_UNIT_COST);
        V_DEBIT_AMOUNT  := ABS(:V_EXTENDED_COST);
        V_CREDIT_AMOUNT := ABS(:V_EXTENDED_COST);
    END IF;

    -- ================================================================
    -- DML OPERATIONS
    -- ================================================================
    BEGIN TRANSACTION;

    -- ----------------------------------------------------------------
    -- STEP 10 : CREATE REVERSAL COST TRANSACTION (only when Hours > 0)
    --           Extended cost is negative; GL accounts are SWAPPED
    --           (original debit → credit, original credit → debit)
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
            :V_DIVISION_ID,
            :V_WO_ITEM_ID,
            :V_WO_PROJECT_ID,
            -1 * :V_HOURS,                   -- Negative quantity for reversal
            :V_UNIT_COST,                     -- Same unit cost
            :V_EXTENDED_COST,                 -- Negative extended cost
            NULL,
            :V_DEBIT_ACCOUNT,                 -- SWAPPED: original debit → now credit
            :V_CREDIT_ACCOUNT,                -- SWAPPED: original credit → now debit
            :V_TRANSACTION_TYPE,
            ''REVERSAL'',                     -- Sub-ID marks this as a reversal
            NULL,                             -- LOCATION_ID__C (N/A for T&Q)
            ''Reversal''
        );

        -- ----------------------------------------------------------------
        -- STEP 10B : REVERSAL GL TRANSACTIONS
        --            Swap debit/credit sides to reverse original entries.
        --            Original booking:  Debit WIP, Credit Clearing
        --            Reversal:          Debit Clearing, Credit WIP
        -- ----------------------------------------------------------------

        -- Reversal Debit entry (Clearing — was originally credited)
        INSERT INTO GL_TRANSACTIONS__C (
            COMPANYID, DIVISIONID__C, GLACCOUNT__C,
            ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
            DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
            CREATEDDATE, LASTMODIFIEDDATE,
            ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
        ) SELECT
            :V_COMPANY_ID,
            :V_DIVISION_ID,
            :V_CREDIT_ACCOUNT,                -- Original credit account now receives debit
            :P_TRANSACTION_DATE,
            :V_GL_YEAR_ID,
            :V_GL_PERIOD_ID,
            :V_DEBIT_AMOUNT,                  -- Positive debit amount
            0,
            CURRENT_TIMESTAMP(),
            CURRENT_TIMESTAMP(),
            :V_WO_ITEM_ID,
            :V_WO_PROJECT_ID,
            ''Reversal'';

        -- Reversal Credit entry (WIP — was originally debited)
        INSERT INTO GL_TRANSACTIONS__C (
            COMPANYID, DIVISIONID__C, GLACCOUNT__C,
            ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
            DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
            CREATEDDATE, LASTMODIFIEDDATE,
            ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
        ) SELECT
            :V_COMPANY_ID,
            :V_DIVISION_ID,
            :V_DEBIT_ACCOUNT,                 -- Original debit account now receives credit
            :P_TRANSACTION_DATE,
            :V_GL_YEAR_ID,
            :V_GL_PERIOD_ID,
            0,
            :V_CREDIT_AMOUNT,                 -- Positive credit amount
            CURRENT_TIMESTAMP(),
            CURRENT_TIMESTAMP(),
            :V_WO_ITEM_ID,
            :V_WO_PROJECT_ID,
            ''Reversal'';

    END IF;

    -- ----------------------------------------------------------------
    -- STEP 11 : REVERSE HOURS ON WORK ORDER OPERATION
    -- ----------------------------------------------------------------
    IF (:P_BOOKING_TYPE = ''Labor'') THEN
        UPDATE WORK_ORDER_OPERATION__C
           SET LABOR_HOURS_BOOKED__C = NVL(LABOR_HOURS_BOOKED__C, 0) - :V_HOURS,
               SETUP_HOUR__C        = CASE
                                        WHEN :P_SETUP_INDICATOR = TRUE
                                        THEN GREATEST(NVL(SETUP_HOUR__C, 0) - :V_HOURS, 0)
                                        ELSE SETUP_HOUR__C
                                      END,
               LASTMODIFIEDDATE     = CURRENT_TIMESTAMP(),
               LASTMODIFIEDBYID     = :V_MFG_USER_VALID,
               SYSTEMMODSTAMP       = CURRENT_TIMESTAMP()
         WHERE ID = :V_OP_ID;

    ELSEIF (:P_BOOKING_TYPE = ''Machine'') THEN
        UPDATE WORK_ORDER_OPERATION__C
           SET MACHINE_HOURS_BOOKED__C = NVL(MACHINE_HOURS_BOOKED__C, 0) - :V_HOURS,
               SETUP_HOUR__C          = CASE
                                          WHEN :P_SETUP_INDICATOR = TRUE
                                          THEN GREATEST(NVL(SETUP_HOUR__C, 0) - :V_HOURS, 0)
                                          ELSE SETUP_HOUR__C
                                        END,
               LASTMODIFIEDDATE       = CURRENT_TIMESTAMP(),
               LASTMODIFIEDBYID       = :V_MFG_USER_VALID,
               SYSTEMMODSTAMP         = CURRENT_TIMESTAMP()
         WHERE ID = :V_OP_ID;
    END IF;

    -- ----------------------------------------------------------------
    -- STEP 12 : REVERSE QUANTITY ON WORK ORDER OPERATION ACTUAL
    -- ----------------------------------------------------------------
    IF (:V_QUANTITY > 0 AND :V_OA_ID IS NOT NULL) THEN

        V_NEW_QTY_COMPLETED := GREATEST(:V_OA_QTY_COMPLETED - :V_QUANTITY, 0);

        UPDATE WORK_ORDER_OPERATION_ACTUAL__C
           SET QUANTITY_COMPLETED__C = :V_NEW_QTY_COMPLETED,
               LASTMODIFIEDDATE     = CURRENT_TIMESTAMP(),
               LASTMODIFIEDBYID     = :V_MFG_USER_VALID,
               SYSTEMMODSTAMP       = CURRENT_TIMESTAMP()
         WHERE ID = :V_OA_ID;

    END IF;

    -- ----------------------------------------------------------------
    -- STEP 13 : RE-EVALUATE OPERATION COMPLETION STATUS
    --           If the operation was marked inactive (completed) and
    --           the reversal drops qty below the required threshold,
    --           reactivate it so further bookings are allowed.
    -- ----------------------------------------------------------------
    IF (:V_QUANTITY > 0) THEN
        -- Recalculate completed qty after reversal
        V_NEW_QTY_COMPLETED := GREATEST(NVL(:V_OA_QTY_COMPLETED, 0) - :V_QUANTITY, 0);

        IF (:V_OP_ACTIVE = FALSE
            AND :V_NEW_QTY_COMPLETED < NVL(:V_WO_QTY_REQUIRED, 0)) THEN

            UPDATE WORK_ORDER_OPERATION__C
               SET OPERATION_ACTIVE__C  = TRUE,
                   OPERATION_STATUS__C  = ''In Progress'',
                   LASTMODIFIEDDATE     = CURRENT_TIMESTAMP(),
                   LASTMODIFIEDBYID     = :V_MFG_USER_VALID,
                   SYSTEMMODSTAMP       = CURRENT_TIMESTAMP()
             WHERE ID = :V_OP_ID;
        END IF;
    END IF;

    -- ----------------------------------------------------------------
    -- STEP 14 : UPDATE WORK ORDER SUMMARY TIMESTAMP
    -- ----------------------------------------------------------------
    UPDATE WORK_ORDER__C
       SET LASTMODIFIEDDATE = CURRENT_TIMESTAMP(),
           LASTMODIFIEDBYID = :V_MFG_USER_VALID,
           SYSTEMMODSTAMP   = CURRENT_TIMESTAMP()
     WHERE ID = :V_WO_ID;

    -- ----------------------------------------------------------------
    -- STEP 14B : REVERSE WO COST
    -- ----------------------------------------------------------------
    IF (:V_HOURS > 0) THEN
        MERGE INTO WORK_ORDER_COST__C T
        USING (SELECT :V_WO_ID AS WO_ID) S
        ON    T.WORK_ORDER_ID__C = S.WO_ID
          AND T.ISDELETED = FALSE
        WHEN MATCHED THEN UPDATE SET
            LABOR_COST__C   = CASE WHEN :P_BOOKING_TYPE = ''Labor''
                                   THEN GREATEST(NVL(T.LABOR_COST__C, 0) + :V_EXTENDED_COST, 0)
                                   ELSE T.LABOR_COST__C END,
            MACHINE_COST__C = CASE WHEN :P_BOOKING_TYPE = ''Machine''
                                   THEN GREATEST(NVL(T.MACHINE_COST__C, 0) + :V_EXTENDED_COST, 0)
                                   ELSE T.MACHINE_COST__C END,
            TOTAL_COST__C   = GREATEST(
                                NVL(T.MATERIAL_COST__C, 0)
                              + CASE WHEN :P_BOOKING_TYPE = ''Labor''
                                     THEN GREATEST(NVL(T.LABOR_COST__C, 0) + :V_EXTENDED_COST, 0)
                                     ELSE NVL(T.LABOR_COST__C, 0) END
                              + CASE WHEN :P_BOOKING_TYPE = ''Machine''
                                     THEN GREATEST(NVL(T.MACHINE_COST__C, 0) + :V_EXTENDED_COST, 0)
                                     ELSE NVL(T.MACHINE_COST__C, 0) END
                              + NVL(T.OVERHEAD_COST__C, 0), 0),
            LASTMODIFIEDDATE = CURRENT_TIMESTAMP(),
            LASTMODIFIEDBYID = :V_MFG_USER_VALID;
    END IF;

    -- ================================================================
    -- COMMIT
    -- ================================================================
    COMMIT;

    -- ================================================================
    -- SUCCESS RESPONSE
    -- ================================================================
    RETURN ''SUCCESS: Time & Quantity Booking REVERSAL completed.''
        || '' | WO: ''             || :V_WO_ID
        || '' | Operation#: ''     || :P_OPERATION_NUMBER
        || '' | Booking Type: ''   || :P_BOOKING_TYPE
        || '' | Hours Reversed: '' || :V_HOURS
        || '' | Qty Reversed: ''   || :V_QUANTITY
        || '' | Reversal Cost: ''  || NVL(:V_EXTENDED_COST, 0)
        || '' | GL Period: ''      || NVL(:V_GL_PERIOD_ID, ''N/A'')
        || '' | Reason: ''         || NVL(:P_REVERSAL_REASON, ''Not specified'');

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN ''ERROR: Unexpected failure — '' || SQLERRM;
END;
';