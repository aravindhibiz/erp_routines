CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.CREATE_PO_RECEIPT("P_COMPANY_IDENTIFIER" VARCHAR, "P_PURCHASE_ORDER_IDENTIFIER" VARCHAR, "P_RECEIPT_DATE" DATE, "P_COST_PERIOD_DATE" DATE, "P_LINES_JSON" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE
    -- Core Variables
    V_COMPANY_ID            VARCHAR;
    V_DIVISION_ID           VARCHAR;
    V_VENDOR_ID             VARCHAR;
    V_PO_ID                 VARCHAR;
    V_NOW                   TIMESTAMP := CURRENT_TIMESTAMP();
    V_RECEIPT_DATE          DATE;
    V_RECEIPT_DATE_NUM      NUMBER;
    V_LINE_COUNT            NUMBER;
    V_RECEIPT_NUMBER        NUMBER;
    V_ERROR_LIST            VARCHAR := '''';
    
    -- Ledger Accounts
    V_INV_DEBIT_ACCT        VARCHAR;
    V_INV_CREDIT_ACCT       VARCHAR;
    V_PPV_DEBIT_ACCT        VARCHAR;
    V_PPV_CREDIT_ACCT       VARCHAR;
    V_PPV_MAPPING_EXISTS    NUMBER;
    V_TRANSACTION_ID        VARCHAR := ''PORCPT TO INV'';
    V_TRANSACTION_SUB_ID    VARCHAR;
    
    -- GL Period
    V_GL_PERIOD_ID          VARCHAR;
    V_GL_YEAR_ID            VARCHAR;
    
    -- Utility
    V_RESPONSE_JSON         VARCHAR;
    V_PARSED_JSON           VARIANT;
    V_STATUS                VARCHAR;

BEGIN

    /* ════════════════════════════════════════════════════════════
       STEP 1: RESOLVE COMPANY & SET DEFAULTS
    ════════════════════════════════════════════════════════════ */

    CALL GET_COMPANY_DETAILS(:P_COMPANY_IDENTIFIER) INTO :V_RESPONSE_JSON;
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;

    IF (V_STATUS <> ''SUCCESS'') THEN
        RETURN ''ERROR: Company could not be resolved - '' || V_PARSED_JSON:"message"::VARCHAR;
    END IF;

    V_COMPANY_ID := V_PARSED_JSON[''data''][''company_id'']::VARCHAR;
    V_RECEIPT_DATE := COALESCE(:P_RECEIPT_DATE, CURRENT_DATE());
    V_RECEIPT_DATE_NUM := TO_NUMBER(TO_CHAR(:V_RECEIPT_DATE, ''YYYYMMDD''));

    /* Validate receipt date */
    IF (:V_RECEIPT_DATE > CURRENT_DATE()) THEN
        RETURN ''ERROR: Receipt date cannot be in the future'';
    END IF;

    IF (:V_RECEIPT_DATE < DATEADD(day, -90, CURRENT_DATE())) THEN
        RETURN ''ERROR: Receipt date cannot be more than 90 days in the past'';
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 2: VALIDATE INPUT JSON
    ════════════════════════════════════════════════════════════ */

    IF (:P_LINES_JSON IS NULL OR TRIM(:P_LINES_JSON) = '''') THEN
        RETURN ''ERROR: P_LINES_JSON is required'';
    END IF;

    SELECT COUNT(*) INTO :V_LINE_COUNT
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON)));

    IF (:V_LINE_COUNT IS NULL OR :V_LINE_COUNT = 0) THEN
        RETURN ''ERROR: Invalid JSON or no receipt lines provided'';
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 3: VALIDATE PURCHASE ORDER
    ════════════════════════════════════════════════════════════ */

    SELECT ID INTO :V_PO_ID FROM Purchase_Order__c WHERE (
         NAME = :P_PURCHASE_ORDER_IDENTIFIER
         OR
         PURCHASE_ORDER_NUMBER__C = :P_PURCHASE_ORDER_IDENTIFIER
    );

    IF (:V_PO_ID IS NULL) THEN
        RETURN ''Purchase order is not resolved'';
    END IF;

    SELECT SUPPLIER__C, DIVISION__C, PURCHASE_ORDER_CLOSED__C
    INTO :V_VENDOR_ID, :V_DIVISION_ID, :V_RESPONSE_JSON
    FROM Purchase_Order__c
    WHERE ID = :V_PO_ID
      AND COMPANY__C = :V_COMPANY_ID
      AND ISDELETED = FALSE
      AND STATUS__C IN (''Vendor Notified'', ''Partially Received'');

    IF (:V_VENDOR_ID IS NULL) THEN
        RETURN ''ERROR: PO not found or not eligible for receipt'';
    END IF;

    IF (:V_RESPONSE_JSON::BOOLEAN = TRUE) THEN
        RETURN ''ERROR: PO is closed and cannot receive items'';
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 4: VALIDATE LEDGER MAPPINGS
    ════════════════════════════════════════════════════════════ */

    SELECT DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C
    INTO :V_INV_DEBIT_ACCT, :V_INV_CREDIT_ACCT
    FROM Ledger_Mapping__c
    WHERE TRANSACTION_ID__C = :V_TRANSACTION_ID
      AND TRANSACTION_SUB_ID__C IS NOT DISTINCT FROM :V_TRANSACTION_SUB_ID;

    IF (:V_INV_DEBIT_ACCT IS NULL) THEN
        RETURN ''ERROR: Ledger mapping not found for '' || :V_TRANSACTION_ID;
    END IF;

    SELECT COUNT(*) INTO :V_PPV_MAPPING_EXISTS
    FROM Ledger_Mapping__c
    WHERE TRANSACTION_ID__C = ''PPV''
      AND TRANSACTION_SUB_ID__C IS NOT DISTINCT FROM :V_TRANSACTION_SUB_ID;

    IF (:V_PPV_MAPPING_EXISTS = 1) THEN
        SELECT DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C
        INTO :V_PPV_DEBIT_ACCT, :V_PPV_CREDIT_ACCT
        FROM Ledger_Mapping__c
        WHERE TRANSACTION_ID__C = ''PPV''
          AND TRANSACTION_SUB_ID__C IS NOT DISTINCT FROM :V_TRANSACTION_SUB_ID;
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 5: VALIDATE GL PERIOD
    ════════════════════════════════════════════════════════════ */

    SELECT p.ID, p.FISCAL_YEAR__C
    INTO :V_GL_PERIOD_ID, :V_GL_YEAR_ID
    FROM GL_Period__c p, GL_YEAR__C g
    WHERE g.ID = p.FISCAL_YEAR__C
      AND UPPER(g.COMPANY__C) = :V_COMPANY_ID
      AND :V_RECEIPT_DATE BETWEEN PERIOD_START_DATE__C AND PERIOD_END_DATE__C
    ;

    IF (:V_GL_PERIOD_ID IS NULL) THEN
        RETURN ''ERROR: GL Period not found for receipt date '' || :V_RECEIPT_DATE::VARCHAR;
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 6: VALIDATE RECEIPT LINES
    ════════════════════════════════════════════════════════════ */

    SELECT LISTAGG(ERR, '' | '') WITHIN GROUP (ORDER BY ERR) INTO :V_ERROR_LIST
    FROM (
        -- PO Line not found
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] PO Line not found'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        WHERE NOT EXISTS (
            SELECT 1 FROM Purchase_Order_Line__c
            WHERE NAME = f.value:po_line_number::VARCHAR
              AND PURCHASE_ORDER__C = :V_PO_ID
              AND ISDELETED = FALSE
        )

        UNION ALL

        -- Duplicate lines
        SELECT ''[Line '' || po_line_number || ''] appears '' || cnt || '' times'' AS ERR
        FROM (
            SELECT f.value:po_line_number::VARCHAR AS po_line_number, COUNT(*) AS cnt
            FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
            GROUP BY 1 HAVING COUNT(*) > 1
        )

        UNION ALL

        -- Packing slip required
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] packing_slip required'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        WHERE NULLIF(TRIM(f.value:packing_slip::VARCHAR), '''') IS NULL

        UNION ALL

        -- Receipt quantity validation
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] receipt_qty must be > 0'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        WHERE COALESCE(f.value:receipt_qty::NUMBER, 0) <= 0

        UNION ALL

        -- Exceeds remaining quantity
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] receipt_qty exceeds remaining'' AS ERR
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON pol.NAME = f.value:po_line_number::VARCHAR
         AND pol.PURCHASE_ORDER__C = :V_PO_ID
        WHERE f.value:receipt_qty::NUMBER(18,6) > pol.REMAINING_QUANTITY__C
    );

    IF (:V_ERROR_LIST <> '''') THEN
        RETURN ''ERROR: '' || :V_ERROR_LIST;
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 7: VALIDATE ITEMS & REQUIREMENTS
    ════════════════════════════════════════════════════════════ */

    SELECT LISTAGG(ERR, '' | '') WITHIN GROUP (ORDER BY ERR) INTO :V_ERROR_LIST
    FROM (
        -- Item not found or inactive
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] Item not found or inactive'' AS ERR
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON pol.NAME = f.value:po_line_number::VARCHAR
         AND pol.PURCHASE_ORDER__C = :V_PO_ID
        WHERE NOT EXISTS (
            SELECT 1 FROM Item__c
            WHERE ID = pol.ITEM__C AND ISDELETED = FALSE AND IS_ACTIVE__C = TRUE
        )

        UNION ALL

        -- No standard cost
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] No standard cost found'' AS ERR
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON pol.NAME = f.value:po_line_number::VARCHAR
         AND pol.PURCHASE_ORDER__C = :V_PO_ID
        WHERE NOT EXISTS (
            SELECT 1 FROM Item_Std__c WHERE ITEM_ID__C = pol.ITEM__C
        )

        UNION ALL

        -- Location required for Direct items
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] location_name required'' AS ERR
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        WHERE itm.ITEM_TYPE__C = ''Direct'' AND NULLIF(TRIM(f.value:location_name::VARCHAR), '''') IS NULL

        UNION ALL

        -- Location not found
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] location_name not found'' AS ERR
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        WHERE itm.ITEM_TYPE__C = ''Direct'' AND NULLIF(TRIM(f.value:location_name::VARCHAR), '''') IS NOT NULL
          AND NOT EXISTS (
              SELECT 1 FROM Location_Id__c WHERE NAME = f.value:location_name::VARCHAR AND DIVISION__C = :V_DIVISION_ID AND ISDELETED = FALSE
          )

        UNION ALL

        -- Project not found
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] project_name not found'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        WHERE NULLIF(TRIM(f.value:project_name::VARCHAR), '''') IS NOT NULL
          AND NOT EXISTS (
              SELECT 1 FROM Project__c WHERE NAME = f.value:project_name::VARCHAR AND DIVISION__C = :V_DIVISION_ID AND ISDELETED = FALSE
          )

        UNION ALL

        -- Lot required for lot-controlled items
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] lot_no and lot_exp_date required'' AS ERR
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        WHERE itm.LOT_CONTROLLED__C = TRUE
          AND (NULLIF(TRIM(f.value:lot_no::VARCHAR), '''') IS NULL OR TRY_TO_DATE(f.value:lot_exp_date::VARCHAR, ''YYYY-MM-DD'') IS NULL)

        UNION ALL

        -- Lot expired
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] Lot expired'' AS ERR
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        WHERE itm.LOT_CONTROLLED__C = TRUE AND TRY_TO_DATE(f.value:lot_exp_date::VARCHAR, ''YYYY-MM-DD'') < :V_RECEIPT_DATE

        UNION ALL

        -- Serial required
        SELECT ''[Line '' || f.value:po_line_number::VARCHAR || ''] serial_list required'' AS ERR
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        WHERE itm.SERIAL_CONTROLLED__C = TRUE AND NULLIF(TRIM(f.value:serial_list::VARCHAR), '''') IS NULL

        UNION ALL

        -- Serial count mismatch
        SELECT ''[Line '' || src.po_line_number || ''] Serial count mismatch'' AS ERR
        FROM (
            SELECT f.value:po_line_number::VARCHAR AS po_line_number,
                   f.value:serial_list::VARCHAR AS serial_list,
                   f.value:receipt_qty::NUMBER AS receipt_qty,
                   COUNT(DISTINCT TRIM(s.VALUE)) AS distinct_serial_count
            FROM Purchase_Order_Line__c pol
            JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
            JOIN Item__c itm ON itm.ID = pol.ITEM__C,
            TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
            WHERE itm.SERIAL_CONTROLLED__C = TRUE AND NULLIF(TRIM(f.value:serial_list::VARCHAR), '''') IS NOT NULL
            GROUP BY 1, 2, 3
        ) src
        WHERE src.distinct_serial_count <> src.receipt_qty

        UNION ALL

        -- Duplicate serials
        SELECT ''[Line '' || src.po_line_number || ''] Duplicate serials'' AS ERR
        FROM (
            SELECT f.value:po_line_number::VARCHAR AS po_line_number,
                   COUNT(*) AS total_count,
                   COUNT(DISTINCT TRIM(s.VALUE)) AS distinct_count
            FROM Purchase_Order_Line__c pol
            JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
            JOIN Item__c itm ON itm.ID = pol.ITEM__C,
            TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
            WHERE itm.SERIAL_CONTROLLED__C = TRUE AND NULLIF(TRIM(f.value:serial_list::VARCHAR), '''') IS NOT NULL
            GROUP BY 1
        ) src
        WHERE src.total_count <> src.distinct_count

        UNION ALL

        -- Serial already exists
        SELECT ''[Serial '' || TRIM(s.VALUE) || ''] already exists'' AS ERR
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C,
        TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
        WHERE itm.SERIAL_CONTROLLED__C = TRUE
          AND EXISTS (SELECT 1 FROM Inventory_Item_by_Location__c WHERE SERIAL_NO__C = TRIM(s.VALUE))
    );

    IF (:V_ERROR_LIST <> '''') THEN
        RETURN ''ERROR: '' || :V_ERROR_LIST;
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 8: EXECUTE TRANSACTION
    ════════════════════════════════════════════════════════════ */

    BEGIN TRANSACTION;

    SELECT COALESCE(MAX(RECEIPT_NUMBER__C), 0) + 1 INTO :V_RECEIPT_NUMBER
    FROM PO_Receipt_Line__c WHERE PURCHASE_ORDER__C = :V_PO_ID;

    /* MERGE Receipt Headers (Prevent Duplicate Headers for Same PO Line) */
    MERGE INTO Purchase_receipt__c T
    USING (
        SELECT
            :V_COMPANY_ID AS COMPANY_NUMBER__C, 
            :V_VENDOR_ID AS VENDOR__C, 
            :V_PO_ID AS PURCHASE_ORDER__C, 
            pol.ID AS PURCHASE_ORDER_LINE__C, 
            pol.ITEM__C AS PURCHASE_ITEM_MASTER_ID__C,
            f.value:receipt_qty::NUMBER(18,6) AS QUANTITY_RECEIVED__C, 
            pol.UNIT_PRICE__C AS RECEIPT_UNIT_PRICE__C, 
            pol.UNIT_PRICE__C * f.value:receipt_qty::NUMBER(18,6) AS TOTAL_COST__C
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f 
          ON pol.NAME = f.value:po_line_number::VARCHAR 
         AND pol.PURCHASE_ORDER__C = :V_PO_ID
    ) S
    ON T.PURCHASE_ORDER_LINE__C = S.PURCHASE_ORDER_LINE__C AND T.STATUS = ''Open''
    WHEN MATCHED THEN
        UPDATE SET
            QUANTITY_RECEIVED__C = T.QUANTITY_RECEIVED__C + S.QUANTITY_RECEIVED__C,
            TOTAL_COST__C = T.TOTAL_COST__C + S.TOTAL_COST__C,
            DATE_RECEIVED = :V_RECEIPT_DATE,
            LASTMODIFIEDDATE = :V_NOW
    WHEN NOT MATCHED THEN
        INSERT (
            NAME, COMPANY_NUMBER__C, VENDOR__C, PURCHASE_ORDER__C, PURCHASE_ORDER_LINE__C, PURCHASE_ITEM_MASTER_ID__C,
            STATUS, DATE_RECEIVED, FACILITY__C, QUANTITY_RECEIVED__C, RECEIPT_UNIT_PRICE__C, TOTAL_COST__C,
            PAYMENT_MADE__C, QUANTITY_RTV__C, CREATEDDATE, LASTMODIFIEDDATE
        )
        VALUES (
            ''RCPT-''|| S.PURCHASE_ORDER_LINE__C || ''-'' || :V_RECEIPT_DATE ,S.COMPANY_NUMBER__C, S.VENDOR__C, S.PURCHASE_ORDER__C, S.PURCHASE_ORDER_LINE__C, S.PURCHASE_ITEM_MASTER_ID__C,
            ''Open'', :V_RECEIPT_DATE, :V_DIVISION_ID, S.QUANTITY_RECEIVED__C, S.RECEIPT_UNIT_PRICE__C, S.TOTAL_COST__C,
            FALSE, 0, :V_NOW, :V_NOW
        );

    /* INSERT PO Receipt Lines */
    INSERT INTO PO_Receipt_Line__c (
        NAME, PO_RECEIPT__C, PURCHASE_ORDER__C, PURCHASE_ORDER_LINE__C, PURCHASE_ITEM__C, PACKING_SLIP_NO__C,
        RECEIPT_QUANTITY__C, QUANTITY_ACCEPTED__C, UNIT_PRICE__C, RECEIPT_DATE__C, RECEIPT_DATE_NUM__C, 
        RECEIPT_NUMBER__C, LOCATION_ID__C, VENDOR__C, AMOUNT_PAID__C, QUANTITY_RTV__C, CREATEDDATE
    )
    SELECT
        ''RCPTL-''|| pol.ID || ''-'' || :V_RECEIPT_DATE ,pr.ID, :V_PO_ID, pol.ID, pol.ITEM__C, f.value:packing_slip::VARCHAR,
        f.value:receipt_qty::NUMBER(18,6), f.value:receipt_qty::NUMBER(18,6), pol.UNIT_PRICE__C, :V_RECEIPT_DATE, :V_RECEIPT_DATE_NUM,
        :V_RECEIPT_NUMBER, loc.ID, :V_VENDOR_ID, FALSE, 0, :V_NOW
    FROM Purchase_Order_Line__c pol
    JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
    JOIN Purchase_receipt__c pr ON pr.PURCHASE_ORDER_LINE__C = pol.ID AND pr.STATUS = ''Open''
    JOIN Item__c itm ON itm.ID = pol.ITEM__C
    LEFT JOIN Location_Id__c loc ON loc.NAME = f.value:location_name::VARCHAR AND loc.DIVISION_ID__C = :V_DIVISION_ID AND loc.ISDELETED = FALSE AND itm.ITEM_TYPE__C = ''Direct'';

    /* MERGE Inventory by Location (Non-Serial Direct) */
    MERGE INTO Inventory_Item_by_Location__c T
    USING (
        SELECT :V_DIVISION_ID AS DIVISION__C, pol.ITEM__C AS ITEM_NO__C, loc.ID AS LOCATION__C,
               f.value:lot_no::VARCHAR AS LOT_NO__C, TRY_TO_DATE(f.value:lot_exp_date::VARCHAR, ''YYYY-MM-DD'') AS LOT_EXPIRATION_DATE__C, 
               proj.ID AS PROJECT__C, f.value:receipt_qty::NUMBER(18,6) AS QTY
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        JOIN Location_Id__c loc ON loc.NAME = f.value:location_name::VARCHAR AND loc.DIVISION_ID__C = :V_DIVISION_ID AND loc.ISDELETED = FALSE
        LEFT JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE
        WHERE itm.ITEM_TYPE__C = ''Direct'' AND itm.SERIAL_CONTROLLED__C = FALSE
    ) S
    ON T.DIVISION__C = S.DIVISION__C AND T.ITEM_NO__C = S.ITEM_NO__C AND T.LOCATION__C = S.LOCATION__C
       AND COALESCE(T.PROJECT__C,'''') = COALESCE(S.PROJECT__C,'''') AND COALESCE(T.LOT_NO__C,'''') = COALESCE(S.LOT_NO__C,'''')
    WHEN MATCHED THEN
        UPDATE SET QUANTITY__C = T.QUANTITY__C + S.QTY, LASTMODIFIEDDATE = :V_NOW
    WHEN NOT MATCHED THEN
        INSERT (DIVISION__C, ITEM_NO__C, LOCATION__C, LOT_NO__C, LOT_EXPIRATION_DATE__C, PROJECT__C, QUANTITY__C, CREATEDDATE, LASTMODIFIEDDATE)
        VALUES (S.DIVISION__C, S.ITEM_NO__C, S.LOCATION__C, S.LOT_NO__C, S.LOT_EXPIRATION_DATE__C, S.PROJECT__C, S.QTY, :V_NOW, :V_NOW);

    /* INSERT Inventory by Location (Serial Direct) */
    INSERT INTO Inventory_Item_by_Location__c (
        DIVISION__C, ITEM_NO__C, LOCATION__C, SERIAL_NO__C, SERIAL_STATUS__C, LOT_NO__C, LOT_EXPIRATION_DATE__C, 
        PROJECT__C, QUANTITY__C, CREATEDDATE, LASTMODIFIEDDATE
    )
    SELECT :V_DIVISION_ID, pol.ITEM__C, loc.ID, TRIM(s.VALUE), ''Available'',
           f.value:lot_no::VARCHAR, TRY_TO_DATE(f.value:lot_exp_date::VARCHAR, ''YYYY-MM-DD''), proj.ID, 1, :V_NOW, :V_NOW
    FROM Purchase_Order_Line__c pol
    JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
    JOIN Item__c itm ON itm.ID = pol.ITEM__C
    JOIN Location_Id__c loc ON loc.NAME = f.value:location_name::VARCHAR AND loc.DIVISION_ID__C = :V_DIVISION_ID AND loc.ISDELETED = FALSE
    LEFT JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE,
    TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
    WHERE itm.ITEM_TYPE__C = ''Direct'' AND itm.SERIAL_CONTROLLED__C = TRUE;

    /* MERGE Inventory by Site/Project */
    MERGE INTO Inventory_item_by_site_project__c T
    USING (
        SELECT proj.ID AS PROJECT_ID__C, pol.ITEM__C AS INVENTORY_ITEM_ID__C, SUM(f.value:receipt_qty::NUMBER(18,6)) AS QTY
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE
        WHERE itm.ITEM_TYPE__C = ''Direct''
        GROUP BY 1, 2
    ) S
    ON T.PROJECT_ID__C = S.PROJECT_ID__C AND T.INVENTORY_ITEM_ID__C = S.INVENTORY_ITEM_ID__C
    WHEN MATCHED THEN UPDATE SET QUANTITY_ONHAND__C = T.QUANTITY_ONHAND__C + S.QTY, LASTMODIFIEDDATE = :V_NOW
    WHEN NOT MATCHED THEN INSERT (PROJECT_ID__C, INVENTORY_ITEM_ID__C, QUANTITY_ONHAND__C, CREATEDDATE, LASTMODIFIEDDATE) 
        VALUES (S.PROJECT_ID__C, S.INVENTORY_ITEM_ID__C, S.QTY, :V_NOW, :V_NOW);

    /* MERGE Item_Project */
    MERGE INTO Item_Project__c T
    USING (
        SELECT pol.ITEM__C AS ITEM_ID, proj.ID AS PROJECT_ID, 
               SUM(f.value:receipt_qty::NUMBER(18,6)) AS RECEIPT_QTY, 
               SUM(f.value:receipt_qty::NUMBER(18,6) * pol.UNIT_PRICE__C) / NULLIF(SUM(f.value:receipt_qty::NUMBER(18,6)), 0) AS PURCHASE_PRICE
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE
        WHERE itm.ITEM_TYPE__C = ''Direct''
        GROUP BY 1, 2
    ) S
    ON T.ITEM__C = S.ITEM_ID AND T.PROJECT__C = S.PROJECT_ID
    WHEN MATCHED THEN
        UPDATE SET
            ONHAND_QUANTITY__C = T.ONHAND_QUANTITY__C + S.RECEIPT_QTY,
            AVERAGE_TOTAL_COST__C = ((COALESCE(T.ONHAND_QUANTITY__C, 0) * COALESCE(T.AVERAGE_TOTAL_COST__C, 0)) + (S.RECEIPT_QTY * S.PURCHASE_PRICE)) / 
                                    NULLIF((COALESCE(T.ONHAND_QUANTITY__C, 0) + S.RECEIPT_QTY), 0),
            LASTMODIFIEDDATE = :V_NOW
    WHEN NOT MATCHED THEN
        INSERT (ITEM__C, PROJECT__C, ONHAND_QUANTITY__C, AVERAGE_TOTAL_COST__C, NON_NETTABLE_QUANTITY__C, ISDELETED, CREATEDDATE, LASTMODIFIEDDATE)
        VALUES (S.ITEM_ID, S.PROJECT_ID, S.RECEIPT_QTY, S.PURCHASE_PRICE, 0, FALSE, :V_NOW, :V_NOW);

    /* INSERT Cost Transactions - Inventory Leg */
    INSERT INTO Cost_Transactions__c (
        DIVISION__C, ITEM_ID__C, PROJECT_ID__C, TRANSACTION_QUANTITY__C, UNIT_COST__C, EXTENDED_COST__C,
        QTY_IMPACT__C, ACCOUNTING_DATE__C, DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C, TRANSACTION_ID__C, TRANSACTION_SUB_ID__C, CREATEDDATE
    )
    SELECT
        :V_DIVISION_ID, pol.ITEM__C, proj.ID, f.value:receipt_qty::NUMBER(18,6), 
        isd.STANDARD_TOTAL_COST__C, isd.STANDARD_TOTAL_COST__C * f.value:receipt_qty::NUMBER(18,6),
        ''I'', :V_RECEIPT_DATE, :V_INV_DEBIT_ACCT, :V_INV_CREDIT_ACCT,
        :V_TRANSACTION_ID, :V_TRANSACTION_SUB_ID, :V_NOW
    FROM Purchase_Order_Line__c pol
    JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
    JOIN Item__c itm ON itm.ID = pol.ITEM__C
    LEFT JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE
    JOIN Item_Std__c isd ON isd.ITEM_ID__C = pol.ITEM__C
    WHERE itm.ITEM_TYPE__C = ''Direct'';

    /* INSERT Cost Transactions - PPV Leg (Favorable = Credit, Unfavorable = Debit) */
    IF (:V_PPV_MAPPING_EXISTS = 1) THEN
        INSERT INTO Cost_Transactions__c (
            DIVISION__C, ITEM_ID__C, PROJECT_ID__C, TRANSACTION_QUANTITY__C, UNIT_COST__C, EXTENDED_COST__C,
            QTY_IMPACT__C, ACCOUNTING_DATE__C, DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C, TRANSACTION_ID__C, TRANSACTION_SUB_ID__C, CREATEDDATE
        )
        SELECT
            :V_DIVISION_ID, pol.ITEM__C, proj.ID, f.value:receipt_qty::NUMBER(18,6),
            COALESCE(pol.UNIT_PRICE__C, 0) - COALESCE(isd.STANDARD_TOTAL_COST__C, 0), 
            (COALESCE(pol.UNIT_PRICE__C, 0) - COALESCE(isd.STANDARD_TOTAL_COST__C, 0)) * f.value:receipt_qty::NUMBER(18,6),
            ''N'', :V_RECEIPT_DATE, 
            CASE WHEN pol.UNIT_PRICE__C > isd.STANDARD_TOTAL_COST__C THEN :V_PPV_DEBIT_ACCT ELSE :V_PPV_CREDIT_ACCT END,
            CASE WHEN pol.UNIT_PRICE__C > isd.STANDARD_TOTAL_COST__C THEN :V_PPV_CREDIT_ACCT ELSE :V_PPV_DEBIT_ACCT END,
            :V_TRANSACTION_ID, ''PPV'', :V_NOW
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        LEFT JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE
        JOIN Item_Std__c isd ON isd.ITEM_ID__C = pol.ITEM__C
        WHERE itm.ITEM_TYPE__C = ''Direct''
          AND ABS(COALESCE(pol.UNIT_PRICE__C, 0) - COALESCE(isd.STANDARD_TOTAL_COST__C, 0)) >= 0.01;
    END IF;

    /* INSERT GL Transactions */
    INSERT INTO GL_Transactions__c (
        COMPANYID, DIVISIONID__C, GLACCOUNT__C, ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
        DEBIT_AMOUNT__C, CREDIT_AMOUNT__C, ITEMID__C, PROJECT_ID__C, CREATEDDATE, LASTMODIFIEDDATE
    )
    SELECT :V_COMPANY_ID, :V_DIVISION_ID, :V_INV_DEBIT_ACCT, :V_RECEIPT_DATE, :V_GL_YEAR_ID, :V_GL_PERIOD_ID,
           COALESCE(isd.STANDARD_TOTAL_COST__C, 0) * f.value:receipt_qty::NUMBER(18,6), 0, pol.ITEM__C, proj.ID, :V_NOW, :V_NOW
    FROM Purchase_Order_Line__c pol
    JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
    JOIN Item__c itm ON itm.ID = pol.ITEM__C
    LEFT JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE
    JOIN Item_Std__c isd ON isd.ITEM_ID__C = pol.ITEM__C
    WHERE itm.ITEM_TYPE__C = ''Direct''
    UNION ALL
    SELECT :V_COMPANY_ID, :V_DIVISION_ID, :V_INV_CREDIT_ACCT, :V_RECEIPT_DATE, :V_GL_YEAR_ID, :V_GL_PERIOD_ID,
           0, COALESCE(isd.STANDARD_TOTAL_COST__C, 0) * f.value:receipt_qty::NUMBER(18,6), pol.ITEM__C, proj.ID, :V_NOW, :V_NOW
    FROM Purchase_Order_Line__c pol
    JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
    JOIN Item__c itm ON itm.ID = pol.ITEM__C
    LEFT JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE
    JOIN Item_Std__c isd ON isd.ITEM_ID__C = pol.ITEM__C
    WHERE itm.ITEM_TYPE__C = ''Direct'';

    IF (:V_PPV_MAPPING_EXISTS = 1) THEN
        INSERT INTO GL_Transactions__c (
            COMPANYID, DIVISIONID__C, GLACCOUNT__C, ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
            DEBIT_AMOUNT__C, CREDIT_AMOUNT__C, ITEMID__C, PROJECT_ID__C, CREATEDDATE, LASTMODIFIEDDATE
        )
        SELECT :V_COMPANY_ID, :V_DIVISION_ID, 
               CASE WHEN pol.UNIT_PRICE__C > isd.STANDARD_TOTAL_COST__C THEN :V_PPV_DEBIT_ACCT ELSE :V_PPV_CREDIT_ACCT END,
               :V_RECEIPT_DATE, :V_GL_YEAR_ID, :V_GL_PERIOD_ID,
               CASE WHEN pol.UNIT_PRICE__C > isd.STANDARD_TOTAL_COST__C 
                    THEN ABS((pol.UNIT_PRICE__C - isd.STANDARD_TOTAL_COST__C) * f.value:receipt_qty::NUMBER(18,6)) 
                    ELSE 0 END,
               CASE WHEN pol.UNIT_PRICE__C < isd.STANDARD_TOTAL_COST__C 
                    THEN ABS((pol.UNIT_PRICE__C - isd.STANDARD_TOTAL_COST__C) * f.value:receipt_qty::NUMBER(18,6)) 
                    ELSE 0 END,
               pol.ITEM__C, proj.ID,
               :V_NOW, :V_NOW
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        LEFT JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE
        JOIN Item_Std__c isd ON isd.ITEM_ID__C = pol.ITEM__C
        WHERE itm.ITEM_TYPE__C = ''Direct''
          AND ABS(COALESCE(pol.UNIT_PRICE__C, 0) - COALESCE(isd.STANDARD_TOTAL_COST__C, 0)) >= 0.01
        UNION ALL
        SELECT :V_COMPANY_ID, :V_DIVISION_ID,
               CASE WHEN pol.UNIT_PRICE__C > isd.STANDARD_TOTAL_COST__C THEN :V_PPV_CREDIT_ACCT ELSE :V_PPV_DEBIT_ACCT END,
               :V_RECEIPT_DATE, :V_GL_YEAR_ID, :V_GL_PERIOD_ID,
               CASE WHEN pol.UNIT_PRICE__C < isd.STANDARD_TOTAL_COST__C 
                    THEN ABS((pol.UNIT_PRICE__C - isd.STANDARD_TOTAL_COST__C) * f.value:receipt_qty::NUMBER(18,6)) 
                    ELSE 0 END,
               CASE WHEN pol.UNIT_PRICE__C > isd.STANDARD_TOTAL_COST__C 
                    THEN ABS((pol.UNIT_PRICE__C - isd.STANDARD_TOTAL_COST__C) * f.value:receipt_qty::NUMBER(18,6)) 
                    ELSE 0 END,
               pol.ITEM__C, proj.ID,
               :V_NOW, :V_NOW
        FROM Purchase_Order_Line__c pol
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f ON pol.NAME = f.value:po_line_number::VARCHAR AND pol.PURCHASE_ORDER__C = :V_PO_ID
        JOIN Item__c itm ON itm.ID = pol.ITEM__C
        LEFT JOIN Project__c proj ON proj.NAME = f.value:project_name::VARCHAR AND proj.DIVISION__C = :V_DIVISION_ID AND proj.ISDELETED = FALSE
        JOIN Item_Std__c isd ON isd.ITEM_ID__C = pol.ITEM__C
        WHERE itm.ITEM_TYPE__C = ''Direct''
          AND ABS(COALESCE(pol.UNIT_PRICE__C, 0) - COALESCE(isd.STANDARD_TOTAL_COST__C, 0)) >= 0.01;
    END IF;

    /* UPDATE PO Lines */
    UPDATE Purchase_Order_Line__c
    SET
        QUANTITY_RECEIVED__C = COALESCE(QUANTITY_RECEIVED__C, 0) + src.RECEIPT_QTY,
        ACCEPTED_QUANTITY__C = COALESCE(QUANTITY_RECEIVED__C, 0) + src.RECEIPT_QTY,
        REMAINING_QUANTITY__C = ORDER_QUANTITY__C - (COALESCE(QUANTITY_RECEIVED__C, 0) + src.RECEIPT_QTY),
        REQUIRED_QUANTITY__C = ORDER_QUANTITY__C - (COALESCE(QUANTITY_RECEIVED__C, 0) + src.RECEIPT_QTY),
        STATUS__C = CASE
            WHEN (ORDER_QUANTITY__C - (COALESCE(QUANTITY_RECEIVED__C, 0) + src.RECEIPT_QTY)) <= 0
            THEN ''Lines Fully Received'' ELSE ''Lines Partially Received'' END,
        DATE_ADDED__C = :V_RECEIPT_DATE,
        LASTMODIFIEDDATE = :V_NOW
    FROM (
        SELECT f.value:po_line_number::VARCHAR AS PO_LINE_NUMBER, f.value:receipt_qty::NUMBER(18,6) AS RECEIPT_QTY
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    ) src
    WHERE NAME = src.PO_LINE_NUMBER AND PURCHASE_ORDER__C = :V_PO_ID;

    /* UPDATE PO Header */
    UPDATE Purchase_Order__c
    SET
        STATUS__C = CASE
            WHEN EXISTS (SELECT 1 FROM Purchase_Order_Line__c WHERE PURCHASE_ORDER__C = :V_PO_ID AND ORDER_QUANTITY__C > COALESCE(QUANTITY_RECEIVED__C, 0))
            THEN ''Partially Received'' ELSE ''Fully Received'' END,
        LASTMODIFIEDDATE = :V_NOW
    WHERE ID = :V_PO_ID;

    COMMIT;

    RETURN ''SUCCESS: PO Receipt created for '' || :V_PO_ID || '' ('' || :V_LINE_COUNT || '' lines processed)'';

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN ''ERROR: '' || SQLERRM;

END;
';