CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.PO_AP_MATCH("P_COMPANY_IDENTIFIER" VARCHAR, "P_DIVISION_IDENTIFIER" VARCHAR, "P_VENDOR_IDENTIFIER" VARCHAR, "P_VENDOR_INVOICE_IDENTIFIER" VARCHAR, "P_ALLOW_PRICE_VARIANCE" BOOLEAN, "P_ALLOW_QTY_VARIANCE" BOOLEAN, "P_VARIANCE_TOLERANCE" NUMBER(18,6), "P_PROJECT_IDENTIFIER" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE
    -- Identity Variables
    V_COMPANY_ID            VARCHAR;
    V_DIVISION_ID           VARCHAR;
    V_VENDOR_ID             VARCHAR;
    V_PROJECT_ID            VARCHAR;
    V_VI_ID                 VARCHAR;
    
    -- Invoice Variables
    V_INVOICE_STATUS        VARCHAR;
    V_PO_ID                 VARCHAR;
    V_PO_STATUS             VARCHAR;
    V_INVOICE_TOTAL         NUMBER(18,6);
    V_TOTAL_MATCHED         NUMBER(18,6) := 0;
    V_TOTAL_VARIANCE        NUMBER(18,6) := 0;
    V_DUP_COUNT             NUMBER;
    V_INVOICE_CURRENCY      VARCHAR;
    V_INVOICE_LINE_COUNT    NUMBER;
    V_MATCH_TOLERANCE       NUMBER(18,6) := 0.01;
    
    -- GL Variables
    V_TRANSACTION_ID        VARCHAR := ''POAP'';
    V_TRANSACTION_SUB_ID    VARCHAR;
    V_DEBIT_ACCOUNT         VARCHAR;
    V_CREDIT_ACCOUNT        VARCHAR;
    V_GL_AMOUNT             NUMBER(18,6);
    V_GL_VARIANCE_AMOUNT    NUMBER(18,6) := 0;
    V_VARIANCE_DEBIT_ACCT   VARCHAR;
    V_VARIANCE_CREDIT_ACCT  VARCHAR;
    V_ACCOUNTING_DATE       DATE;
    V_GL_YEAR_ID            VARCHAR;
    V_GL_PERIOD_ID          VARCHAR;
    
    -- Common Variables
    V_NOW                   TIMESTAMP := CURRENT_TIMESTAMP();
    V_RESPONSE_JSON         VARCHAR;
    V_STATUS                VARCHAR;
    V_PARSED_JSON           VARIANT;
    V_MESSAGE               VARCHAR;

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

    -- Division
    CALL GET_DIVISION_DETAILS(:V_COMPANY_ID, :P_DIVISION_IDENTIFIER)
    INTO :V_RESPONSE_JSON;

    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;

    IF (V_STATUS = ''SUCCESS'') THEN
        V_DIVISION_ID := V_PARSED_JSON[''data''][''division_id'']::VARCHAR;
    ELSE
        ROLLBACK;
        RETURN ''ERROR: Division id cannot be extracted'';
    END IF;

    --Project
    CALL GET_PROJECT_DETAILS(:V_DIVISION_ID, :P_PROJECT_IDENTIFIER)      INTO :V_RESPONSE_JSON;
                
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
            
    IF (V_STATUS = ''ERROR'' OR V_STATUS = ''INACTIVE'') THEN
       ROLLBACK;
       RETURN V_MESSAGE;
    ELSE
       V_PROJECT_ID := V_PARSED_JSON:"data":"project_id"::VARCHAR;
    END IF;

    --Vendor
    CALL GET_VENDOR_DETAILS(:V_COMPANY_ID, :P_VENDOR_IDENTIFIER)      INTO :V_RESPONSE_JSON;
                
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
            
    IF (V_STATUS = ''ERROR'' OR V_STATUS = ''INACTIVE'') THEN
       ROLLBACK;
       RETURN V_MESSAGE;
    ELSE
       V_VENDOR_ID := V_PARSED_JSON:"data":"vendor_id"::VARCHAR;
    END IF;

    --GET VENDOR INVOICE
    SELECT ID INTO :V_VI_ID FROM Vendor_invoice__C
    WHERE ( NAME = :P_VENDOR_INVOICE_IDENTIFIER
    OR VENDOR_INVOICE_NUMBER__C = :P_VENDOR_INVOICE_IDENTIFIER);

    IF (:V_VI_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Vendor ID cannot be resolved'';
    END IF;
    

    --Vendor Invoice validation
    SELECT COUNT(*)
    INTO :V_DUP_COUNT
    FROM Vendor_invoice__C
    WHERE ID = :V_VI_ID
      AND COMPANY__C = :V_COMPANY_ID
      AND VENDOR__C = :V_VENDOR_ID
      AND CANCEL_INDICATOR__C = FALSE;
    
    IF (V_DUP_COUNT = 0) THEN
        ROLLBACK;
        RETURN ''ERROR: Vendor Invoice not found'';
    END IF;
    

    SELECT INVOICE_STATUS__C,
           PO_NUMBER__C,
           INVOICE_TOTAL__C,
           COALESCE(VENDOR_CURRENCY__C, ''USD'')
    INTO :V_INVOICE_STATUS,
         :V_PO_ID,
         :V_INVOICE_TOTAL,
         :V_INVOICE_CURRENCY
    FROM Vendor_invoice__C
    WHERE ID = :V_VI_ID
      AND COMPANY__C = :V_COMPANY_ID
      AND VENDOR__C = :V_VENDOR_ID
      AND CANCEL_INDICATOR__C = FALSE;

    IF (V_INVOICE_STATUS = ''Matched'') THEN
        ROLLBACK;
        RETURN ''INFO: Invoice already matched - Skipped'';
    END IF;

    IF (V_INVOICE_STATUS NOT IN (''Ready for Match'',''Partially Matched'')) THEN
        ROLLBACK;
        RETURN ''ERROR: Invoice not eligible for matching'';
    END IF;

    /* ================================= */
    /* VALIDATE PO                       */
    /* ================================= */

    BEGIN
        SELECT STATUS__C
        INTO :V_PO_STATUS
        FROM Purchase_order__c
        WHERE ID = :V_PO_ID
          AND COMPANY__C = :V_COMPANY_ID
          AND PURCHASE_ORDER_CLOSED__C = FALSE;
    EXCEPTION
        WHEN STATEMENT_ERROR THEN
            ROLLBACK;
            RETURN ''ERROR: PO not found or already closed'';
    END;

    IF (V_PO_STATUS NOT IN (''Partially Received'', ''Fully Received'')) THEN
        ROLLBACK;
        RETURN ''ERROR: PO must be Partially Received or Fully Received status for AP matching'';
    END IF;

    /* ================================= */
    /* DUPLICATE INVOICE NUMBER CHECK    */
    /* ================================= */

    SELECT COUNT(*)
    INTO :V_DUP_COUNT
    FROM Vendor_invoice__C
    WHERE COMPANY__C = :V_COMPANY_ID
      AND VENDOR__C = :V_VENDOR_ID
      AND VENDOR_INVOICE_NUMBER__C = (
          SELECT VENDOR_INVOICE_NUMBER__C
          FROM Vendor_invoice__C
          WHERE ID = :V_VI_ID
      )
      AND ID <> :V_VI_ID;

    IF (V_DUP_COUNT > 0) THEN
        ROLLBACK;
        RETURN ''ERROR: Duplicate Vendor Invoice Number for this Company/Vendor'';
    END IF;

    /* ================================= */
    /* VALIDATE INVOICE LINES EXIST      */
    /* ================================= */

    SELECT COUNT(*)
    INTO :V_INVOICE_LINE_COUNT
    FROM Vendor_invoice_line__c
    WHERE SUPPLIER__C = :V_VI_ID
      AND ISDELETED = FALSE;

    IF (V_INVOICE_LINE_COUNT = 0) THEN
        ROLLBACK;
        RETURN ''ERROR: No invoice lines found for this PO'';
    END IF;

    /* ================================= */
    /* LOOP THROUGH INVOICE LINES        */
    /* ================================= */

    -- Declare loop variables
    LET LINE_ID VARCHAR;
    LET LINE_PO_LINE VARCHAR;
    LET LINE_PO_RECEIPT VARCHAR;
    LET LINE_INV_QTY NUMBER(18,6);
    LET LINE_INV_PRICE NUMBER(18,6);
    
    LET PO_ORDER_QTY NUMBER(18,6);
    LET PO_MATCHED_QTY NUMBER(18,6);
    LET PO_UNIT_PRICE NUMBER(18,6);
    LET PO_LINE_STATUS VARCHAR;
    LET TOTAL_RECEIVED_QTY NUMBER(18,6);
    LET REMAINING_TO_MATCH NUMBER(18,6);
    LET QTY_VARIANCE NUMBER(18,6);
    LET PRICE_VARIANCE NUMBER(18,6);
    LET EXT_VARIANCE NUMBER(18,6);
    LET CUMULATIVE_QTY_FOR_LINE NUMBER(18,6);
    LET INITIAL_MATCHED_QTY NUMBER(18,6);
    
    -- Receipt loop variables
    LET RECEIPT_ID VARCHAR;
    LET RECEIPT_QTY NUMBER(18,6);
    LET RECEIPT_MATCHED_QTY NUMBER(18,6);
    LET AVAILABLE_QTY NUMBER(18,6);
    LET ALLOC_QTY NUMBER(18,6);
    LET MATCH_AMOUNT NUMBER(18,6);
    LET FIRST_RECEIPT_ID VARCHAR;
    LET receipts_rs RESULTSET;
    
    -- Clean up any existing temp table from previous calls in same session
    DROP TABLE IF EXISTS TEMP_PO_LINE_CUMULATIVE;
    
    -- Create temp table to track cumulative quantities per PO line in this transaction
    CREATE TEMPORARY TABLE TEMP_PO_LINE_CUMULATIVE (
        PO_LINE_ID VARCHAR,
        INITIAL_MATCHED_QTY NUMBER(18,6) DEFAULT 0,
        CUMULATIVE_QTY NUMBER(18,6) DEFAULT 0
    );
    
    -- Initialize cumulative tracking with initial matched quantities from PO lines
    INSERT INTO TEMP_PO_LINE_CUMULATIVE (PO_LINE_ID, INITIAL_MATCHED_QTY, CUMULATIVE_QTY)
    SELECT DISTINCT 
        vil.PO_LINE__C,
        COALESCE(pol.QUANTITY_MATCHED__C, 0),
        0
    FROM Vendor_invoice_line__c vil
    INNER JOIN Purchase_Order_Line__c pol ON vil.PO_LINE__C = pol.ID
    WHERE vil.SUPPLIER__C = :V_VI_ID
      AND vil.ISDELETED = FALSE;

    -- Use RESULTSET with cursor to process invoice lines
    LET invoice_lines_rs RESULTSET := (
        SELECT ID,
               PO_LINE__C,
               PO_RECEIPT__C,
               INVOICE_QUANTITY__C,
               INVOICE_UNIT_PRICE__C
        FROM Vendor_invoice_line__c
        WHERE SUPPLIER__C = :V_VI_ID
          AND ISDELETED = FALSE
    );
    
    LET invoice_cursor CURSOR FOR invoice_lines_rs;
    
    FOR invoice_record IN invoice_cursor DO
        LINE_ID := invoice_record.ID;
        LINE_PO_LINE := invoice_record.PO_LINE__C;
        LINE_PO_RECEIPT := invoice_record.PO_RECEIPT__C;
        LINE_INV_QTY := invoice_record.INVOICE_QUANTITY__C;
        LINE_INV_PRICE := invoice_record.INVOICE_UNIT_PRICE__C;
        
        -- Reset receipt tracking for each invoice line
        FIRST_RECEIPT_ID := NULL;

        /* ===== Get PO Line Info ===== */
        SELECT ORDER_QUANTITY__C,
               COALESCE(QUANTITY_MATCHED__C, 0),
               UNIT_PRICE__C,
               STATUS__C
        INTO PO_ORDER_QTY, PO_MATCHED_QTY, PO_UNIT_PRICE, PO_LINE_STATUS
        FROM Purchase_Order_Line__c
        WHERE ID = :LINE_PO_LINE;

        /* ===== VALIDATE PO LINE STATUS ===== */
        IF (PO_LINE_STATUS NOT IN (''Lines Partially Received'', ''Lines Fully Received'')) THEN
            ROLLBACK;
            RETURN ''ERROR: PO Line must be Partially Received or Fully Received status for AP matching'';
        END IF;

        /* ===== HARD OVERMATCH PROTECTION (per PO line cumulative tracking) ===== */
        -- Get the cached initial matched qty and current cumulative for this PO line
        SELECT COALESCE(INITIAL_MATCHED_QTY, 0),
               COALESCE(CUMULATIVE_QTY, 0)
        INTO INITIAL_MATCHED_QTY, CUMULATIVE_QTY_FOR_LINE
        FROM TEMP_PO_LINE_CUMULATIVE
        WHERE PO_LINE_ID = :LINE_PO_LINE;
        
        -- Check if adding this invoice line would exceed the PO ordered quantity
        -- Use initial matched qty (before this invoice) + cumulative from this invoice + current line
        IF (INITIAL_MATCHED_QTY + CUMULATIVE_QTY_FOR_LINE + LINE_INV_QTY > PO_ORDER_QTY) THEN
            ROLLBACK;
            RETURN ''ERROR: Invoice exceeds PO ordered quantity for line '' || :LINE_PO_LINE;
        END IF;
        
        -- Update cumulative tracking for this PO line
        UPDATE TEMP_PO_LINE_CUMULATIVE
        SET CUMULATIVE_QTY = CUMULATIVE_QTY + :LINE_INV_QTY
        WHERE PO_LINE_ID = :LINE_PO_LINE;

        /* ===== QTY VARIANCE CHECK ===== */
        -- If invoice line references a specific receipt, compare against that receipt only
        -- Otherwise compare against total unmatched receipts for the PO line
        IF (LINE_PO_RECEIPT IS NOT NULL) THEN
            -- Invoice line tied to specific receipt - compare against that receipt
            SELECT RECEIPT_QUANTITY__C - COALESCE(QUANTITY_MATCHED__C, 0)
            INTO TOTAL_RECEIVED_QTY
            FROM PO_Receipt_Line__c
            WHERE ID = :LINE_PO_RECEIPT;
            
            QTY_VARIANCE := LINE_INV_QTY - TOTAL_RECEIVED_QTY;
        ELSE
            -- No specific receipt - compare against total unmatched for PO line
            SELECT COALESCE(SUM(RECEIPT_QUANTITY__C), 0) - COALESCE(SUM(QUANTITY_MATCHED__C), 0)
            INTO TOTAL_RECEIVED_QTY
            FROM PO_Receipt_Line__c
            WHERE PURCHASE_ORDER_LINE__C = :LINE_PO_LINE;
            
            QTY_VARIANCE := LINE_INV_QTY - TOTAL_RECEIVED_QTY;
        END IF;

        IF (ABS(QTY_VARIANCE) > 0 AND P_ALLOW_QTY_VARIANCE = FALSE) THEN
            ROLLBACK;
            RETURN ''ERROR: Quantity variance not allowed for line '' || :LINE_ID;
        END IF;

        /* ===== PRICE VARIANCE ===== */
        PRICE_VARIANCE := LINE_INV_PRICE - PO_UNIT_PRICE;
        EXT_VARIANCE := (LINE_INV_QTY * LINE_INV_PRICE) - (LINE_INV_QTY * PO_UNIT_PRICE);

        IF (ABS(EXT_VARIANCE) > P_VARIANCE_TOLERANCE AND P_ALLOW_PRICE_VARIANCE = FALSE) THEN
            ROLLBACK;
            RETURN ''ERROR: Price variance exceeds tolerance'';
        END IF;

        /* ===== MULTI-RECEIPT MATCH LOOP ===== */
        REMAINING_TO_MATCH := LINE_INV_QTY;

        -- If invoice line references a specific receipt, match only to that receipt
        -- Otherwise match to any available receipts in date order
        IF (LINE_PO_RECEIPT IS NOT NULL) THEN
            -- Specific receipt matching
            receipts_rs := (
                SELECT ID,
                       RECEIPT_QUANTITY__C,
                       COALESCE(QUANTITY_MATCHED__C, 0) AS MATCHED_QTY
                FROM PO_Receipt_Line__c
                WHERE ID = :LINE_PO_RECEIPT
                  AND COALESCE(QUANTITY_MATCHED__C, 0) < RECEIPT_QUANTITY__C
            );
        ELSE
            -- Flexible matching - use any available receipts for this PO line
            receipts_rs := (
                SELECT ID,
                       RECEIPT_QUANTITY__C,
                       COALESCE(QUANTITY_MATCHED__C, 0) AS MATCHED_QTY
                FROM PO_Receipt_Line__c
                WHERE PURCHASE_ORDER_LINE__C = :LINE_PO_LINE
                  AND COALESCE(QUANTITY_MATCHED__C, 0) < RECEIPT_QUANTITY__C
                ORDER BY RECEIPT_DATE__C
            );
        END IF;
        
        LET receipt_cursor CURSOR FOR receipts_rs;
        
        FOR receipt_record IN receipt_cursor DO
            RECEIPT_ID := receipt_record.ID;
            RECEIPT_QTY := receipt_record.RECEIPT_QUANTITY__C;
            RECEIPT_MATCHED_QTY := receipt_record.MATCHED_QTY;
            
            AVAILABLE_QTY := :RECEIPT_QTY - :RECEIPT_MATCHED_QTY;
            ALLOC_QTY := LEAST(REMAINING_TO_MATCH, AVAILABLE_QTY);

            IF (ALLOC_QTY > 0) THEN
                IF (FIRST_RECEIPT_ID IS NULL) THEN
                    FIRST_RECEIPT_ID := :RECEIPT_ID;
                END IF;
                -- Match amount for receipt tracking uses PO price (clearing receipt cost)
                MATCH_AMOUNT := :ALLOC_QTY * PO_UNIT_PRICE;

                UPDATE PO_Receipt_Line__c
                SET QUANTITY_MATCHED__C = :RECEIPT_MATCHED_QTY + :ALLOC_QTY,
                    MATCHED_AMOUNT__C = COALESCE(MATCHED_AMOUNT__C, 0) + :MATCH_AMOUNT,
                    MATCH_STATUS__C = CASE
                        WHEN (:RECEIPT_MATCHED_QTY + :ALLOC_QTY) = :RECEIPT_QTY
                        THEN ''Fully Matched''
                        ELSE ''Partially Matched''
                    END,
                    LASTMODIFIEDDATE = :V_NOW
                WHERE ID = :RECEIPT_ID;

                REMAINING_TO_MATCH := REMAINING_TO_MATCH - :ALLOC_QTY;
                V_TOTAL_MATCHED := V_TOTAL_MATCHED + :MATCH_AMOUNT;

                IF (REMAINING_TO_MATCH = 0) THEN
                    BREAK;
                END IF;
            END IF;

        END FOR;

        /* ===== PHANTOM MATCH DETECTION ===== */
        IF (REMAINING_TO_MATCH > 0) THEN
            ROLLBACK;
            RETURN ''ERROR: Cannot fully match invoice line - insufficient unmatched receipts'';
        END IF;

        /* Update PO Line - matched amount at PO price (clears receipt cost) */
        UPDATE Purchase_Order_Line__c
        SET QUANTITY_MATCHED__C = COALESCE(QUANTITY_MATCHED__C, 0) + :LINE_INV_QTY,
            AMOUNT_MATCHED__C = COALESCE(AMOUNT_MATCHED__C, 0) + (:LINE_INV_QTY * :PO_UNIT_PRICE)
        WHERE ID = :LINE_PO_LINE;

        /* Update Invoice Line */
        UPDATE Vendor_invoice_line__c
        SET MATCHED_QUANTITY__C = :LINE_INV_QTY,
            VARIANCE_QUANTITY__C = :QTY_VARIANCE,
            VARIANCE_AMOUNT__C = :EXT_VARIANCE,
            PO_RECEIPT__C = COALESCE(:FIRST_RECEIPT_ID, PO_RECEIPT__C),
            LASTMODIFIEDDATE = :V_NOW
        WHERE ID = :LINE_ID;

        V_TOTAL_VARIANCE := V_TOTAL_VARIANCE + EXT_VARIANCE;

    END FOR;

    /* ===== Final Invoice Update (with tolerance for float comparison) ===== */
    UPDATE Vendor_invoice__C
    SET MATCHED_AMOUNT__C = :V_TOTAL_MATCHED + :V_TOTAL_VARIANCE,
        VARIANCE_AMOUNT__C = :V_TOTAL_VARIANCE,
        INVOICE_STATUS__C = CASE
            WHEN ABS((:V_TOTAL_MATCHED + :V_TOTAL_VARIANCE) - :V_INVOICE_TOTAL) <= :V_MATCH_TOLERANCE THEN ''Matched''
            ELSE ''Partially Matched''
        END,
        MATCH_DATE__C = CURRENT_DATE(),
        LASTMODIFIEDDATE = :V_NOW
    WHERE ID = :V_VI_ID;

    /* ================================= */
    /* CREATE GL TRANSACTIONS            */
    /* ================================= */
    
    -- Get GL account mapping for main clearing entry (GRN/Clearing → AP)
    SELECT DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C
    INTO :V_DEBIT_ACCOUNT, :V_CREDIT_ACCOUNT
    FROM Ledger_Mapping__c
    WHERE TRANSACTION_ID__C = :V_TRANSACTION_ID
    AND (TRANSACTION_SUB_ID__C IS NULL OR TRANSACTION_SUB_ID__C = '''')
    LIMIT 1;

    IF (V_DEBIT_ACCOUNT IS NULL OR V_CREDIT_ACCOUNT IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Ledger Mapping Not Found'';
    END IF;
    
    -- Main GL amount clears receipt at PO price
    V_GL_AMOUNT := ABS(V_TOTAL_MATCHED);
    
    -- Variance amount (invoice price - PO price difference)
    V_GL_VARIANCE_AMOUNT := ABS(V_TOTAL_VARIANCE);
    
    -- Get variance account mapping if variance exists and is allowed
    IF (V_GL_VARIANCE_AMOUNT > 0.01 AND P_ALLOW_PRICE_VARIANCE = TRUE) THEN
        BEGIN
            SELECT DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C
            INTO :V_VARIANCE_DEBIT_ACCT, :V_VARIANCE_CREDIT_ACCT
            FROM Ledger_Mapping__c
            WHERE TRANSACTION_ID__C = ''POAP_VARIANCE''
            AND (TRANSACTION_SUB_ID__C IS NULL OR TRANSACTION_SUB_ID__C = '''')
            LIMIT 1;
        EXCEPTION
            WHEN STATEMENT_ERROR THEN
                -- If no variance mapping exists, log warning but continue
                -- Variance will be tracked in tables but not posted to GL
                V_VARIANCE_DEBIT_ACCT := NULL;
                V_VARIANCE_CREDIT_ACCT := NULL;
        END;
    END IF;

     
    -- Set accounting date
    V_ACCOUNTING_DATE := CURRENT_DATE();
    
    -- Get GL period and year from period details
    CALL GET_PERIOD_DETAILS(:V_COMPANY_ID, :V_ACCOUNTING_DATE) INTO :V_RESPONSE_JSON;
    
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
    
    IF (V_STATUS = ''ERROR'' OR V_STATUS = ''INACTIVE'') THEN
        ROLLBACK;
        RETURN V_MESSAGE;
    ELSE
        V_GL_PERIOD_ID := V_PARSED_JSON:"data":"period_id"::VARCHAR;
        V_GL_YEAR_ID := V_PARSED_JSON:"data":"gl_year"::VARCHAR;
    END IF;
    
    IF (V_GL_AMOUNT > 0) THEN
        
        -- Insert Transaction (Clear GRN/Clearing to AP Liability at PO price)
        INSERT INTO PAYABLE_TRANSACTION__C (
            NAME,
            TRANSACTION_TYPE__C,
            TRANSACTION_DATE__C,
            TRANSACTION_AMOUNT__C,
            DEBIT_GL_ACCOUNT__C,
            CREDIT_GL_ACCOUNT__C,
            COMPANY_NUMBER__C,
            SUPPLIER__C,
            SUPPLIER_INVOICE__C,
            CURRENCY__C,
            TRANSACTION_CURRENCY__C,
            VOID__C,
            CREATEDDATE,
            LASTMODIFIEDDATE
        ) SELECT
            ''POAP-'' || :V_VI_ID,
            :V_TRANSACTION_ID,
            CURRENT_TIMESTAMP(),
            :V_GL_AMOUNT,
            :V_DEBIT_ACCOUNT,
            :V_CREDIT_ACCOUNT,
            :V_COMPANY_ID,
            :V_VENDOR_ID,
            :V_VI_ID,
            :V_INVOICE_CURRENCY,
            :V_INVOICE_CURRENCY,
            FALSE,
            :V_NOW,
            :V_NOW;
        

        -- Post Price Variance if exists and is approved
        IF (V_GL_VARIANCE_AMOUNT > 0.01 AND V_VARIANCE_DEBIT_ACCT IS NOT NULL) THEN
            -- Determine if variance is favorable (discount) or unfavorable (additional charge)
            IF (V_TOTAL_VARIANCE > 0) THEN
                -- Unfavorable: Invoice > PO (freight, surcharge, etc.)
                INSERT INTO PAYABLE_TRANSACTION__C (
                    NAME, TRANSACTION_TYPE__C, TRANSACTION_DATE__C, TRANSACTION_AMOUNT__C,
                    DEBIT_GL_ACCOUNT__C, CREDIT_GL_ACCOUNT__C, COMPANY_NUMBER__C, SUPPLIER__C,
                    SUPPLIER_INVOICE__C, CURRENCY__C, TRANSACTION_CURRENCY__C, VOID__C,
                    CREATEDDATE, LASTMODIFIEDDATE
                ) SELECT
                    ''POAP-VARIANCE'' || :V_VI_ID,
                    ''POAP_VARIANCE'', CURRENT_TIMESTAMP(), :V_GL_VARIANCE_AMOUNT,
                    :V_VARIANCE_DEBIT_ACCT, :V_VARIANCE_CREDIT_ACCT, :V_COMPANY_ID, :V_VENDOR_ID,
                    :V_VI_ID, :V_INVOICE_CURRENCY, :V_INVOICE_CURRENCY,
                    FALSE, :V_NOW, :V_NOW;
                
            ELSE
                -- Favorable: Invoice < PO (discount, rebate)
                INSERT INTO PAYABLE_TRANSACTION__C (
                    NAME, TRANSACTION_TYPE__C, TRANSACTION_DATE__C, TRANSACTION_AMOUNT__C,
                    DEBIT_GL_ACCOUNT__C, CREDIT_GL_ACCOUNT__C, COMPANY_NUMBER__C, SUPPLIER__C,
                    SUPPLIER_INVOICE__C, CURRENCY__C, TRANSACTION_CURRENCY__C, VOID__C,
                    CREATEDDATE, LASTMODIFIEDDATE
                ) SELECT
                    ''POAP-VARIANCE-FAV-DEBIT-'' || :V_VI_ID,
                    ''POAP_VARIANCE'', CURRENT_TIMESTAMP(), :V_GL_VARIANCE_AMOUNT,
                    :V_VARIANCE_CREDIT_ACCT, :V_VARIANCE_DEBIT_ACCT, :V_COMPANY_ID, :V_VENDOR_ID,
                    :V_VI_ID, :V_INVOICE_CURRENCY, :V_INVOICE_CURRENCY,
                    FALSE, :V_NOW, :V_NOW;
                
            END IF;
        END IF;

        -- Insert GL Debit Transaction (Clear GRN/Clearing at PO price)
        INSERT INTO GL_TRANSACTIONS__C (
            COMPANYID,
            DIVISIONID__C,
            GLACCOUNT__C,
            ACCOUNTING_DATE__C,
            GLYEAR__C,
            GLPERIOD__C,
            DEBIT_AMOUNT__C,
            CREDIT_AMOUNT__C,
            CREATEDDATE,
            LASTMODIFIEDDATE,
            ITEMID__C,
            PROJECT_ID__C
        ) SELECT
            :V_COMPANY_ID,
            :V_DIVISION_ID,
            :V_DEBIT_ACCOUNT,
            :V_ACCOUNTING_DATE,
            :V_GL_YEAR_ID,
            :V_GL_PERIOD_ID,
            :V_GL_AMOUNT,
            0,
            :V_NOW,
            :V_NOW,
            :V_VI_ID,
            :V_PROJECT_ID;
        
        -- Insert GL Credit Transaction (AP Liability at PO price)
        INSERT INTO GL_TRANSACTIONS__C (
            COMPANYID,
            DIVISIONID__C,
            GLACCOUNT__C,
            ACCOUNTING_DATE__C,
            GLYEAR__C,
            GLPERIOD__C,
            DEBIT_AMOUNT__C,
            CREDIT_AMOUNT__C,
            CREATEDDATE,
            LASTMODIFIEDDATE,
            ITEMID__C,
            PROJECT_ID__C
        ) SELECT
            :V_COMPANY_ID,
            :V_DIVISION_ID,
            :V_CREDIT_ACCOUNT,
            :V_ACCOUNTING_DATE,
            :V_GL_YEAR_ID,
            :V_GL_PERIOD_ID,
            0,
            :V_GL_AMOUNT,
            :V_NOW,
            :V_NOW,
            :V_VI_ID,
            :V_PROJECT_ID;
        
        -- Post GL Variance entries if variance exists
        IF (V_GL_VARIANCE_AMOUNT > 0.01 AND V_VARIANCE_DEBIT_ACCT IS NOT NULL) THEN
            IF (V_TOTAL_VARIANCE > 0) THEN
                -- Unfavorable variance: Dr. Freight/Variance Expense
                INSERT INTO GL_TRANSACTIONS__C (
                    COMPANYID, DIVISIONID__C, GLACCOUNT__C, ACCOUNTING_DATE__C,
                    GLYEAR__C, GLPERIOD__C, DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
                    CREATEDDATE, LASTMODIFIEDDATE, ITEMID__C, PROJECT_ID__C
                ) SELECT
                    :V_COMPANY_ID, :V_DIVISION_ID, :V_VARIANCE_DEBIT_ACCT,
                    :V_ACCOUNTING_DATE, :V_GL_YEAR_ID, :V_GL_PERIOD_ID,
                    :V_GL_VARIANCE_AMOUNT, 0, :V_NOW, :V_NOW,
                    :V_VI_ID, :V_PROJECT_ID;
                
                -- Unfavorable variance: Cr. Additional AP Liability
                INSERT INTO GL_TRANSACTIONS__C (
                    COMPANYID, DIVISIONID__C, GLACCOUNT__C, ACCOUNTING_DATE__C,
                    GLYEAR__C, GLPERIOD__C, DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
                    CREATEDDATE, LASTMODIFIEDDATE, ITEMID__C, PROJECT_ID__C
                ) SELECT
                    :V_COMPANY_ID, :V_DIVISION_ID, :V_VARIANCE_CREDIT_ACCT,
                    :V_ACCOUNTING_DATE, :V_GL_YEAR_ID, :V_GL_PERIOD_ID,
                    0, :V_GL_VARIANCE_AMOUNT, :V_NOW, :V_NOW,
                    :V_VI_ID, :V_PROJECT_ID;
            ELSE
                -- Favorable variance: Dr. Reduced AP (from clearing account side)
                INSERT INTO GL_TRANSACTIONS__C (
                    COMPANYID, DIVISIONID__C, GLACCOUNT__C, ACCOUNTING_DATE__C,
                    GLYEAR__C, GLPERIOD__C, DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
                    CREATEDDATE, LASTMODIFIEDDATE, ITEMID__C, PROJECT_ID__C
                ) SELECT
                    :V_COMPANY_ID, :V_DIVISION_ID, :V_VARIANCE_CREDIT_ACCT,
                    :V_ACCOUNTING_DATE, :V_GL_YEAR_ID, :V_GL_PERIOD_ID,
                    :V_GL_VARIANCE_AMOUNT, 0, :V_NOW, :V_NOW,
                    :V_VI_ID, :V_PROJECT_ID;
                
                -- Favorable variance: Cr. Discount/Rebate Income
                INSERT INTO GL_TRANSACTIONS__C (
                    COMPANYID, DIVISIONID__C, GLACCOUNT__C, ACCOUNTING_DATE__C,
                    GLYEAR__C, GLPERIOD__C, DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
                    CREATEDDATE, LASTMODIFIEDDATE, ITEMID__C, PROJECT_ID__C
                ) SELECT
                    :V_COMPANY_ID, :V_DIVISION_ID, :V_VARIANCE_DEBIT_ACCT,
                    :V_ACCOUNTING_DATE, :V_GL_YEAR_ID, :V_GL_PERIOD_ID,
                    0, :V_GL_VARIANCE_AMOUNT, :V_NOW, :V_NOW,
                    :V_VI_ID, :V_PROJECT_ID;
            END IF;
        END IF;
        
    END IF;

    -- Clean up temp table
    DROP TABLE IF EXISTS TEMP_PO_LINE_CUMULATIVE;

    COMMIT;

    RETURN ''SUCCESS: AP Matching Completed'';

EXCEPTION
    WHEN OTHER THEN
        DROP TABLE IF EXISTS TEMP_PO_LINE_CUMULATIVE;
        ROLLBACK;
        RETURN ''ERROR: AP Match Failed - '' || SQLERRM;

END;
';