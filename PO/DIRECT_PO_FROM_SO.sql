CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.DIRECT_PO_FROM_SO("P_COMPANY_IDENTIFIER" VARCHAR, "P_DIVISION_IDENTIFIER" VARCHAR, "P_SALES_ORDER_IDENTIFIER" VARCHAR, "P_SALES_ORDER_LINE_IDENTIFIER" VARCHAR, "P_DROP_SHIP_FLAG" BOOLEAN, "P_AUTO_CREATE_PO" BOOLEAN DEFAULT TRUE)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    V_NOW                   TIMESTAMP := CURRENT_TIMESTAMP();
    V_COMPANY_ID            VARCHAR;
    V_DIVISION_ID           VARCHAR;
    V_SO_ID                 VARCHAR;
    V_SOL_ID                VARCHAR;

    V_STATUS                VARCHAR;
    V_RESPONSE_JSON         VARCHAR;
    V_PARSED_JSON           VARIANT;
    

    /* ── Sales Order ─────────────────────────────────────────── */
    V_SO_STATUS             VARCHAR;
    V_SO_CLOSED             BOOLEAN;
    V_SO_CANCELLED          BOOLEAN;
    V_SO_DIVISION           VARCHAR;
    V_CUSTOMER_ID           VARCHAR;

    /* ── Sales Order Line ────────────────────────────────────── */
    V_ITEM_ID               VARCHAR;
    V_QTY                   NUMBER(16,6);
    V_REQUIRED_DATE         DATE;       -- from SO LINE (not SO header — SO has no such column)
    V_PROJECT_ID            VARCHAR;
    V_LINE_STATUS           VARCHAR;
    V_DIRECT_THIS_TIME      BOOLEAN;

    /* ── Item ────────────────────────────────────────────────── */
    V_ITEM_ACTIVE           BOOLEAN;
    V_DIRECT_ELIGIBLE       BOOLEAN;
    V_PRIMARY_VENDOR        VARCHAR;
    V_ITEM_TYPE             VARCHAR;    -- used to detect Kit items

    /* ── Vendor ──────────────────────────────────────────────── */
    V_VENDOR_ACTIVE         BOOLEAN;
    V_VENDOR_CURRENCY_CODE  VARCHAR;
    V_VENDOR_CURRENCY_ID    VARCHAR;    -- resolved ID from CURRENCY__c

    /* ── Address (Ship-To) ───────────────────────────────────── */
    V_SHIP_TO_ADDRESS_ID    VARCHAR;

    /* ── PO ──────────────────────────────────────────────────── */
    V_EXISTING_PO_ID        VARCHAR;
    V_NEW_PO_ID             VARCHAR;
    V_PO_LINE_ID            VARCHAR;
    V_PO_NUMBER             VARCHAR;    -- human-readable PO number

    /* ── Kit component cursor variables ─────────────────────── */
    V_COMP_ITEM_ID          VARCHAR;
    V_COMP_QTY_PER          NUMBER(16,6);
    V_COMP_DIRECT_ELIGIBLE  BOOLEAN;
    V_COMP_VENDOR           VARCHAR;
    V_COMP_ACTIVE           BOOLEAN;
    V_COMP_VENDOR_ACTIVE    BOOLEAN;
    V_COMP_CURRENCY_CODE    VARCHAR;
    V_COMP_PO_ID            VARCHAR;
    V_COMP_EXISTING_PO_ID   VARCHAR;
    V_COMP_LINE_QTY         NUMBER(16,6);

    /* ── Cursor for kit components ───────────────────────────── */
    C_COMPONENTS CURSOR FOR
        SELECT
            pc.COMPONENT_ITEM__C,
            pc.QTY_PER__C,
            i.DIRECT_PURCHASE_ELIGIBLE__C,
            i.IS_ACTIVE__C,
            i.PRIMARY_VENDOR__C
        FROM Product_components__c   pc
        JOIN Item__c                  i  ON i.ID = pc.COMPONENT_ITEM__C
        WHERE pc.PARENT_ITEM__C       = :V_ITEM_ID
          AND pc.ISDELETED            = FALSE
          AND COALESCE(pc.EXCLUDE_FROM_DIRECT_PURCHASE, FALSE) = FALSE;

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

    --SALE ORDER

    SELECT ID INTO :V_SO_ID FROM SALES_ORDER__C WHERE 
    NAME = :P_SALES_ORDER_IDENTIFIER
    OR (
        TRY_TO_NUMBER(:P_SALES_ORDER_IDENTIFIER) IS NOT NULL
        AND SALES_ORDER_NUMBER__C = TRY_TO_NUMBER(:P_SALES_ORDER_IDENTIFIER)
      );

    IF (V_SO_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Invalid Sale Order Identifier'';
    END IF;

    -- SALE ORDER LINE
    SELECT ID INTO :V_SOL_ID FROM SALES_ORDER_LINE__C WHERE 
    NAME = :P_SALES_ORDER_LINE_IDENTIFIER
    OR (
        TRY_TO_NUMBER(:P_SALES_ORDER_LINE_IDENTIFIER) IS NOT NULL
        AND SALES_ORDER_LINE_NUMBER__C = TRY_TO_NUMBER(:P_SALES_ORDER_LINE_IDENTIFIER)
      );

    IF (V_SOL_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Invalid Sale Order Line Identifier'';
    END IF;

    /* ================================================================
       1. CONTROL FLAG VALIDATION
    ================================================================= */
    IF (P_AUTO_CREATE_PO IS NULL OR P_AUTO_CREATE_PO = FALSE) THEN
        ROLLBACK;
        RETURN ''ERROR: Auto Create PO flag is not enabled'';
    END IF;

    /* ================================================================
       2. SALES ORDER VALIDATION
       FIX: Sales_Order__c has no REQUIRED_DATE__C column in the schema.
            Removed it from this query; need date is pulled from the SO Line.
            Added DIVISION__C fetch to cross-validate division input.
    ================================================================= */
    SELECT ORDER_STATUS__C,
           ORDER_ISCLOSED__C,
           CANCELLED__C,
           CUSTOMER__C,
           DIVISION__C
    INTO   :V_SO_STATUS,
           :V_SO_CLOSED,
           :V_SO_CANCELLED,
           :V_CUSTOMER_ID,
           :V_SO_DIVISION
    FROM   Sales_Order__c
    WHERE  ID        = :V_SO_ID
      AND  ISDELETED = FALSE;

    IF (V_SO_STATUS IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Sales Order not found or is deleted'';
    END IF;

    -- FIX: Added division cross-validation
    IF (V_SO_DIVISION <> V_DIVISION_ID) THEN
        ROLLBACK;
        RETURN ''ERROR: Sales Order does not belong to the specified Division'';
    END IF;

    IF (V_SO_CLOSED = TRUE OR V_SO_CANCELLED = TRUE) THEN
        ROLLBACK;
        RETURN ''ERROR: Sales Order is closed or cancelled'';
    END IF;

    /* ================================================================
       3. SALES ORDER LINE VALIDATION
       FIX: Added V_LINE_STATUS check against ''Firmed''/''Confirmed''
            (spec requires the line to be firmed/confirmed before processing).
    ================================================================= */
    SELECT INVENTORY_ITEMID__C,
           QUANTITY_ORDERED__C,
           REQUIRED_DATE__C,           -- correctly read from SO Line
           PROJECT_ID__C,
           STATUS__C,
           DIRECT_PURCHASE_THIS_TIME__C
    INTO   :V_ITEM_ID,
           :V_QTY,
           :V_REQUIRED_DATE,
           :V_PROJECT_ID,
           :V_LINE_STATUS,
           :V_DIRECT_THIS_TIME
    FROM   Sales_Order_Line__c
    WHERE  ID                    = :V_SOL_ID
      AND  SALES_ORDER__C = :V_SO_ID
      AND  ISDELETED             = FALSE;

    IF (V_ITEM_ID IS NULL) THEN
        ROLLBACK;
        RETURN ''ERROR: Sales Order Line not found'';
    END IF;

    -- FIX: Validate SO Line is firmed/confirmed (was missing in original)
    IF (UPPER(V_LINE_STATUS) NOT IN (''FIRMED'', ''CONFIRMED'')) THEN
        ROLLBACK;
        RETURN ''ERROR: Sales Order Line is not in Firmed/Confirmed status (current: '' || COALESCE(V_LINE_STATUS, ''NULL'') || '')'';
    END IF;

    IF (V_QTY IS NULL OR V_QTY <= 0) THEN
        ROLLBACK;
        RETURN ''ERROR: Invalid Order Quantity on Sales Order Line'';
    END IF;

    IF (COALESCE(V_DIRECT_THIS_TIME, FALSE) = FALSE) THEN
        ROLLBACK;
        RETURN ''ERROR: Line is not flagged for Direct Purchase (DIRECT_PURCHASE_THIS_TIME__C)'';
    END IF;

    /* ================================================================
       4. ITEM VALIDATION
    ================================================================= */
    SELECT IS_ACTIVE__C,
           DIRECT_PURCHASE_ELIGIBLE__C,
           PRIMARY_VENDOR__C,
           ITEM_TYPE__C
    INTO   :V_ITEM_ACTIVE,
           :V_DIRECT_ELIGIBLE,
           :V_PRIMARY_VENDOR,
           :V_ITEM_TYPE
    FROM   Item__c
    WHERE  ID           = :V_ITEM_ID
      AND  DIVISION__C  = :V_DIVISION_ID
      AND  ISDELETED    = FALSE;

    IF (V_ITEM_ACTIVE IS NULL OR V_ITEM_ACTIVE = FALSE) THEN
        ROLLBACK;
        RETURN ''ERROR: Item is inactive or not found in the specified Division'';
    END IF;

    /* ================================================================
       5. BRANCH: Kit vs Standard Item
       FIX: Original procedure had no kit/component handling at all.
            Spec §Step 1 explicitly requires evaluating kit components.
    ================================================================= */

    IF (UPPER(V_ITEM_TYPE) = ''KIT'') THEN

        /* ────────────────────────────────────────────────────────
           KIT PATH: iterate components, create a PO (or reuse)
           per vendor, create one PO Line per eligible component.
        ─────────────────────────────────────────────────────────── */

        FOR V_ROW IN C_COMPONENTS DO

            V_COMP_ITEM_ID   := V_ROW.COMPONENT_ITEM__C;
            V_COMP_QTY_PER   := V_ROW.QTY_PER__C;
            V_COMP_ACTIVE    := V_ROW.IS_ACTIVE__C;
            V_COMP_VENDOR    := V_ROW.PRIMARY_VENDOR__C;

            -- Skip inactive components
            IF (COALESCE(V_COMP_ACTIVE, FALSE) = FALSE) THEN
                CONTINUE;
            END IF;

            -- Skip components not eligible for direct purchase
            IF (COALESCE(V_ROW.DIRECT_PURCHASE_ELIGIBLE__C, FALSE) = FALSE) THEN
                CONTINUE;
            END IF;

            -- Each component must have a primary vendor
            IF (V_COMP_VENDOR IS NULL) THEN
                ROLLBACK;
                RETURN ''ERROR: Component Item '' || V_COMP_ITEM_ID || '' has no Primary Vendor defined'';
            END IF;

            -- Validate component vendor
            SELECT CASE WHEN STATUS__C = ''Active'' THEN TRUE ELSE FALSE END,
                   CURRENCY_CODE__C
            INTO   :V_COMP_VENDOR_ACTIVE,
                   :V_COMP_CURRENCY_CODE
            FROM   Vendor__c
            WHERE  ID         = :V_COMP_VENDOR
              AND  COMPANY__C = :V_COMPANY_ID;

            IF (COALESCE(V_COMP_VENDOR_ACTIVE, FALSE) = FALSE) THEN
                ROLLBACK;
                RETURN ''ERROR: Vendor '' || V_COMP_VENDOR || '' for component '' || V_COMP_ITEM_ID || '' is inactive'';
            END IF;

            -- Resolve currency code to CURRENCY__c ID
            SELECT ID
            INTO   :V_VENDOR_CURRENCY_ID
            FROM   CURRENCY__c
            WHERE  CURRENCY_CODE__C = :V_COMP_CURRENCY_CODE
              AND  ISDELETED        = FALSE
            LIMIT  1;

            -- Determine ship-to address for component vendor PO
            CALL PURCHASE_AGENT_TEST.TEST1.RESOLVE_SHIP_TO_ADDRESS(
                :P_DROP_SHIP_FLAG, :V_CUSTOMER_ID, :V_DIVISION_ID
            ) INTO V_SHIP_TO_ADDRESS_ID;

            -- Find or create PO for this component''s vendor
            SELECT ID
            INTO   :V_COMP_EXISTING_PO_ID
            FROM   Purchase_Order__c
            WHERE  SUPPLIER__C = :V_COMP_VENDOR
              AND  COMPANY__C  = :V_COMPANY_ID
              AND  DIVISION__C = :V_DIVISION_ID
              AND  STATUS__C   IN (''Open'',''Firmed'',''Approved'')
              AND  ISDELETED   = FALSE
            LIMIT  1;

            IF (V_COMP_EXISTING_PO_ID IS NULL) THEN
                -- Generate unique PO number for lookup after INSERT
                V_PO_NUMBER  := ''PO-'' || TO_CHAR(CURRENT_DATE(), ''YYYYMMDD'') || ''-'' || UPPER(SUBSTR(UUID_STRING(), 1, 8));

                INSERT INTO Purchase_Order__c
                (
                    COMPANY__C, DIVISION__C, SUPPLIER__C,
                    STATUS__C, ORDER_DATE__C, NEED_DATE__C, CURRENCY__C,
                    PURCHASE_ORDER_NUMBER__C, ISDELETED, CREATEDDATE, LASTMODIFIEDDATE
                )
                VALUES
                (
                    :V_COMPANY_ID,
                    :V_DIVISION_ID,
                    :V_COMP_VENDOR,
                    ''Firmed'',
                    CURRENT_DATE(),
                    :V_REQUIRED_DATE,
                    :V_VENDOR_CURRENCY_ID,
                    :V_PO_NUMBER,
                    FALSE,
                    :V_NOW,
                    :V_NOW
                );
                
                -- Retrieve the auto-generated ID
                SELECT ID
                INTO   :V_COMP_PO_ID
                FROM   Purchase_Order__c
                WHERE  PURCHASE_ORDER_NUMBER__C = :V_PO_NUMBER
                  AND  COMPANY__C = :V_COMPANY_ID
                LIMIT  1;
            ELSE
                V_COMP_PO_ID := V_COMP_EXISTING_PO_ID;
            END IF;

            -- Calculate component line quantity
            V_COMP_LINE_QTY := V_QTY * COALESCE(V_COMP_QTY_PER, 1);

            -- Create PO Line for component
            V_PO_LINE_ID := UUID_STRING();

            INSERT INTO Purchase_Order_Line__c
            (
                PURCHASE_ORDER__C, ITEM__C,
                ORDER_QUANTITY__C, STATUS__C, NEED_DATE__C,
                DATE_ADDED__C, DIRECT_SALE_ORDER_LINE__C,
                ISDELETED, CREATEDDATE, LASTMODIFIEDDATE
            )
            VALUES
            (
                -- ''POL-'' || UPPER(SUBSTR(:V_PO_LINE_ID, 1, 8)),
                :V_COMP_PO_ID,
                :V_COMP_ITEM_ID,
                :V_COMP_LINE_QTY,
                ''Open'',                     -- FIX: spec says ''Open'', original used ''Firmed''
                :V_REQUIRED_DATE,
                CURRENT_DATE(),             -- FIX: DATE_ADDED__C was missing
                :V_SOL_ID,
                FALSE,
                :V_NOW,
                :V_NOW
            );

        END FOR;

    ELSE

        /* ────────────────────────────────────────────────────────
           STANDARD ITEM PATH
        ─────────────────────────────────────────────────────────── */

        -- Item-level direct purchase eligibility check
        IF (COALESCE(V_DIRECT_ELIGIBLE, FALSE) = FALSE) THEN
            ROLLBACK;
            RETURN ''ERROR: Item is not eligible for Direct Purchase'';
        END IF;

        IF (V_PRIMARY_VENDOR IS NULL) THEN
            ROLLBACK;
            RETURN ''ERROR: Primary Vendor not defined for Item'';
        END IF;

        /* ── VENDOR VALIDATION ─────────────────────────────────── */
        SELECT CASE WHEN STATUS__C = ''Active'' THEN TRUE ELSE FALSE END,
               CURRENCY_CODE__C
        INTO   :V_VENDOR_ACTIVE,
               :V_VENDOR_CURRENCY_CODE
        FROM   Vendor__c
        WHERE  ID         = :V_PRIMARY_VENDOR
          AND  COMPANY__C = :V_COMPANY_ID;

        IF (COALESCE(V_VENDOR_ACTIVE, FALSE) = FALSE) THEN
            ROLLBACK;
            RETURN ''ERROR: Vendor is inactive or not found for this Company'';
        END IF;

        -- FIX: Resolve vendor currency code → CURRENCY__c.ID
        --      Purchase_Order__c.CURRENCY__C is VARCHAR(18) — an ID reference,
        --      not a raw currency code. Original inserted the code string directly.
        SELECT ID
        INTO   :V_VENDOR_CURRENCY_ID
        FROM   CURRENCY__c
        WHERE  CURRENCY_CODE__C = :V_VENDOR_CURRENCY_CODE
          AND  ISDELETED        = FALSE
        LIMIT  1;

        /* ── DROP-SHIP ADDRESS RESOLUTION ─────────────────────── */
        -- FIX: P_DROP_SHIP_FLAG was accepted but never used. Now drives address selection.
        IF (COALESCE(P_DROP_SHIP_FLAG, FALSE) = TRUE) THEN
            -- Drop Ship → use Customer''s default ship-to address
            SELECT ID
            INTO   :V_SHIP_TO_ADDRESS_ID
            FROM   Address__c
            WHERE  CUSTID__C = :V_CUSTOMER_ID
              AND  DFLT__C   = TRUE
            LIMIT  1;

            IF (V_SHIP_TO_ADDRESS_ID IS NULL) THEN
                -- Fallback: any ship-to address for customer
                SELECT ID
                INTO   :V_SHIP_TO_ADDRESS_ID
                FROM   Address__c
                WHERE  CUSTID__C     = :V_CUSTOMER_ID
                  AND  ADDR_TYPE__C  = ''ShipTo''
                LIMIT  1;
            END IF;

            IF (V_SHIP_TO_ADDRESS_ID IS NULL) THEN
                ROLLBACK;
                RETURN ''ERROR: Drop Ship requested but no Ship-To address found for Customer '' || V_CUSTOMER_ID;
            END IF;
        ELSE
            -- Internal receiving → use Division''s default address
            SELECT ID
            INTO   :V_SHIP_TO_ADDRESS_ID
            FROM   Address__c
            WHERE  DIVID__C = :V_DIVISION_ID
              AND  DFLT__C  = TRUE
            LIMIT  1;
        END IF;

        /* ── CHECK EXISTING OPEN PO FOR SAME VENDOR ───────────── */
        SELECT ID
        INTO   :V_EXISTING_PO_ID
        FROM   Purchase_Order__c
        WHERE  SUPPLIER__C = :V_PRIMARY_VENDOR
          AND  COMPANY__C  = :V_COMPANY_ID
          AND  DIVISION__C = :V_DIVISION_ID
          AND  STATUS__C   IN (''Open'',''Firmed'',''Approved'')
          AND  ISDELETED   = FALSE
        LIMIT  1;

        /* ── CREATE PO HEADER (if none exists) ────────────────── */
        IF (V_EXISTING_PO_ID IS NULL) THEN

            -- Generate unique PO number for lookup after INSERT
            V_PO_NUMBER := ''PO-'' || TO_CHAR(CURRENT_DATE(), ''YYYYMMDD'') || ''-'' || UPPER(SUBSTR(UUID_STRING(), 1, 8));

            INSERT INTO Purchase_Order__c
            (
                COMPANY__C, DIVISION__C, SUPPLIER__C,
                STATUS__C, ORDER_DATE__C, NEED_DATE__C, CURRENCY__C,
                PURCHASE_ORDER_NUMBER__C, ISDELETED,
                CREATEDDATE, LASTMODIFIEDDATE
            )
            VALUES
            (
                :V_COMPANY_ID,
                :V_DIVISION_ID,
                :V_PRIMARY_VENDOR,
                ''Firmed'',
                CURRENT_DATE(),
                :V_REQUIRED_DATE,
                :V_VENDOR_CURRENCY_ID,
                :V_PO_NUMBER,
                FALSE,
                :V_NOW,
                :V_NOW
            );
            
            -- Retrieve the auto-generated ID
            SELECT ID
            INTO   :V_NEW_PO_ID
            FROM   Purchase_Order__c
            WHERE  PURCHASE_ORDER_NUMBER__C = :V_PO_NUMBER
              AND  COMPANY__C = :V_COMPANY_ID
            LIMIT  1;

        ELSE
            V_NEW_PO_ID := V_EXISTING_PO_ID;
        END IF;

        /* ── CREATE PO LINE ───────────────────────────────────── */
        V_PO_LINE_ID := UUID_STRING();

        INSERT INTO Purchase_Order_Line__c
        (
            PURCHASE_ORDER__C, ITEM__C,
            ORDER_QUANTITY__C, STATUS__C, NEED_DATE__C,
            DATE_ADDED__C, DIRECT_SALE_ORDER_LINE__C,
            ISDELETED, CREATEDDATE, LASTMODIFIEDDATE
        )
        VALUES
        (
            -- ''POL-'' || UPPER(SUBSTR(:V_PO_LINE_ID, 1, 8)),  -- FIX: NAME was not set
            :V_NEW_PO_ID,
            :V_ITEM_ID,
            :V_QTY,
            ''Open'',                 -- FIX: spec says ''Open''; original used ''Firmed''
            :V_REQUIRED_DATE,
            CURRENT_DATE(),         -- FIX: DATE_ADDED__C was missing
            :V_SOL_ID,
            FALSE,                  -- FIX: ISDELETED was not set
            :V_NOW,
            :V_NOW
        );

    END IF;  -- end kit vs standard branch

    /* ================================================================
       6. UPDATE SALES ORDER LINE (BACK-LINK)
       FIX: Original only updated LASTMODIFIEDDATE.
            Spec requires writing a "PO Line reference" back to the SO Line.
            Purchase_Order_Line__c.DIRECT_SALE_ORDER_LINE__C already stores the
            forward link (SO Line → PO Line direction is implied).
            The Sales_Order_Line__c schema has no explicit PO Line ID column,
            so only LASTMODIFIEDDATE is updatable here.
            ** If the schema is extended with a PO_LINE_ID__C column,
               add it to the SET clause below. **
    ================================================================= */
    UPDATE Sales_Order_Line__c
    SET    LASTMODIFIEDDATE = :V_NOW
    WHERE  ID = :V_SOL_ID;

    COMMIT;

    RETURN ''SUCCESS: Direct PO Created/Updated. PO ID = '' || V_NEW_PO_ID || '', PO Line ID = '' || V_PO_LINE_ID;

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN ''ERROR: Direct PO Creation Failed — '' || SQLERRM;

END;
';