CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.PO_RECEIPT_REVERSAL("P_COMPANY_IDENTIFIER" VARCHAR, "P_DIVISION_IDENTIFIER" VARCHAR, "P_PURCHASE_ORDER_NUMBER" VARCHAR, "P_PO_LINE_ID" VARCHAR, "P_RECEIPT_ID" VARCHAR, "P_REVERSE_QTY" NUMBER(18,6), "P_RTV_FLAG" BOOLEAN, "P_TRANSACTION_DATE" DATE, "P_PROJECT_IDENTIFIER" VARCHAR, "P_LOT_NO" VARCHAR, "P_SERIAL_LIST" VARCHAR, "P_SITE_IDENTIFIER" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE
    V_COMPANY_ID         VARCHAR;
    V_DIVISION_ID        VARCHAR;
    V_PROJECT_ID         VARCHAR;
    V_PO_ID              VARCHAR;
    V_SITE_ID            VARCHAR;
    V_RECEIPT_LINE_ID    VARCHAR;
    V_ITEM_ID            VARCHAR;
    V_LOCATION_ID        VARCHAR;
    V_UNIT_PRICE         NUMBER(18,6);
    V_NET_RECEIVED       NUMBER(18,6);
    V_ITEM_SERIAL_CTRL   BOOLEAN;
    V_ITEM_LOT_CTRL      BOOLEAN;
    V_ITEM_TYPE          VARCHAR;
    V_STD_COST           NUMBER(18,6);
    V_EXT_COST           NUMBER(18,6);
    V_ORIGINAL_UNIT_COST NUMBER(18,6);
    V_DEBIT              VARCHAR;
    V_CREDIT             VARCHAR;
    V_NOW                TIMESTAMP := CURRENT_TIMESTAMP();
    V_SERIAL_COUNT       NUMBER;
    V_SERIAL_IN_INV      NUMBER;
    V_SERIAL_INVALID     NUMBER;
    V_PO_LINE_STATUS     VARCHAR;
    V_PO_STATUS          VARCHAR;
    V_RECEIPT_PO_ID      VARCHAR;
    V_PO_LINE_PO_ID      VARCHAR;
    V_VENDOR_ID          VARCHAR;
    V_RECEIPT_NUMBER     NUMBER(4,0);
    V_QUANTITY_MATCHED   NUMBER(18,6);
    V_QUANTITY_ACCEPTED  NUMBER(18,6);
    V_CURRENT_RTV        NUMBER(18,6);
    V_ORIGINAL_RECEIPT_QTY NUMBER(18,6);
    V_INV_QTY            NUMBER(18,6);
    V_LOT_QTY            NUMBER(18,6);
    V_PO_QTY_RECEIVED    NUMBER(18,6);
    V_PO_ORDER_QTY       NUMBER(18,6);
    V_SITE_PROJECT_QTY   NUMBER(18,6);
    V_ITEM_PROJECT_QTY   NUMBER(18,6);
    V_GL_YEAR_ID         VARCHAR;
    V_GL_PERIOD_ID       VARCHAR;
    V_RESPONSE_JSON      VARCHAR;
    V_PARSED_JSON        VARIANT;
    V_STATUS             VARCHAR;
    V_MESSAGE            VARCHAR;
    
BEGIN

    BEGIN TRANSACTION;
    
    CALL GET_COMPANY_DETAILS(:P_COMPANY_IDENTIFIER) INTO :V_RESPONSE_JSON;
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;

    IF (V_STATUS <> ''SUCCESS'') THEN
        RETURN ''ERROR: Company could not be resolved - '' || V_PARSED_JSON:"message"::VARCHAR;
    END IF;

    V_COMPANY_ID := V_PARSED_JSON[''data''][''company_id'']::VARCHAR;

    CALL GET_DIVISION_DETAILS(:V_COMPANY_ID, :P_DIVISION_IDENTIFIER) INTO :V_RESPONSE_JSON;
        
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
        
    IF (V_STATUS = ''ERROR'' OR V_STATUS = ''INACTIVE'') THEN
       ROLLBACK;
       RETURN V_MESSAGE;
    ELSE
       V_DIVISION_ID := V_PARSED_JSON:"data":"division_id"::VARCHAR;
    END IF;

    CALL GET_PROJECT_DETAILS(:V_DIVISION_ID, :P_PROJECT_IDENTIFIER) INTO :V_RESPONSE_JSON;
            
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
            
    IF (V_STATUS = ''ERROR'' OR V_STATUS = ''INACTIVE'') THEN
       ROLLBACK;
        RETURN V_MESSAGE;
    ELSE
       V_PROJECT_ID := V_PARSED_JSON:"data":"project_id"::VARCHAR;
    END IF;

    /* ============================
       GAP 1 (part) — BASIC VALIDATION
    ============================ */
    IF (P_REVERSE_QTY <= 0) THEN
        ROLLBACK;
        RETURN ''ERROR: Reverse qty must be > 0'';
    END IF;

    /* ============================
       GET PO AND VALIDATE HEADER STATUS
    ============================ */
    SELECT ID, STATUS__C
    INTO   :V_PO_ID, :V_PO_STATUS
    FROM   Purchase_Order__c
    WHERE  PURCHASE_ORDER_NUMBER__C = :P_PURCHASE_ORDER_NUMBER
      AND  COMPANY__C               = :V_COMPANY_ID
      AND  ISDELETED                = FALSE;

    IF (V_PO_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Purchase Order not found for number '' || P_PURCHASE_ORDER_NUMBER;
    END IF;

    -- Validate PO header status - block if Closed, Cancelled, or Complete
    IF (V_PO_STATUS IN (''Closed'', ''Cancelled'', ''Complete'')) THEN
        ROLLBACK;
        RETURN ''ERROR: Cannot reverse PO '' || P_PURCHASE_ORDER_NUMBER || '' — PO header status is '' || V_PO_STATUS;
    END IF;

    /* ============================
       GAP 4 — VALIDATE PO LINE BELONGS TO RESOLVED PO
    ============================ */
    SELECT PURCHASE_ORDER__C,
           STATUS__C
    INTO   :V_PO_LINE_PO_ID,
           :V_PO_LINE_STATUS
    FROM   Purchase_Order_Line__c
    WHERE  ID        = :P_PO_LINE_ID
      AND  ISDELETED = FALSE;

    IF (V_PO_LINE_PO_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: PO Line not found: '' || P_PO_LINE_ID;
    END IF;

    IF (V_PO_LINE_PO_ID <> V_PO_ID) THEN
        ROLLBACK;
        RETURN ''ERROR: PO Line '' || P_PO_LINE_ID || '' does not belong to PO '' || P_PURCHASE_ORDER_NUMBER;
    END IF;

    /* ============================
       GAP 7 — PO LINE STATUS CHECK
       Block reversal if line is closed or in a terminal state.
    ============================ */
    IF (V_PO_LINE_STATUS IN (''Closed'', ''Cancelled'', ''Complete'')) THEN
        ROLLBACK;
        RETURN ''ERROR: Cannot reverse PO Line '' || P_PO_LINE_ID || '' — line status is '' || V_PO_LINE_STATUS;
    END IF;

    /* ============================
       GET RECEIPT LINE - DETERMINISTIC SELECTION
       Use ORDER BY to ensure deterministic selection, prioritize earliest receipt.
       Snowflake uses optimistic concurrency control instead of FOR UPDATE.
    ============================ */
    SELECT ID,
           PURCHASE_ITEM__C,
           LOCATION_ID__C,
           UNIT_PRICE__C,
           VENDOR__C,
           RECEIPT_NUMBER__C,
           COALESCE(QUANTITY_MATCHED__C, 0),
           COALESCE(QUANTITY_ACCEPTED__C, 0),
           COALESCE(QUANTITY_RTV__C, 0),
           RECEIPT_QUANTITY__C
    INTO   :V_RECEIPT_LINE_ID,
           :V_ITEM_ID,
           :V_LOCATION_ID,
           :V_UNIT_PRICE,
           :V_VENDOR_ID,
           :V_RECEIPT_NUMBER,
           :V_QUANTITY_MATCHED,
           :V_QUANTITY_ACCEPTED,
           :V_CURRENT_RTV,
           :V_ORIGINAL_RECEIPT_QTY
    FROM   PO_Receipt_Line__c
    WHERE  PO_RECEIPT__C           = :P_RECEIPT_ID
      AND  PURCHASE_ORDER_LINE__C  = :P_PO_LINE_ID
      AND  ISDELETED               = FALSE
      AND  RECEIPT_QUANTITY__C     > 0
    ORDER BY RECEIPT_DATE__C ASC, RECEIPT_NUMBER__C ASC, ID ASC
    LIMIT 1;

    IF (V_RECEIPT_LINE_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: No positive receipt line found for Receipt '' || P_RECEIPT_ID || '' and PO Line '' || P_PO_LINE_ID;
    END IF;

    /* ============================
       GAP 1 — AP MATCH PROTECTION
       If any quantity on this receipt line has already been matched to an AP
       vendor invoice, block the reversal entirely. Reversing inventory while
       AP is already matched causes a GRNI/accrual mismatch. The AP match
       must be reversed first before the receipt can be reversed.
    ============================ */
    IF (V_QUANTITY_MATCHED > 0) THEN
        ROLLBACK;
        RETURN ''ERROR: Receipt line has already been matched to AP (QUANTITY_MATCHED__C = '' ||
               V_QUANTITY_MATCHED || ''). Reverse the AP match first.'';
    END IF;

    /* ============================
       GAP 3 — VALIDATE RECEIPT BELONGS TO THE RESOLVED PO
    ============================ */
    SELECT PURCHASE_ORDER__C
    INTO   :V_RECEIPT_PO_ID
    FROM   Purchase_receipt__c
    WHERE  ID        = :P_RECEIPT_ID
      AND  ISDELETED = FALSE;

    IF (V_RECEIPT_PO_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Receipt not found: '' || P_RECEIPT_ID;
    END IF;

    IF (V_RECEIPT_PO_ID <> V_PO_ID) THEN
        ROLLBACK;
        RETURN ''ERROR: Receipt '' || P_RECEIPT_ID || '' does not belong to PO '' || P_PURCHASE_ORDER_NUMBER;
    END IF;

    /* ============================
       GAP 2 — NET RECEIVED VALIDATION (architecturally consistent)
       Sum all RECEIPT_QUANTITY__C (positive originals + negative reversals)
       AND subtract any in-place RTV quantities recorded on positive lines.
       This correctly handles both the RTV path (QUANTITY_RTV__C incremented in place)
       and the reversal path (negative line inserted), ensuring the validation
       is reliable regardless of which path was historically used.
    ============================ */
    SELECT COALESCE(SUM(RECEIPT_QUANTITY__C), 0)
         - COALESCE(SUM(QUANTITY_RTV__C), 0)
    INTO   :V_NET_RECEIVED
    FROM   PO_Receipt_Line__c
    WHERE  PO_RECEIPT__C           = :P_RECEIPT_ID
      AND  PURCHASE_ORDER_LINE__C  = :P_PO_LINE_ID;

    IF (P_REVERSE_QTY > V_NET_RECEIVED) THEN
        ROLLBACK;
        RETURN ''ERROR: Reverse qty '' || P_REVERSE_QTY ||
               '' exceeds net reversible qty of '' || V_NET_RECEIVED;
    END IF;

    /* ============================
       ITEM CONTROL FLAGS AND TYPE
       Fetch item type to determine if inventory should be impacted.
       Service and indirect items should not affect inventory.
    ============================ */
    SELECT SERIAL_CONTROLLED__C,
           LOT_CONTROLLED__C,
           ITEM_TYPE__C
    INTO   :V_ITEM_SERIAL_CTRL,
           :V_ITEM_LOT_CTRL,
           :V_ITEM_TYPE
    FROM   Item__c
    WHERE  ID        = :V_ITEM_ID
      AND  ISDELETED = FALSE;

    /* ============================
       VALIDATE REVERSE QTY AGAINST ORIGINAL RECEIPT
       The reverse quantity should not exceed the original receipt line quantity.
       This provides an additional safeguard beyond net received validation.
    ============================ */
    IF (P_REVERSE_QTY > V_ORIGINAL_RECEIPT_QTY) THEN
        ROLLBACK;
        RETURN ''ERROR: Reverse qty ('' || P_REVERSE_QTY ||
               '') exceeds original receipt line quantity ('' || V_ORIGINAL_RECEIPT_QTY || '')'';
    END IF;

    /* ============================
       GAP 2 — RTV LIMIT CONTROL
       When P_RTV_FLAG = TRUE, verify that the cumulative RTV quantity after
       this operation does not exceed QUANTITY_ACCEPTED__C on the receipt line.
       Without this, repeated RTV calls can push RTV far beyond what was
       accepted, causing logical inventory corruption.
    ============================ */
    IF (:P_RTV_FLAG = TRUE) THEN
        IF (V_CURRENT_RTV + P_REVERSE_QTY > V_QUANTITY_ACCEPTED) THEN
            ROLLBACK;
            RETURN ''ERROR: RTV quantity ('' || (V_CURRENT_RTV + :P_REVERSE_QTY) ||
                   '') would exceed accepted quantity ('' || V_QUANTITY_ACCEPTED ||
                   ''). Current RTV already = '' || V_CURRENT_RTV;
        END IF;
    END IF;

    /* ============================
       GAP 3 — LOT-CONTROLLED VALIDATION
       For lot-controlled, non-serial items:
         (a) P_LOT_NO must be provided
         (b) The lot must exist in inventory at the given location/project
         (c) The lot must have sufficient quantity to cover P_REVERSE_QTY
    ============================ */
    IF (V_ITEM_LOT_CTRL = TRUE AND V_ITEM_SERIAL_CTRL = FALSE) THEN

        IF (P_LOT_NO IS NULL OR TRIM(P_LOT_NO) = '''') THEN
            ROLLBACK;
            RETURN ''ERROR: P_LOT_NO is required for lot-controlled item '' || V_ITEM_ID;
        END IF;

        SELECT COALESCE(SUM(QUANTITY__C), 0)
        INTO   :V_LOT_QTY
        FROM   Inventory_Item_by_Location__c
        WHERE  ITEM_NO__C      = :V_ITEM_ID
          AND  LOCATION__C     = :V_LOCATION_ID
          AND  PROJECT__C = :V_PROJECT_ID
          AND  LOT_NO__C       = :P_LOT_NO
          AND  ISDELETED       = FALSE;

        IF (V_LOT_QTY <= 0) THEN
            ROLLBACK;
            RETURN ''ERROR: Lot '' || P_LOT_NO || '' not found in inventory at the specified location/project.'' || V_PROJECT_ID || V_LOCATION_ID;
        END IF;

        IF (P_REVERSE_QTY > V_LOT_QTY) THEN
            ROLLBACK;
            RETURN ''ERROR: Reverse qty ('' || P_REVERSE_QTY ||
                   '') exceeds available lot quantity ('' || V_LOT_QTY ||
                   '') for Lot '' || P_LOT_NO;
        END IF;

    END IF;

    /* ============================
       GAP 5 — SERIAL LIST VALIDATION
       For serial-controlled items, verify:
         (a) P_SERIAL_LIST is not null/empty
         (b) The count of serials matches P_REVERSE_QTY
         (c) Each serial actually exists in inventory at the given location/project
         (d) Each serial record has quantity ≤ 1 (data model constraint)
    ============================ */
    IF (V_ITEM_SERIAL_CTRL = TRUE) THEN

        IF (P_SERIAL_LIST IS NULL OR TRIM(P_SERIAL_LIST) = '''') THEN
            ROLLBACK;
            RETURN ''ERROR: Serial list is required for serial-controlled item '' || V_ITEM_ID;
        END IF;

        SELECT COUNT(DISTINCT TRIM(VALUE))
        INTO   :V_SERIAL_COUNT
        FROM   TABLE(SPLIT_TO_TABLE(:P_SERIAL_LIST, '',''));

        IF (V_SERIAL_COUNT <> P_REVERSE_QTY) THEN
            ROLLBACK;
            RETURN ''ERROR: Serial count ('' || V_SERIAL_COUNT ||
                   '') does not match reverse qty ('' || P_REVERSE_QTY || '')'';
        END IF;

        -- Validate each serial exists and has quantity ≤ 1
        SELECT COUNT(*)
        INTO   :V_SERIAL_IN_INV
        FROM   Inventory_Item_by_Location__c
        WHERE  SERIAL_NO__C    IN (
                   SELECT TRIM(VALUE)
                   FROM   TABLE(SPLIT_TO_TABLE(:P_SERIAL_LIST, '',''))
               )
          AND  ITEM_NO__C      = :V_ITEM_ID
          AND  LOCATION__C     = :V_LOCATION_ID
          AND  PROJECT__C = :V_PROJECT_ID
          AND  ISDELETED       = FALSE;

        IF (V_SERIAL_IN_INV <> V_SERIAL_COUNT) THEN
            ROLLBACK;
            RETURN ''ERROR: One or more serials not found in inventory at the specified location/project. '' ||
                   ''Expected '' || V_SERIAL_COUNT || '', found '' || V_SERIAL_IN_INV;
        END IF;

        -- Validate serial quantity constraint (each serial record must have qty ≤ 1)
        SELECT COUNT(*)
        INTO   :V_SERIAL_INVALID
        FROM   Inventory_Item_by_Location__c
        WHERE  SERIAL_NO__C    IN (
                   SELECT TRIM(VALUE)
                   FROM   TABLE(SPLIT_TO_TABLE(:P_SERIAL_LIST, '',''))
               )
          AND  ITEM_NO__C      = :V_ITEM_ID
          AND  LOCATION__C     = :V_LOCATION_ID
          AND  PROJECT__C = :V_PROJECT_ID
          AND  COALESCE(QUANTITY__C, 0) > 1
          AND  ISDELETED       = FALSE;

        IF (V_SERIAL_INVALID > 0) THEN
            ROLLBACK;
            RETURN ''ERROR: '' || V_SERIAL_INVALID || '' serial record(s) have quantity > 1, violating data model constraint.'';
        END IF;

    END IF;

    /* ============================
       RTV vs REVERSAL
    ============================ */
    IF (:P_RTV_FLAG = TRUE) THEN

        -- Update receipt line RTV quantity in place
        UPDATE PO_Receipt_Line__c
        SET    QUANTITY_RTV__C = COALESCE(QUANTITY_RTV__C, 0) + :P_REVERSE_QTY,
               LASTMODIFIEDDATE = :V_NOW
        WHERE  ID = :V_RECEIPT_LINE_ID;

        -- Sync parent Purchase_receipt__c RTV quantity
        UPDATE Purchase_receipt__c
        SET    QUANTITY_RTV__C = COALESCE(QUANTITY_RTV__C, 0) + :P_REVERSE_QTY,
               LASTMODIFIEDDATE = :V_NOW
        WHERE  ID        = :P_RECEIPT_ID
          AND  ISDELETED = FALSE;

    ELSE

        -- Insert a negative receipt line to represent the reversal
        INSERT INTO PO_Receipt_Line__c (
            NAME,
            PO_RECEIPT__C,
            PURCHASE_ORDER__C,
            PURCHASE_ORDER_LINE__C,
            PURCHASE_ITEM__C,
            RECEIPT_QUANTITY__C,
            UNIT_PRICE__C,
            LOCATION_ID__C,
            RECEIPT_DATE__C,
            MATCH_STATUS__C,
            VENDOR__C,
            QUANTITY_ACCEPTED__C,
            RECEIPT_NUMBER__C
        ) SELECT
            ''RCPTL-REVERSAL-'' || :P_PO_LINE_ID || ''-'' || TO_CHAR(COALESCE(:P_TRANSACTION_DATE, CURRENT_DATE()), ''YYYY-MM-DD''),
            :P_RECEIPT_ID,
            :V_PO_ID,
            :P_PO_LINE_ID,
            :V_ITEM_ID,
            -:P_REVERSE_QTY,
            :V_UNIT_PRICE,
            :V_LOCATION_ID,
            COALESCE(:P_TRANSACTION_DATE, CURRENT_DATE()),
            ''Unmatched'',
            :V_VENDOR_ID,
            0,
            :V_RECEIPT_NUMBER;
        
        -- Update Purchase_receipt header to reflect the reversal
        UPDATE Purchase_receipt__c
        SET    QUANTITY_RECEIVED__C = COALESCE(QUANTITY_RECEIVED__C, 0) - :P_REVERSE_QTY,
               TOTAL_COST__C = COALESCE(TOTAL_COST__C, 0) - (:P_REVERSE_QTY * :V_UNIT_PRICE),
               LASTMODIFIEDDATE = :V_NOW
        WHERE  ID        = :P_RECEIPT_ID
          AND  ISDELETED = FALSE;

    END IF;

    /* ============================
       INVENTORY REDUCTION - ONLY FOR STOCK/DIRECT ITEMS
       Service and indirect items do not affect inventory.
    ============================ */
    IF (V_ITEM_TYPE NOT IN (''Service'', ''Indirect'')) THEN

        IF (V_ITEM_SERIAL_CTRL = TRUE) THEN

            DELETE FROM Inventory_Item_by_Location__c
            WHERE  SERIAL_NO__C    IN (
                       SELECT TRIM(VALUE)
                       FROM   TABLE(SPLIT_TO_TABLE(:P_SERIAL_LIST, '',''))
                   )
              AND  ITEM_NO__C      = :V_ITEM_ID
              AND  LOCATION__C     = :V_LOCATION_ID
              AND  PROJECT__C = :V_PROJECT_ID;

        ELSE

            /* ============================
               GAP 5 — INVENTORY NEGATIVE PROTECTION (non-serial items)
               Validate inventory quantity and use conditional update for concurrency.
            ============================ */
            SELECT COALESCE(SUM(QUANTITY__C), 0)
            INTO   :V_INV_QTY
            FROM   Inventory_Item_by_Location__c
            WHERE  ITEM_NO__C      = :V_ITEM_ID
              AND  LOCATION__C     = :V_LOCATION_ID
              AND  PROJECT__C = :V_PROJECT_ID
              AND  (:V_ITEM_LOT_CTRL = FALSE OR LOT_NO__C = :P_LOT_NO)
              AND  ISDELETED       = FALSE;

            IF (P_REVERSE_QTY > V_INV_QTY) THEN
                ROLLBACK;
                RETURN ''ERROR: Reverse qty ('' || P_REVERSE_QTY ||
                       '') exceeds available inventory qty ('' || V_INV_QTY ||
                       '') at the specified location/project. Cannot create negative inventory.'';
            END IF;

            -- Conditional update with negative protection
            UPDATE Inventory_Item_by_Location__c
            SET    QUANTITY__C = QUANTITY__C - :P_REVERSE_QTY
            WHERE  ITEM_NO__C      = :V_ITEM_ID
              AND  LOCATION__C     = :V_LOCATION_ID
              AND  PROJECT__C = :V_PROJECT_ID
              AND  (:V_ITEM_LOT_CTRL = FALSE OR LOT_NO__C = :P_LOT_NO)
              AND  QUANTITY__C     >= :P_REVERSE_QTY;

            -- Verify update succeeded (race condition check)
            IF (SQLROWCOUNT = 0) THEN
                ROLLBACK;
                RETURN ''ERROR: Inventory update failed. Possible concurrent modification or insufficient quantity.'';
            END IF;

        END IF;

    END IF;

    /* ============================
       UPDATE SITE/PROJECT BALANCE WITH VALIDATION
       Only update if item type should affect inventory.
       Add negative protection and existence validation.
    ============================ */
    IF (P_SITE_IDENTIFIER IS NOT NULL AND V_ITEM_TYPE NOT IN (''Service'', ''Indirect'')) THEN

        CALL GET_SITE_DETAILS(:V_DIVISION_ID, :P_SITE_IDENTIFIER)
        INTO :V_RESPONSE_JSON;

        V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
        V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
        V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;

        IF (V_STATUS = ''SUCCESS'') THEN
            V_SITE_ID := V_PARSED_JSON[''data''][''site_id'']::VARCHAR;

            -- Validate site/project balance exists and has sufficient quantity
            -- NOTE: Creation procedure only uses PROJECT_ID__C + INVENTORY_ITEM_ID__C
            SELECT COALESCE(QUANTITY_ONHAND__C, 0)
            INTO   :V_SITE_PROJECT_QTY
            FROM   Inventory_item_by_site_project__c
            WHERE  PROJECT_ID__C        = :V_PROJECT_ID
              AND  INVENTORY_ITEM_ID__C = :V_ITEM_ID;

            IF (V_SITE_PROJECT_QTY IS NULL OR V_SITE_PROJECT_QTY <= 0) THEN
                ROLLBACK;
                RETURN ''ERROR: Site/Project balance record not found or has zero quantity for Project '' || P_PROJECT_IDENTIFIER ||
                       '', Item '' || V_ITEM_ID;
            END IF;

            IF (P_REVERSE_QTY > V_SITE_PROJECT_QTY) THEN
                ROLLBACK;
                RETURN ''ERROR: Reverse qty ('' || P_REVERSE_QTY ||
                       '') exceeds site/project balance ('' || V_SITE_PROJECT_QTY ||
                       ''). Cannot create negative balance.'';
            END IF;

            -- Conditional update with negative protection
            -- NOTE: Creation procedure only matches on PROJECT_ID__C + INVENTORY_ITEM_ID__C
            -- SITE_ID__C is NOT used in the creation MERGE, so we exclude it here too
            UPDATE Inventory_item_by_site_project__c
            SET    QUANTITY_ONHAND__C = QUANTITY_ONHAND__C - :P_REVERSE_QTY,
                   LASTMODIFIEDDATE = :V_NOW
            WHERE  PROJECT_ID__C        = :V_PROJECT_ID
              AND  INVENTORY_ITEM_ID__C = :V_ITEM_ID
              AND  QUANTITY_ONHAND__C   >= :P_REVERSE_QTY;

            -- Verify update succeeded (race condition check)
            IF (SQLROWCOUNT = 0) THEN
                ROLLBACK;
                RETURN ''ERROR: Site/Project balance update failed. Possible concurrent modification or insufficient quantity.'';
            END IF;
        END IF;
    END IF;

    /* ============================
       UPDATE ITEM_PROJECT BALANCE
       Update project-level item balance when project is specified.
       Only for stock/direct items, with negative protection.
    ============================ */
    IF (V_PROJECT_ID IS NOT NULL AND V_ITEM_TYPE NOT IN (''Service'', ''Indirect'')) THEN

        -- Validate Item_Project balance exists and has sufficient quantity
        SELECT COALESCE(ONHAND_QUANTITY__C, 0)
        INTO   :V_ITEM_PROJECT_QTY
        FROM   ITEM_PROJECT__C
        WHERE  PROJECT__C = :V_PROJECT_ID
          AND  ITEM__C    = :V_ITEM_ID
          AND  ISDELETED  = FALSE;

        IF (V_ITEM_PROJECT_QTY IS NULL) THEN
            ROLLBACK;
            RETURN ''ERROR: Item_Project balance record not found for Project '' || P_PROJECT_IDENTIFIER ||
                   '', Item '' || V_ITEM_ID;
        END IF;

        IF (P_REVERSE_QTY > V_ITEM_PROJECT_QTY) THEN
            ROLLBACK;
            RETURN ''ERROR: Reverse qty ('' || P_REVERSE_QTY ||
                   '') exceeds item/project balance ('' || V_ITEM_PROJECT_QTY ||
                   ''). Cannot create negative balance.'';
        END IF;

        -- Conditional update with negative protection
        UPDATE ITEM_PROJECT__C
        SET    ONHAND_QUANTITY__C     = ONHAND_QUANTITY__C - :P_REVERSE_QTY,
               LASTMODIFIEDDATE       = :V_NOW
        WHERE  PROJECT__C = :V_PROJECT_ID
          AND  ITEM__C    = :V_ITEM_ID
          AND  ISDELETED  = FALSE
          AND  ONHAND_QUANTITY__C >= :P_REVERSE_QTY;

        -- Verify update succeeded (race condition check)
        IF (SQLROWCOUNT = 0) THEN
            ROLLBACK;
            RETURN ''ERROR: Item_Project balance update failed. Possible concurrent modification or insufficient quantity.'';
        END IF;

    END IF;

    /* ============================
       GAP 4 — UPDATE PO LINE QUANTITIES AND STATUS
       The receipt creation updates multiple fields that must be reversed:
       - QUANTITY_RECEIVED__C: Decrement by reverse qty
       - ACCEPTED_QUANTITY__C: Decrement by reverse qty (if not RTV path)
       - REMAINING_QUANTITY__C: Recalculate as ORDER_QTY - RECEIVED_QTY
       - REQUIRED_QUANTITY__C: Recalculate as ORDER_QTY - RECEIVED_QTY
       - STATUS__C: Recalculate based on received vs ordered
       
       Status logic must mirror the creation procedure exactly:
         QUANTITY_RECEIVED = 0            → ''Vendor Notified''
         0 < QUANTITY_RECEIVED < ORDER_QTY → ''Lines Partially Received''
         QUANTITY_RECEIVED >= ORDER_QTY   → ''Lines Fully Received''
    ============================ */
    
    -- First, decrement the received quantity
    UPDATE Purchase_Order_Line__c
    SET    QUANTITY_RECEIVED__C = COALESCE(QUANTITY_RECEIVED__C, 0) - :P_REVERSE_QTY,
           ACCEPTED_QUANTITY__C = COALESCE(ACCEPTED_QUANTITY__C, 0) - :P_REVERSE_QTY
    WHERE  ID = :P_PO_LINE_ID;

    -- Fetch post-update values to recalculate remaining and status
    SELECT COALESCE(QUANTITY_RECEIVED__C, 0),
           COALESCE(ORDER_QUANTITY__C, 0)
    INTO   :V_PO_QTY_RECEIVED,
           :V_PO_ORDER_QTY
    FROM   Purchase_Order_Line__c
    WHERE  ID = :P_PO_LINE_ID;

    -- Update remaining quantities and status
    UPDATE Purchase_Order_Line__c
    SET    REMAINING_QUANTITY__C = :V_PO_ORDER_QTY - :V_PO_QTY_RECEIVED,
           REQUIRED_QUANTITY__C = :V_PO_ORDER_QTY - :V_PO_QTY_RECEIVED,
           STATUS__C = CASE
                           WHEN :V_PO_QTY_RECEIVED <= 0              THEN ''Vendor Notified''
                           WHEN :V_PO_QTY_RECEIVED < :V_PO_ORDER_QTY  THEN ''Lines Partially Received''
                           ELSE                                           ''Lines Fully Received''
                       END
    WHERE  ID = :P_PO_LINE_ID;

    -- Recalculate PO Header status - must mirror creation logic exactly
    -- Status is based on whether all lines are fully received or not
    UPDATE Purchase_Order__c
    SET    STATUS__C = CASE
                           WHEN NOT EXISTS (
                               SELECT 1
                               FROM   Purchase_Order_Line__c
                               WHERE  PURCHASE_ORDER__C = :V_PO_ID
                                 AND  ISDELETED         = FALSE
                                 AND  COALESCE(QUANTITY_RECEIVED__C, 0) > 0
                           ) THEN ''Vendor Notified''
                           WHEN EXISTS (
                               SELECT 1
                               FROM   Purchase_Order_Line__c
                               WHERE  PURCHASE_ORDER__C = :V_PO_ID
                                 AND  ISDELETED         = FALSE
                                 AND  ORDER_QUANTITY__C > COALESCE(QUANTITY_RECEIVED__C, 0)
                           ) THEN ''Partially Received''
                           ELSE ''Fully Received''
                       END
    WHERE  ID        = :V_PO_ID
      AND  ISDELETED = FALSE;

    /* ============================
       LEDGER MAPPING
    ============================ */
    SELECT DEBIT_ACCOUNT__C,
           CREDIT_ACCOUNT__C
    INTO   :V_DEBIT,
           :V_CREDIT
    FROM   Ledger_Mapping__c
    WHERE  TRANSACTION_ID__C     = ''PORCPTR''
      AND  (TRANSACTION_SUB_ID__C IS NULL OR TRANSACTION_SUB_ID__C = CASE WHEN :P_RTV_FLAG THEN ''RTV'' ELSE NULL END);

    IF (V_DEBIT IS NULL OR V_CREDIT IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Ledger mapping not found for PORCPTR / '' ||
               CASE WHEN :P_RTV_FLAG THEN ''RTV'' ELSE NULL END;
    END IF;

    /* ============================
       COST CALCULATION - USE ORIGINAL RECEIPT COST
       Mirror the original receipt cost transaction rather than recalculating
       using current standard cost, to avoid valuation mismatches.
    ============================ */
    -- Use the unit price from the receipt line (which was used during receipt)
    V_ORIGINAL_UNIT_COST := V_UNIT_PRICE;
    V_EXT_COST := V_ORIGINAL_UNIT_COST * :P_REVERSE_QTY;   -- positive magnitude

    /* ============================
       RESOLVE GL PERIOD AND YEAR
    ============================ */
    SELECT ID
    INTO   :V_GL_PERIOD_ID
    FROM   GL_PERIOD__C
    WHERE  COALESCE(:P_TRANSACTION_DATE, CURRENT_DATE()) >= PERIOD_START_DATE__C
      AND  COALESCE(:P_TRANSACTION_DATE, CURRENT_DATE()) <= PERIOD_END_DATE__C
    LIMIT 1;

    IF (V_GL_PERIOD_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: No GL Period found for transaction date '' || COALESCE(:P_TRANSACTION_DATE, CURRENT_DATE());
    END IF;

    SELECT FISCAL_YEAR__C
    INTO   :V_GL_YEAR_ID
    FROM   GL_PERIOD__C
    WHERE  ID = :V_GL_PERIOD_ID;

    /* ============================
       COST TRANSACTION
    ============================ */
    INSERT INTO Cost_Transactions__c (
        DIVISION__C,
        ITEM_ID__C,
        PROJECT_ID__C,
        LOCATION_ID__C,
        TRANSACTION_QUANTITY__C,
        UNIT_COST__C,
        EXTENDED_COST__C,
        QTY_IMPACT__C,
        ACCOUNTING_DATE__C,
        CREDIT_ACCOUNT__C,
        DEBIT_ACCOUNT__C,
        TRANSACTION_ID__C,
        TRANSACTION_SUB_ID__C,
        PO_RECEIPT_TRANSACTION_ID__C,
        PURCHASE_ORDER_ID__C,
        CREATEDDATE
    ) SELECT
        :V_DIVISION_ID,
        :V_ITEM_ID,
        :V_PROJECT_ID,
        :V_LOCATION_ID,
        -:P_REVERSE_QTY,
        :V_ORIGINAL_UNIT_COST,
        -:V_EXT_COST,
        ''O'',
        COALESCE(:P_TRANSACTION_DATE, CURRENT_DATE()),
        :V_CREDIT,
        :V_DEBIT,
        ''PORCPTR'',
        CASE WHEN :P_RTV_FLAG THEN ''RTV'' ELSE NULL END,
        :P_RECEIPT_ID,
        :V_PO_ID,
        :V_NOW;

    /* ============================
       GL TRANSACTIONS - POST DEBIT AND CREDIT
    ============================ */
    -- Credit (reduce inventory/receiving account)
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
        ITEMID__C
    ) SELECT
        :V_COMPANY_ID,
        :V_DIVISION_ID,
        :V_CREDIT,
        COALESCE(:P_TRANSACTION_DATE, CURRENT_DATE()),
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        0,
        :V_EXT_COST,
        :V_NOW,
        :V_NOW,
        :V_ITEM_ID;

    -- Debit (increase GRNI/accrual or RTV account)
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
        ITEMID__C
    ) SELECT
        :V_COMPANY_ID,
        :V_DIVISION_ID,
        :V_DEBIT,
        COALESCE(:P_TRANSACTION_DATE, CURRENT_DATE()),
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        :V_EXT_COST,
        0,
        :V_NOW,
        :V_NOW,
        :V_ITEM_ID;

    COMMIT;
    RETURN ''SUCCESS: PO Receipt Reversal Completed'';

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN ''ERROR: '' || SQLERRM;
END;
';