CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.WORK_ORDER_ISSUE("P_WORK_ORDER_IDENTIFIER" VARCHAR, "P_TRANSACTION_DATE" DATE, "P_LINES_JSON" VARCHAR, "P_ALLOW_OVER_ISSUE" BOOLEAN DEFAULT FALSE, "P_ALLOW_ISSUE_WITHOUT_PICKLIST" BOOLEAN DEFAULT FALSE)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

    /* ── Work Order ─────────────────────────────────── */
    V_WO_ID                 VARCHAR;
    V_WO_NAME               VARCHAR;
    V_WO_TYPE               VARCHAR;
    V_WO_STATUS             VARCHAR;
    V_WO_CLOSED             BOOLEAN;
    V_WO_PROJECT_ID         VARCHAR;
    V_WO_DIVISION_ID        VARCHAR;
    V_WO_INV_ITEM_ID        VARCHAR;
    V_SITE_ID               VARCHAR;
    V_COMPANY_ID            VARCHAR;

    /* ── Ledger ─────────────────────────────────────── */
    V_DEBIT_ACCOUNT         VARCHAR;
    V_CREDIT_ACCOUNT        VARCHAR;

    /* ── GL Period ──────────────────────────────────── */
    V_GL_PERIOD_ID          VARCHAR;
    V_GL_YEAR_ID            VARCHAR;

    /* ── Processing ─────────────────────────────────── */
    V_LINE_COUNT            NUMBER;
    V_ERROR_LIST            VARCHAR := '''';
    V_NOW                   TIMESTAMP_NTZ;
    V_BATCH_KEY             VARCHAR;

    /* ── Helper / response ──────────────────────────── */
    V_RESPONSE_JSON         VARCHAR;
    V_PARSED_JSON           VARIANT;
    V_STATUS                VARCHAR;
    V_MESSAGE               VARCHAR;

    /* ── Cost method ─────────────────────────────────── */
    V_COST_METHOD           VARCHAR;

    /* ── Result summary ─────────────────────────────── */
    V_TOTAL_EXTENDED_COST   NUMBER(18,2);
    V_COMPONENTS_ISSUED     NUMBER;

BEGIN

    V_NOW       := CURRENT_TIMESTAMP()::TIMESTAMP_NTZ;
    V_BATCH_KEY := TO_CHAR(:V_NOW, ''HH24MISSFF3'');

    /* ════════════════════════════════════════════════════════════
       STEP 1 : VALIDATE WORK ORDER
    ════════════════════════════════════════════════════════════ */

    CALL GET_WORK_ORDER_DETAILS(:P_WORK_ORDER_IDENTIFIER) INTO :V_RESPONSE_JSON;

    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS      := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE     := V_PARSED_JSON:"message"::VARCHAR;

    IF (V_STATUS = ''SUCCESS'') THEN
        V_WO_ID          := V_PARSED_JSON[''data''][''work_order_id'']::VARCHAR;
        V_WO_NAME        := V_PARSED_JSON[''data''][''work_order_name'']::VARCHAR;
        V_WO_TYPE        := V_PARSED_JSON[''data''][''work_order_type'']::VARCHAR;
        V_WO_STATUS      := V_PARSED_JSON[''data''][''status'']::VARCHAR;
        V_WO_CLOSED      := V_PARSED_JSON[''data''][''wo_closed'']::BOOLEAN;
        V_WO_PROJECT_ID  := V_PARSED_JSON[''data''][''project_id__c'']::VARCHAR;
        V_WO_DIVISION_ID := V_PARSED_JSON[''data''][''division_id'']::VARCHAR;
        V_WO_INV_ITEM_ID := V_PARSED_JSON[''data''][''inventory_item'']::VARCHAR;
        V_SITE_ID        := V_PARSED_JSON[''data''][''site_id'']::VARCHAR;
    ELSE
        RETURN COALESCE(V_MESSAGE, ''ERROR: Work Order does not exist'');
    END IF;

    IF (V_WO_STATUS IS NULL) THEN
        RETURN ''ERROR: Work Order not found or is deleted.'';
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

    /* ════════════════════════════════════════════════════════════
       STEP 2 : VALIDATE JSON INPUT
    ════════════════════════════════════════════════════════════ */

    IF (:P_LINES_JSON IS NULL OR TRIM(:P_LINES_JSON) = '''') THEN
        RETURN ''ERROR: P_LINES_JSON is required'';
    END IF;

    SELECT COUNT(*) INTO :V_LINE_COUNT
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON)));

    IF (:V_LINE_COUNT IS NULL OR :V_LINE_COUNT = 0) THEN
        RETURN ''ERROR: Invalid JSON or no issue lines provided'';
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 3 : LABOR-ONLY CHECK
    ════════════════════════════════════════════════════════════ */

    IF (V_WO_TYPE = ''Labor-Only'') THEN
        RETURN ''SUCCESS: Labor-Only WO — no material issue. No records created.'';
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 4 : RESOLVE COMPANY FROM DIVISION
    ════════════════════════════════════════════════════════════ */

    SELECT COMPANY_ID__C, COST_METHOD__C
    INTO :V_COMPANY_ID, :V_COST_METHOD
    FROM DIVISION__C
    WHERE ID = :V_WO_DIVISION_ID;

    IF (:V_COMPANY_ID IS NULL) THEN
        RETURN ''ERROR: Company not found for division '' || :V_WO_DIVISION_ID;
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 5 : VALIDATE LEDGER MAPPING (WOISS)
    ════════════════════════════════════════════════════════════ */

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

    /* ════════════════════════════════════════════════════════════
       STEP 6 : VALIDATE GL PERIOD
    ════════════════════════════════════════════════════════════ */

    SELECT GP.ID, GP.FISCAL_YEAR__C
    INTO :V_GL_PERIOD_ID, :V_GL_YEAR_ID
    FROM GL_PERIOD__C GP
    WHERE :P_TRANSACTION_DATE BETWEEN GP.PERIOD_START_DATE__C AND GP.PERIOD_END_DATE__C
    LIMIT 1;

    IF (V_GL_PERIOD_ID IS NULL OR V_GL_YEAR_ID IS NULL) THEN
        RETURN ''ERROR: GL Period not found for date "'' || :P_TRANSACTION_DATE || ''".'';
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 7 : BATCH VALIDATE ALL LINES
       ────────────────────────────────────────────────────────
       Every rule that would have been a scalar IF/RETURN in the
       old procedure is now a UNION ALL leg that contributes an
       error string when the predicate is TRUE.  The caller sees
       every problem in a single round-trip.
    ════════════════════════════════════════════════════════════ */

    SELECT LISTAGG(ERR, '' | '') WITHIN GROUP (ORDER BY ERR)
    INTO :V_ERROR_LIST
    FROM (

        /* ── 7a  Duplicate component_id within the JSON array ─── */
        SELECT ''['' || cid || ''] appears '' || cnt || '' times in JSON'' AS ERR
        FROM (
            SELECT f.value:component_id::VARCHAR AS cid, COUNT(*) AS cnt
            FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
            GROUP BY 1
            HAVING COUNT(*) > 1
        )

        UNION ALL

        /* ── 7b  Component not found for this Work Order ──────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] Component not found for this WO'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        WHERE NOT EXISTS (
            SELECT 1 FROM WORK_ORDER_COMPONENTS__C woc
            WHERE (woc.ID = f.value:component_id::VARCHAR
                   OR woc.NAME = f.value:component_id::VARCHAR)
              AND woc.WORK_ORDERID__C = :V_WO_ID
              AND woc.ISDELETED = FALSE
        )

        UNION ALL

        /* ── 7c  issue_qty must be > 0 ────────────────────────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] issue_qty must be > 0'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        WHERE COALESCE(f.value:issue_qty::NUMBER, 0) <= 0

        UNION ALL

        /* ── 7d  issue_qty exceeds remaining (no over-issue) ──── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] issue_qty (''
            || f.value:issue_qty::NUMBER || '') exceeds remaining (''
            || woc.QUANTITY_REMAINING__C || '')'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
          AND woc.ISDELETED = FALSE
          AND :P_ALLOW_OVER_ISSUE = FALSE
          AND f.value:issue_qty::NUMBER(16,6) > woc.QUANTITY_REMAINING__C

        UNION ALL

        /* ── 7e  Item not found, inactive, or deleted ─────────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] Item not found or inactive'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        LEFT JOIN ITEM__C itm_e
          ON itm_e.ID           = woc.INVENTORY_ITEMID__C
         AND itm_e.IS_ACTIVE__C = TRUE
         AND itm_e.ISDELETED    = FALSE
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
          AND woc.ISDELETED = FALSE
          AND itm_e.ID IS NULL

        UNION ALL

        /* ── 7f  location_name is required ────────────────────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] location_name is required'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        WHERE NULLIF(TRIM(f.value:location_name::VARCHAR), '''') IS NULL

        UNION ALL

        /* ── 7g  Location not found for division ──────────────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] location "''
            || f.value:location_name::VARCHAR || ''" not found'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        WHERE NULLIF(TRIM(f.value:location_name::VARCHAR), '''') IS NOT NULL
          AND NOT EXISTS (
              SELECT 1 FROM LOCATION__C
              WHERE UPPER(TRIM(NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
                AND DIVISION_ID__C = :V_WO_DIVISION_ID
                AND ISDELETED = FALSE
                AND IS_ACTIVE__C = TRUE
          )

        UNION ALL

        /* ── 7h  Lot required for lot-controlled item ─────────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] lot_no required (lot-controlled)'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
          AND itm.LOT_CONTROLLED__C = TRUE
          AND NULLIF(TRIM(f.value:lot_no::VARCHAR), '''') IS NULL

        UNION ALL

        /* ── 7i  Serial list required for serial-controlled ───── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] serial_list required (serial-controlled)'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
          AND itm.SERIAL_CONTROLLED__C = TRUE
          AND NULLIF(TRIM(f.value:serial_list::VARCHAR), '''') IS NULL

        UNION ALL

        /* ── 7j  Serial count != issue_qty ────────────────────── */
        SELECT ''['' || src.cid || ''] Serial count ('' || src.scnt
            || '') != issue_qty ('' || src.iqty || '')'' AS ERR
        FROM (
            SELECT f.value:component_id::VARCHAR   AS cid,
                   f.value:issue_qty::NUMBER        AS iqty,
                   COUNT(DISTINCT TRIM(s.VALUE))    AS scnt
            FROM WORK_ORDER_COMPONENTS__C woc
            JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
              ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
            JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
            , TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
            WHERE woc.WORK_ORDERID__C = :V_WO_ID
              AND itm.SERIAL_CONTROLLED__C = TRUE
              AND NULLIF(TRIM(f.value:serial_list::VARCHAR), '''') IS NOT NULL
            GROUP BY 1, 2
        ) src
        WHERE src.scnt <> src.iqty

        UNION ALL

        /* ── 7k  Duplicate serials within a single line ───────── */
        SELECT ''['' || src.cid || ''] Duplicate serials in line'' AS ERR
        FROM (
            SELECT f.value:component_id::VARCHAR AS cid,
                   COUNT(*)                      AS total_cnt,
                   COUNT(DISTINCT TRIM(s.VALUE)) AS dist_cnt
            FROM WORK_ORDER_COMPONENTS__C woc
            JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
              ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
            JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
            , TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
            WHERE woc.WORK_ORDERID__C = :V_WO_ID
              AND itm.SERIAL_CONTROLLED__C = TRUE
              AND NULLIF(TRIM(f.value:serial_list::VARCHAR), '''') IS NOT NULL
            GROUP BY 1
        ) src
        WHERE src.total_cnt <> src.dist_cnt

        UNION ALL

        /* ── 7l  Duplicate serials ACROSS lines ───────────────── */
        SELECT ''[Serial "'' || src.sn || ''"] used in multiple lines'' AS ERR
        FROM (
            SELECT TRIM(s.VALUE) AS sn, COUNT(DISTINCT f.INDEX) AS line_cnt
            FROM WORK_ORDER_COMPONENTS__C woc
            JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
              ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
            JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
            , TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
            WHERE woc.WORK_ORDERID__C = :V_WO_ID
              AND itm.SERIAL_CONTROLLED__C = TRUE
              AND NULLIF(TRIM(f.value:serial_list::VARCHAR), '''') IS NOT NULL
            GROUP BY 1
            HAVING COUNT(DISTINCT f.INDEX) > 1
        ) src

        UNION ALL

        /* ── 7m  Inventory not found — non-serial path ────────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] Inventory not found at location'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
        JOIN LOCATION__C loc
          ON UPPER(TRIM(loc.NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
         AND loc.DIVISION_ID__C = :V_WO_DIVISION_ID
         AND loc.ISDELETED = FALSE
         AND loc.IS_ACTIVE__C = TRUE
        LEFT JOIN INVENTORY_ITEM_BY_LOCATION__C ibl_m
          ON ibl_m.ITEM_NO__C   = woc.INVENTORY_ITEMID__C
         AND ibl_m.LOCATION__C  = loc.ID
         AND ibl_m.ISDELETED    = FALSE
         AND ibl_m.SERIAL_NO__C IS NULL
         AND (itm.LOT_CONTROLLED__C = FALSE
              OR ibl_m.LOT_NO__C = f.value:lot_no::VARCHAR)
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
          AND woc.ISDELETED = FALSE
          AND itm.SERIAL_CONTROLLED__C = FALSE
          AND ibl_m.ITEM_NO__C IS NULL

        UNION ALL

        /* ── 7n  Insufficient inventory — non-serial path ─────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] Insufficient inventory (avail=''
            || inv.avail_qty || '' req='' || f.value:issue_qty::NUMBER || '')'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
        JOIN LOCATION__C loc
          ON UPPER(TRIM(loc.NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
         AND loc.DIVISION_ID__C = :V_WO_DIVISION_ID
         AND loc.ISDELETED = FALSE
         AND loc.IS_ACTIVE__C = TRUE
        JOIN (
            SELECT ITEM_NO__C, LOCATION__C, LOT_NO__C,
                   SUM(QUANTITY__C) AS avail_qty
            FROM INVENTORY_ITEM_BY_LOCATION__C
            WHERE ISDELETED = FALSE AND SERIAL_NO__C IS NULL
            GROUP BY 1, 2, 3
        ) inv
          ON inv.ITEM_NO__C  = woc.INVENTORY_ITEMID__C
         AND inv.LOCATION__C = loc.ID
         AND (itm.LOT_CONTROLLED__C = FALSE
              OR inv.LOT_NO__C = f.value:lot_no::VARCHAR)
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
          AND woc.ISDELETED = FALSE
          AND itm.SERIAL_CONTROLLED__C = FALSE
          AND :P_ALLOW_OVER_ISSUE = FALSE
          AND inv.avail_qty < f.value:issue_qty::NUMBER(16,6)

        UNION ALL

        /* ── 7o  Lot expired — non-serial, lot-controlled ─────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] Lot "''
            || f.value:lot_no::VARCHAR || ''" expired'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
        JOIN LOCATION__C loc
          ON UPPER(TRIM(loc.NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
         AND loc.DIVISION_ID__C = :V_WO_DIVISION_ID
         AND loc.ISDELETED = FALSE
         AND loc.IS_ACTIVE__C = TRUE
        JOIN INVENTORY_ITEM_BY_LOCATION__C ibl
          ON ibl.ITEM_NO__C  = woc.INVENTORY_ITEMID__C
         AND ibl.LOCATION__C = loc.ID
         AND ibl.LOT_NO__C   = f.value:lot_no::VARCHAR
         AND ibl.ISDELETED   = FALSE
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
          AND itm.LOT_CONTROLLED__C = TRUE
          AND itm.SERIAL_CONTROLLED__C = FALSE
          AND ibl.LOT_EXPIRATION_DATE__C IS NOT NULL
          AND ibl.LOT_EXPIRATION_DATE__C < :V_NOW

        UNION ALL

        /* ── 7p  Serial not found in inventory ────────────────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] Serial "''
            || TRIM(s.VALUE) || ''" not in inventory'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
        JOIN LOCATION__C loc
          ON UPPER(TRIM(loc.NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
         AND loc.DIVISION_ID__C = :V_WO_DIVISION_ID
         AND loc.ISDELETED = FALSE
         AND loc.IS_ACTIVE__C = TRUE
        , TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
          AND itm.SERIAL_CONTROLLED__C = TRUE
          AND NULLIF(TRIM(f.value:serial_list::VARCHAR), '''') IS NOT NULL
          AND NOT EXISTS (
              SELECT 1 FROM INVENTORY_ITEM_BY_LOCATION__C ibl_p
              WHERE ibl_p.ITEM_NO__C   = woc.INVENTORY_ITEMID__C
                AND ibl_p.LOCATION__C  = loc.ID
                AND ibl_p.SERIAL_NO__C = TRIM(s.VALUE)
                AND ibl_p.QUANTITY__C  > 0
                AND ibl_p.ISDELETED    = FALSE
                AND (itm.LOT_CONTROLLED__C = FALSE
                     OR ibl_p.LOT_NO__C = f.value:lot_no::VARCHAR)
          )

        UNION ALL

        /* ── 7q  Serial lot expired ───────────────────────────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] Lot expired for serial "''
            || TRIM(s.VALUE) || ''"'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
        JOIN LOCATION__C loc
          ON UPPER(TRIM(loc.NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
         AND loc.DIVISION_ID__C = :V_WO_DIVISION_ID
         AND loc.ISDELETED = FALSE
         AND loc.IS_ACTIVE__C = TRUE
        , TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
          AND itm.SERIAL_CONTROLLED__C = TRUE
          AND itm.LOT_CONTROLLED__C    = TRUE
          AND EXISTS (
              SELECT 1 FROM INVENTORY_ITEM_BY_LOCATION__C ibl
              WHERE ibl.ITEM_NO__C   = woc.INVENTORY_ITEMID__C
                AND ibl.LOCATION__C  = loc.ID
                AND ibl.SERIAL_NO__C = TRIM(s.VALUE)
                AND ibl.ISDELETED    = FALSE
                AND ibl.LOT_EXPIRATION_DATE__C IS NOT NULL
                AND ibl.LOT_EXPIRATION_DATE__C < :V_NOW
          )

        UNION ALL

        /* ── 7r  Duplicate issue (idempotency guard) ──────────── */
        SELECT ''['' || f.value:component_id::VARCHAR || ''] Duplicate issue detected'' AS ERR
        FROM WORK_ORDER_COMPONENTS__C woc
        JOIN TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
        JOIN WORK_ORDER_ISSUE__C wi
          ON wi.WORK_ORDER_ID__C     = :V_WO_ID
         AND wi.COMPONENT_ITEM_ID__C = woc.INVENTORY_ITEMID__C
         AND wi.ISSUED_QUANTITY__C   = f.value:issue_qty::NUMBER(16,6)
         AND wi.TRANSACTION_DATE__C  = :P_TRANSACTION_DATE
         AND wi.IS_DELETED__C        = FALSE
        WHERE woc.WORK_ORDERID__C = :V_WO_ID
    );

    IF (:V_ERROR_LIST <> '''') THEN
        RETURN ''ERROR: '' || :V_ERROR_LIST;
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 8 : BEGIN TRANSACTION
    ════════════════════════════════════════════════════════════ */
    BEGIN TRANSACTION;

    /* ════════════════════════════════════════════════════════════
       STEP 9 : INSERT COMPONENT DETAILS — NON-SERIAL PATH
       ────────────────────────────────────────────────────────
       One detail row per JSON line where the item is NOT serial-
       controlled.  UNIQ_ID__C = deterministic batch key so we can
       join back for the Issue header FK.
    ════════════════════════════════════════════════════════════ */

    INSERT INTO WORK_ORDER_COMPONENT_DETAIL__C (
        ISDELETED, NAME, CREATEDDATE, CREATEDBYID,
        LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
        WORK_ORDER_ID__C, COMPONENT_ITEM_ID__C, ISSUED_QUANTITY__C,
        SITE_ID__C, LOCATION_ID__C, LOT_NO__C, SERIAL_NUMBER__C,
        PROJECT_ID__C, DIVISION_ID__C,
        UNIT_MATERIAL_COST__C, UNIT_LABOR_COST__C, UNIT_OVERHEAD_COST__C,
        TOTAL_COMPONENT_COST__C, SEQUENCE_NO__C,
        CREATED_BY__C, CREATED_DATE__C, LAST_MODIFIED_DATE__C, UNIQ_ID__C,
        TRANSACTION_DATE__C, ISSUE_TYPE__C, ISSUED_BY__C, WORK_ORDER_OPERATION_ID__C
    )
    SELECT
        FALSE,
        ''WOD-'' || :V_WO_NAME || ''-'' || (NVL(base_seq.MAX_SEQ, 0)
            + ROW_NUMBER() OVER (PARTITION BY woc.INVENTORY_ITEMID__C ORDER BY f.INDEX)),
        :V_NOW, CURRENT_USER(),
        :V_NOW, CURRENT_USER(), :V_NOW,
        :V_WO_ID,
        woc.INVENTORY_ITEMID__C,
        f.value:issue_qty::NUMBER(16,6),
        :V_SITE_ID,
        ibl.ID,                                           -- inventory record ID
        f.value:lot_no::VARCHAR,
        NULL,                                              -- no serial
        :V_WO_PROJECT_ID,
        :V_WO_DIVISION_ID,
        COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0),
        COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0),
        COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0),
        (  COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0)
        ) * f.value:issue_qty::NUMBER(16,6),
        NVL(base_seq.MAX_SEQ, 0)
            + ROW_NUMBER() OVER (PARTITION BY woc.INVENTORY_ITEMID__C ORDER BY f.INDEX),
        CURRENT_USER(),
        :V_NOW,
        :V_NOW,
        ''ISS-'' || f.INDEX::VARCHAR || ''-'' || :V_BATCH_KEY,
        :P_TRANSACTION_DATE,
        ''Manual'',
        CURRENT_USER(),
        NULL
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_COMPONENTS__C woc
      ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
     AND woc.WORK_ORDERID__C = :V_WO_ID
     AND woc.ISDELETED = FALSE
    JOIN ITEM__C itm
      ON itm.ID = woc.INVENTORY_ITEMID__C
    JOIN LOCATION__C loc
      ON UPPER(TRIM(loc.NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
     AND loc.DIVISION_ID__C = :V_WO_DIVISION_ID
     AND loc.ISDELETED = FALSE
     AND loc.IS_ACTIVE__C = TRUE
    JOIN INVENTORY_ITEM_BY_LOCATION__C ibl
      ON ibl.ITEM_NO__C  = woc.INVENTORY_ITEMID__C
     AND ibl.LOCATION__C = loc.ID
     AND ibl.ISDELETED   = FALSE
     AND ibl.SERIAL_NO__C IS NULL
     AND (itm.LOT_CONTROLLED__C = FALSE
          OR ibl.LOT_NO__C = f.value:lot_no::VARCHAR)
    LEFT JOIN (
        SELECT COMPONENT_ITEM_ID__C,
               NVL(MAX(SEQUENCE_NO__C), 0) AS MAX_SEQ
        FROM WORK_ORDER_COMPONENT_DETAIL__C
        WHERE WORK_ORDER_ID__C = :V_WO_ID
        GROUP BY COMPONENT_ITEM_ID__C
    ) base_seq
      ON base_seq.COMPONENT_ITEM_ID__C = woc.INVENTORY_ITEMID__C
    WHERE itm.SERIAL_CONTROLLED__C = FALSE
    QUALIFY ROW_NUMBER() OVER (PARTITION BY f.INDEX ORDER BY ibl.ID) = 1;

    /* ════════════════════════════════════════════════════════════
       STEP 10 : INSERT COMPONENT DETAILS — SERIAL PATH
       ────────────────────────────────────────────────────────
       One detail row per SERIAL NUMBER.  Qty is always 1.
       Only the first serial per JSON line gets the UNIQ_ID__C
       tag (used to link back for the Issue header FK).
    ════════════════════════════════════════════════════════════ */

    INSERT INTO WORK_ORDER_COMPONENT_DETAIL__C (
        ISDELETED, NAME, CREATEDDATE, CREATEDBYID,
        LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
        WORK_ORDER_ID__C, COMPONENT_ITEM_ID__C, ISSUED_QUANTITY__C,
        SITE_ID__C, LOCATION_ID__C, LOT_NO__C, SERIAL_NUMBER__C,
        PROJECT_ID__C, DIVISION_ID__C,
        UNIT_MATERIAL_COST__C, UNIT_LABOR_COST__C, UNIT_OVERHEAD_COST__C,
        TOTAL_COMPONENT_COST__C, SEQUENCE_NO__C,
        CREATED_BY__C, CREATED_DATE__C, LAST_MODIFIED_DATE__C, UNIQ_ID__C,
        TRANSACTION_DATE__C, ISSUE_TYPE__C, ISSUED_BY__C, WORK_ORDER_OPERATION_ID__C
    )
    SELECT
        FALSE,
        ''WOD-'' || :V_WO_NAME || ''-'' || (NVL(base_seq.MAX_SEQ, 0)
            + ROW_NUMBER() OVER (PARTITION BY woc.INVENTORY_ITEMID__C
                                 ORDER BY f.INDEX, s.SEQ)),
        :V_NOW, CURRENT_USER(),
        :V_NOW, CURRENT_USER(), :V_NOW,
        :V_WO_ID,
        woc.INVENTORY_ITEMID__C,
        1,                                                 -- one unit per serial
        :V_SITE_ID,
        ibl.ID,                                            -- inventory record for this serial
        f.value:lot_no::VARCHAR,
        TRIM(s.VALUE),                                     -- serial number
        :V_WO_PROJECT_ID,
        :V_WO_DIVISION_ID,
        COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0),
        COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0),
        COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0),
        (  COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0)
        ) * 1,
        NVL(base_seq.MAX_SEQ, 0)
            + ROW_NUMBER() OVER (PARTITION BY woc.INVENTORY_ITEMID__C
                                 ORDER BY f.INDEX, s.SEQ),
        CURRENT_USER(),
        :V_NOW,
        :V_NOW,
        CASE WHEN ROW_NUMBER() OVER (PARTITION BY f.INDEX ORDER BY s.SEQ) = 1
             THEN ''ISS-'' || f.INDEX::VARCHAR || ''-'' || :V_BATCH_KEY
             ELSE ''''
        END,
        :P_TRANSACTION_DATE,
        ''Manual'',
        CURRENT_USER(),
        NULL
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_COMPONENTS__C woc
      ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
     AND woc.WORK_ORDERID__C = :V_WO_ID
     AND woc.ISDELETED = FALSE
    JOIN ITEM__C itm
      ON itm.ID = woc.INVENTORY_ITEMID__C
    JOIN LOCATION__C loc
      ON UPPER(TRIM(loc.NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
     AND loc.DIVISION_ID__C = :V_WO_DIVISION_ID
     AND loc.ISDELETED = FALSE
     AND loc.IS_ACTIVE__C = TRUE
    LEFT JOIN (
        SELECT COMPONENT_ITEM_ID__C,
               NVL(MAX(SEQUENCE_NO__C), 0) AS MAX_SEQ
        FROM WORK_ORDER_COMPONENT_DETAIL__C
        WHERE WORK_ORDER_ID__C = :V_WO_ID
        GROUP BY COMPONENT_ITEM_ID__C
    ) base_seq
      ON base_seq.COMPONENT_ITEM_ID__C = woc.INVENTORY_ITEMID__C
    , TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
    , INVENTORY_ITEM_BY_LOCATION__C ibl
    WHERE ibl.ITEM_NO__C   = woc.INVENTORY_ITEMID__C
      AND ibl.LOCATION__C  = loc.ID
      AND ibl.SERIAL_NO__C = TRIM(s.VALUE)
      AND ibl.ISDELETED    = FALSE
      AND (itm.LOT_CONTROLLED__C = FALSE
           OR ibl.LOT_NO__C = f.value:lot_no::VARCHAR)
      AND itm.SERIAL_CONTROLLED__C = TRUE;

    /* ════════════════════════════════════════════════════════════
       STEP 11 : UPDATE INVENTORY — NON-SERIAL (decrease qty)
    ════════════════════════════════════════════════════════════ */

    UPDATE INVENTORY_ITEM_BY_LOCATION__C tgt
    SET QUANTITY__C       = tgt.QUANTITY__C - src.ISSUE_QTY,
        LASTMODIFIEDDATE  = :V_NOW,
        LASTMODIFIEDBYID  = CURRENT_USER()
    FROM (
        SELECT inv.ID AS INV_ID, f.value:issue_qty::NUMBER(16,6) AS ISSUE_QTY,
               ROW_NUMBER() OVER (PARTITION BY f.INDEX ORDER BY inv.ID) AS RN
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_COMPONENTS__C woc
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
         AND woc.WORK_ORDERID__C = :V_WO_ID
        JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
        JOIN LOCATION__C loc
          ON UPPER(TRIM(loc.NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
         AND loc.DIVISION_ID__C = :V_WO_DIVISION_ID
         AND loc.ISDELETED = FALSE
         AND loc.IS_ACTIVE__C = TRUE
        JOIN INVENTORY_ITEM_BY_LOCATION__C inv
          ON inv.ITEM_NO__C  = woc.INVENTORY_ITEMID__C
         AND inv.LOCATION__C = loc.ID
         AND inv.ISDELETED   = FALSE
         AND inv.SERIAL_NO__C IS NULL
         AND (itm.LOT_CONTROLLED__C = FALSE
              OR inv.LOT_NO__C = f.value:lot_no::VARCHAR)
        WHERE itm.SERIAL_CONTROLLED__C = FALSE
    ) src
    WHERE tgt.ID = src.INV_ID
      AND src.RN = 1;

    /* ════════════════════════════════════════════════════════════
       STEP 12 : UPDATE INVENTORY — SERIAL (qty-1, status=Issued)
    ════════════════════════════════════════════════════════════ */

    UPDATE INVENTORY_ITEM_BY_LOCATION__C tgt
    SET QUANTITY__C       = tgt.QUANTITY__C - 1,
        SERIAL_STATUS__C  = ''Issued'',
        LASTMODIFIEDDATE  = :V_NOW,
        LASTMODIFIEDBYID  = CURRENT_USER()
    FROM (
        SELECT ibl.ID AS INV_ID
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_COMPONENTS__C woc
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
         AND woc.WORK_ORDERID__C = :V_WO_ID
        JOIN ITEM__C itm ON itm.ID = woc.INVENTORY_ITEMID__C
        JOIN LOCATION__C loc
          ON UPPER(TRIM(loc.NAME)) = UPPER(TRIM(f.value:location_name::VARCHAR))
         AND loc.DIVISION_ID__C = :V_WO_DIVISION_ID
         AND loc.ISDELETED = FALSE
         AND loc.IS_ACTIVE__C = TRUE
        , TABLE(SPLIT_TO_TABLE(f.value:serial_list::VARCHAR, '','')) s
        , INVENTORY_ITEM_BY_LOCATION__C ibl
        WHERE ibl.ITEM_NO__C   = woc.INVENTORY_ITEMID__C
          AND ibl.LOCATION__C  = loc.ID
          AND ibl.SERIAL_NO__C = TRIM(s.VALUE)
          AND ibl.ISDELETED    = FALSE
          AND (itm.LOT_CONTROLLED__C = FALSE
               OR ibl.LOT_NO__C = f.value:lot_no::VARCHAR)
          AND itm.SERIAL_CONTROLLED__C = TRUE
    ) src
    WHERE tgt.ID = src.INV_ID;

    /* ════════════════════════════════════════════════════════════
       STEP 13 : MERGE ITEM_PROJECT (decrement on-hand)
       ────────────────────────────────────────────────────────
       Issue removes material from inventory ⇒ negative delta.
       If no Item_Project row exists, create one with negative qty.
    ════════════════════════════════════════════════════════════ */

    MERGE INTO ITEM_PROJECT__C T
    USING (
        SELECT woc.INVENTORY_ITEMID__C AS ITEM_ID,
               :V_WO_PROJECT_ID        AS PROJECT_ID,
               SUM(f.value:issue_qty::NUMBER(16,6)) AS TOTAL_ISSUE_QTY,
               MAX(NVL(istd.STANDARD_TOTAL_COST__C, 0)) AS STD_COST
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_COMPONENTS__C woc
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
         AND woc.WORK_ORDERID__C = :V_WO_ID
        LEFT JOIN ITEM_STD__C istd
          ON istd.ITEM_ID__C = woc.INVENTORY_ITEMID__C
         AND istd.IS_ACTIVE__C = TRUE AND istd.ISDELETED = FALSE
        GROUP BY 1, 2
    ) S
    ON T.ITEM__C = S.ITEM_ID
       AND T.PROJECT__C = S.PROJECT_ID
       AND T.ISDELETED = FALSE
    WHEN MATCHED THEN
        UPDATE SET
            ONHAND_QUANTITY__C  = NVL(T.ONHAND_QUANTITY__C, 0) - S.TOTAL_ISSUE_QTY,
            TOTAL_COST_VALUE__C = CASE
                WHEN :V_COST_METHOD = ''Standard Cost''
                THEN GREATEST(NVL(T.TOTAL_COST_VALUE__C, 0) - (S.TOTAL_ISSUE_QTY * S.STD_COST), 0)
                ELSE GREATEST(NVL(T.TOTAL_COST_VALUE__C, 0) - (S.TOTAL_ISSUE_QTY * NVL(T.AVERAGE_COST__C, 0)), 0)
            END,
            AVERAGE_COST__C     = CASE
                WHEN :V_COST_METHOD = ''Standard Cost'' THEN T.AVERAGE_COST__C
                ELSE T.AVERAGE_COST__C  -- decrement at avg preserves avg
            END,
            LAST_COST_UPDATE__C = :V_NOW,
            LASTMODIFIEDDATE    = :V_NOW,
            LASTMODIFIEDBYID    = CURRENT_USER()
    WHEN NOT MATCHED THEN
        INSERT (
            ISDELETED, NAME,
            CREATEDDATE, CREATEDBYID,
            LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
            ITEM__C, PROJECT__C, ONHAND_QUANTITY__C,
            TOTAL_COST_VALUE__C, AVERAGE_COST__C, LAST_COST_UPDATE__C
        )
        VALUES (
            FALSE,
            ''IP-'' || S.ITEM_ID || ''-'' || S.PROJECT_ID,
            :V_NOW, CURRENT_USER(),
            :V_NOW, CURRENT_USER(), :V_NOW,
            S.ITEM_ID, S.PROJECT_ID, -1 * S.TOTAL_ISSUE_QTY,
            CASE WHEN :V_COST_METHOD = ''Standard Cost''
                 THEN -1 * S.TOTAL_ISSUE_QTY * S.STD_COST ELSE 0 END,
            CASE WHEN :V_COST_METHOD = ''Standard Cost''
                 THEN S.STD_COST ELSE 0 END,
            :V_NOW
        );

    /* ════════════════════════════════════════════════════════════
       STEP 14 : INSERT ISSUE HEADERS
       ────────────────────────────────────────────────────────
       One issue header per JSON line.  The FK to Component Detail
       is resolved via UNIQ_ID__C that we set in Steps 9/10.
    ════════════════════════════════════════════════════════════ */

    INSERT INTO WORK_ORDER_ISSUE__C (
        ISDELETED, NAME, CREATEDDATE, CREATEDBYID,
        LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
        WORK_ORDER_ID__C, COMPONENT_ITEM_ID__C, ISSUED_QUANTITY__C,
        TRANSACTION_DATE__C, SITE_ID__C, LOCATION_ID__C,
        LOT_NO__C, SERIAL_NUMBERS__C,
        PROJECT_ID__C, DIVISION_ID__C, CREATED_BY__C,
        DE_ALLOCATE__C, ALLOCATE__C, ALLOCATED_QUANTITY__C,
        CREATED_DATE__C, LAST_MODIFIED_DATE__C, IS_DELETED__C,
        WORK_ORDER_COMPONENT_DETAIL_ID__C,
        TRANSACTION_TYPE__C, UNIT_COST__C, TOTAL_COST__C
    )
    SELECT
        FALSE,
        ''WOI-'' || :V_WO_NAME || ''-'' || f.INDEX,
        :V_NOW, CURRENT_USER(),
        :V_NOW, CURRENT_USER(), :V_NOW,
        :V_WO_ID,
        woc.INVENTORY_ITEMID__C,
        f.value:issue_qty::NUMBER(16,6),
        :P_TRANSACTION_DATE,
        :V_SITE_ID,
        wocd.LOCATION_ID__C,                               -- inventory record ID
        f.value:lot_no::VARCHAR,
        f.value:serial_list::VARCHAR,
        :V_WO_PROJECT_ID,
        :V_WO_DIVISION_ID,
        CURRENT_USER(),
        FALSE,
        FALSE,
        woc.QUANTITY_ALLOCATED__C,
        :V_NOW,
        :V_NOW,
        FALSE,
        wocd.ID,                                            -- FK to first component detail
        ''Issue'',
        (  COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0)),
        (  COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0)
        ) * f.value:issue_qty::NUMBER(16,6)
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_COMPONENTS__C woc
      ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
     AND woc.WORK_ORDERID__C = :V_WO_ID
    JOIN WORK_ORDER_COMPONENT_DETAIL__C wocd
      ON wocd.UNIQ_ID__C = ''ISS-'' || f.INDEX::VARCHAR || ''-'' || :V_BATCH_KEY;

    /* ════════════════════════════════════════════════════════════
       STEP 15 : INSERT COST TRANSACTIONS
       ────────────────────────────────────────────────────────
       One cost row per JSON line.  Negative transaction quantity
       (material leaving inventory).
    ════════════════════════════════════════════════════════════ */

    INSERT INTO COST_TRANSACTIONS__C (
        ISDELETED, CREATEDDATE, CREATEDBYID,
        LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
        ACCOUNTING_DATE__C, DIVISION__C, ITEM_ID__C, PROJECT_ID__C,
        TRANSACTION_QUANTITY__C, UNIT_COST__C, EXTENDED_COST__C,
        QTY_IMPACT__C, CREDIT_ACCOUNT__C, DEBIT_ACCOUNT__C,
        TRANSACTION_ID__C, TRANSACTION_SUB_ID__C,
        LOCATION_ID__C, TRANSACTION_TYPE__C
    )
    SELECT
        FALSE, :V_NOW, CURRENT_USER(),
        :V_NOW, CURRENT_USER(), :V_NOW,
        :P_TRANSACTION_DATE,
        :V_WO_DIVISION_ID,
        woc.INVENTORY_ITEMID__C,
        :V_WO_PROJECT_ID,
        -1 * f.value:issue_qty::NUMBER(16,6),
        (  COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0)),
        (  COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0)
        ) * f.value:issue_qty::NUMBER(16,6),
        ''-'',
        :V_CREDIT_ACCOUNT,
        :V_DEBIT_ACCOUNT,
        ''WOISS'',
        wocd.UNIQ_ID__C,
        ibl_loc.LOCATION__C,
        ''Issue''
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_COMPONENTS__C woc
      ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
     AND woc.WORK_ORDERID__C = :V_WO_ID
    JOIN WORK_ORDER_COMPONENT_DETAIL__C wocd
      ON wocd.UNIQ_ID__C = ''ISS-'' || f.INDEX::VARCHAR || ''-'' || :V_BATCH_KEY
    LEFT JOIN INVENTORY_ITEM_BY_LOCATION__C ibl_loc
      ON ibl_loc.ID = wocd.LOCATION_ID__C;

    /* ════════════════════════════════════════════════════════════
       STEP 16 : INSERT GL TRANSACTIONS — Debit (WIP) + Credit (Inv)
       ────────────────────────────────────────────────────────
       Two rows per JSON line using UNION ALL.
    ════════════════════════════════════════════════════════════ */

    INSERT INTO GL_TRANSACTIONS__C (
        COMPANYID, DIVISIONID__C, GLACCOUNT__C,
        ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
        DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
        CREATEDDATE, LASTMODIFIEDDATE,
        ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
    )
    /* ── Debit leg (WIP) ──────────────────────────────── */
    SELECT
        :V_COMPANY_ID,
        :V_WO_DIVISION_ID,
        :V_DEBIT_ACCOUNT,
        :P_TRANSACTION_DATE,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        (  COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0)
        ) * f.value:issue_qty::NUMBER(16,6),
        0,
        :V_NOW, :V_NOW,
        woc.INVENTORY_ITEMID__C,
        :V_WO_PROJECT_ID,
        ''Issue''
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_COMPONENTS__C woc
      ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
     AND woc.WORK_ORDERID__C = :V_WO_ID

    UNION ALL

    /* ── Credit leg (Inventory) ───────────────────────── */
    SELECT
        :V_COMPANY_ID,
        :V_WO_DIVISION_ID,
        :V_CREDIT_ACCOUNT,
        :P_TRANSACTION_DATE,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        0,
        (  COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0)
         + COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0)
        ) * f.value:issue_qty::NUMBER(16,6),
        :V_NOW, :V_NOW,
        woc.INVENTORY_ITEMID__C,
        :V_WO_PROJECT_ID,
        ''Issue''
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_COMPONENTS__C woc
      ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
     AND woc.WORK_ORDERID__C = :V_WO_ID;

    /* ════════════════════════════════════════════════════════════
       STEP 17 : UPDATE COMPONENT STATUSES
       ────────────────────────────────────────────────────────
       Qty Issued ↑, Qty Remaining ↓, Status computed.
    ════════════════════════════════════════════════════════════ */

    UPDATE WORK_ORDER_COMPONENTS__C tgt
    SET
        QUANTITY_ISSUED__C    = NVL(tgt.QUANTITY_ISSUED__C, 0) + src.ISSUE_QTY,
        QUANTITY_REMAINING__C = GREATEST(
            tgt.QTY_REQUIRED__C - (NVL(tgt.QUANTITY_ISSUED__C, 0) + src.ISSUE_QTY), 0),
        COMPONENT_STATUS__C   = CASE
            WHEN (NVL(tgt.QUANTITY_ISSUED__C, 0) + src.ISSUE_QTY) >= tgt.QTY_REQUIRED__C
                THEN ''Issued''
            WHEN (NVL(tgt.QUANTITY_ISSUED__C, 0) + src.ISSUE_QTY) > 0
                THEN ''Partial''
            ELSE ''Open''
        END,
        LASTMODIFIEDDATE      = :V_NOW,
        LASTMODIFIEDBYID      = CURRENT_USER()
    FROM (
        SELECT woc.ID                             AS COMP_ID,
               f.value:issue_qty::NUMBER(16,6)    AS ISSUE_QTY
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_COMPONENTS__C woc
          ON (woc.ID = f.value:component_id::VARCHAR OR woc.NAME = f.value:component_id::VARCHAR)
         AND woc.WORK_ORDERID__C = :V_WO_ID
    ) src
    WHERE tgt.ID = src.COMP_ID;

    /* ════════════════════════════════════════════════════════════
       STEP 18 : COMMIT
    ════════════════════════════════════════════════════════════ */
    COMMIT;

    /* ── Build summary ────────────────────────────────────────── */
    SELECT COUNT(*),
           SUM(
               (  COALESCE(f.value:unit_material_cost::NUMBER(16,6), 0)
                + COALESCE(f.value:unit_labor_cost::NUMBER(16,6), 0)
                + COALESCE(f.value:unit_overhead_cost::NUMBER(16,6), 0)
               ) * f.value:issue_qty::NUMBER(16,6)
           )
    INTO :V_COMPONENTS_ISSUED, :V_TOTAL_EXTENDED_COST
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f;

    RETURN ''SUCCESS: Work Order Issue completed.''
        || '' | Work Order: ''        || :V_WO_NAME
        || '' | Components Issued: '' || :V_COMPONENTS_ISSUED
        || '' | Total Cost: ''        || :V_TOTAL_EXTENDED_COST
        || '' | Debit (WIP): ''       || :V_DEBIT_ACCOUNT
        || '' | Credit (Inv): ''      || :V_CREDIT_ACCOUNT
        || '' | GL Period: ''         || :V_GL_PERIOD_ID;

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN ''ERROR: Unexpected failure — '' || SQLERRM;

END;
';