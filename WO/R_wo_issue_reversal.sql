CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.WORK_ORDER_ISSUE_REVERSAL("P_WORK_ORDER_IDENTIFIER" VARCHAR, "P_TRANSACTION_DATE" DATE, "P_LINES_JSON" VARCHAR)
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

    /* ── Ledger (WOISSR — reversed accounts) ────────── */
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
    V_TOTAL_REVERSED_COST   NUMBER(18,2);
    V_LINES_REVERSED        NUMBER;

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
        RETURN ''ERROR: Work Order is closed. Issue reversal is not permitted.'';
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
        RETURN ''ERROR: Invalid JSON or no reversal lines provided'';
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 3 : RESOLVE COMPANY FROM DIVISION
    ════════════════════════════════════════════════════════════ */

    SELECT COMPANY_ID__C, COST_METHOD__C
    INTO :V_COMPANY_ID, :V_COST_METHOD
    FROM DIVISION__C
    WHERE ID = :V_WO_DIVISION_ID;

    IF (:V_COMPANY_ID IS NULL) THEN
        RETURN ''ERROR: Company not found for division '' || :V_WO_DIVISION_ID;
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 4 : VALIDATE LEDGER MAPPING (WOISSR — reversal)
    ════════════════════════════════════════════════════════════ */

    SELECT DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C
    INTO :V_DEBIT_ACCOUNT, :V_CREDIT_ACCOUNT
    FROM LEDGER_MAPPING__C
    WHERE TRANSACTION_ID__C = ''WOISSR''
      AND ISDELETED = FALSE
    LIMIT 1;

    IF (V_DEBIT_ACCOUNT IS NULL AND V_CREDIT_ACCOUNT IS NULL) THEN
        RETURN ''ERROR: Ledger mapping not found for "WOISSR".'';
    END IF;

    IF (V_DEBIT_ACCOUNT IS NULL OR V_CREDIT_ACCOUNT IS NULL) THEN
        RETURN ''ERROR: Ledger mapping "WOISSR" has NULL debit or credit account.'';
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 5 : VALIDATE GL PERIOD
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
       STEP 6 : BATCH VALIDATE ALL LINES
       ────────────────────────────────────────────────────────
       Collect every validation error across all lines before
       returning, so the caller can fix everything in one pass.
    ════════════════════════════════════════════════════════════ */

    SELECT LISTAGG(ERR, '' | '') WITHIN GROUP (ORDER BY ERR)
    INTO :V_ERROR_LIST
    FROM (

        /* ── 6a  Duplicate issue_id within the JSON array ─────── */
        SELECT ''['' || iid || ''] appears '' || cnt || '' times in JSON'' AS ERR
        FROM (
            SELECT f.value:issue_id::VARCHAR AS iid, COUNT(*) AS cnt
            FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
            GROUP BY 1
            HAVING COUNT(*) > 1
        )

        UNION ALL

        /* ── 6b  Issue record not found for this Work Order ───── */
        SELECT ''['' || f.value:issue_id::VARCHAR || ''] Issue not found for this WO'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        WHERE NOT EXISTS (
            SELECT 1 FROM WORK_ORDER_ISSUE__C wi
            WHERE (wi.ID = f.value:issue_id::VARCHAR
                   OR wi.NAME = f.value:issue_id::VARCHAR)
              AND wi.WORK_ORDER_ID__C = :V_WO_ID
        )

        UNION ALL

        /* ── 6c  Issue already reversed / soft-deleted ────────── */
        SELECT ''['' || f.value:issue_id::VARCHAR || ''] Issue already reversed'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
        WHERE wi.IS_DELETED__C = TRUE

        UNION ALL

        /* ── 6d  Linked component detail not found ────────────── */
        SELECT ''['' || f.value:issue_id::VARCHAR || ''] Component detail record missing'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        WHERE NOT EXISTS (
            SELECT 1 FROM WORK_ORDER_COMPONENT_DETAIL__C wocd
            WHERE wocd.ID = wi.WORK_ORDER_COMPONENT_DETAIL_ID__C
              AND wocd.ISDELETED = FALSE
        )

        UNION ALL

        /* ── 6e  Component not found for this Work Order ──────── */
        SELECT ''['' || f.value:issue_id::VARCHAR || ''] WO component record missing'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        WHERE NOT EXISTS (
            SELECT 1 FROM WORK_ORDER_COMPONENTS__C woc
            WHERE woc.WORK_ORDERID__C    = :V_WO_ID
              AND woc.INVENTORY_ITEMID__C = wi.COMPONENT_ITEM_ID__C
              AND woc.ISDELETED = FALSE
        )

        UNION ALL

        /* ── 6f  Reversal would make qty_issued negative ──────── */
        SELECT ''['' || f.value:issue_id::VARCHAR || ''] Reversal of ''
            || wi.ISSUED_QUANTITY__C || '' would make qty_issued negative (current=''
            || NVL(woc.QUANTITY_ISSUED__C, 0) || '')'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        JOIN WORK_ORDER_COMPONENTS__C woc
          ON woc.WORK_ORDERID__C    = :V_WO_ID
         AND woc.INVENTORY_ITEMID__C = wi.COMPONENT_ITEM_ID__C
         AND woc.ISDELETED = FALSE
        WHERE NVL(woc.QUANTITY_ISSUED__C, 0) < wi.ISSUED_QUANTITY__C

        UNION ALL

        /* ── 6g  Aggregate reversal across lines exceeds issued ─ */
        SELECT ''['' || agg.ITEM_ID || ''] Combined reversal qty (''
            || agg.TOTAL_REV_QTY || '') exceeds current issued (''
            || NVL(woc.QUANTITY_ISSUED__C, 0) || '')'' AS ERR
        FROM (
            SELECT wi.COMPONENT_ITEM_ID__C   AS ITEM_ID,
                   SUM(wi.ISSUED_QUANTITY__C) AS TOTAL_REV_QTY
            FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
            JOIN WORK_ORDER_ISSUE__C wi
              ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
             AND wi.WORK_ORDER_ID__C = :V_WO_ID
             AND wi.IS_DELETED__C    = FALSE
            GROUP BY 1
        ) agg
        JOIN WORK_ORDER_COMPONENTS__C woc
          ON woc.WORK_ORDERID__C    = :V_WO_ID
         AND woc.INVENTORY_ITEMID__C = agg.ITEM_ID
         AND woc.ISDELETED = FALSE
        WHERE agg.TOTAL_REV_QTY > NVL(woc.QUANTITY_ISSUED__C, 0)

        UNION ALL

        /* ── 6h  Serial inventory record missing (re-issued?) ─── */
        SELECT ''['' || f.value:issue_id::VARCHAR || ''] Serial "''
            || TRIM(sn.VALUE) || ''" inventory record not found'' AS ERR
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        JOIN ITEM__C itm ON itm.ID = wi.COMPONENT_ITEM_ID__C
        , TABLE(SPLIT_TO_TABLE(wi.SERIAL_NUMBERS__C, '','')) sn
        WHERE itm.SERIAL_CONTROLLED__C = TRUE
          AND NULLIF(TRIM(wi.SERIAL_NUMBERS__C), '''') IS NOT NULL
          AND NOT EXISTS (
              SELECT 1 FROM WORK_ORDER_COMPONENT_DETAIL__C wocd
              WHERE wocd.WORK_ORDER_ID__C    = :V_WO_ID
                AND wocd.COMPONENT_ITEM_ID__C = wi.COMPONENT_ITEM_ID__C
                AND wocd.SERIAL_NUMBER__C     = TRIM(sn.VALUE)
                AND wocd.ISDELETED = FALSE
          )
    );

    IF (:V_ERROR_LIST <> '''') THEN
        RETURN ''ERROR: '' || :V_ERROR_LIST;
    END IF;

    /* ════════════════════════════════════════════════════════════
       STEP 7 : BEGIN TRANSACTION
    ════════════════════════════════════════════════════════════ */
    BEGIN TRANSACTION;

    /* ════════════════════════════════════════════════════════════
       STEP 8 : RESTORE INVENTORY — NON-SERIAL (increase qty)
       ────────────────────────────────────────────────────────
       The component detail''s LOCATION_ID__C points directly to
       the Inventory_Item_By_Location record that was decremented
       during the original issue.
    ════════════════════════════════════════════════════════════ */

    UPDATE INVENTORY_ITEM_BY_LOCATION__C tgt
    SET QUANTITY__C       = tgt.QUANTITY__C + src.REV_QTY,
        LASTMODIFIEDDATE  = :V_NOW,
        LASTMODIFIEDBYID  = CURRENT_USER()
    FROM (
        SELECT wocd.LOCATION_ID__C                AS INV_ID,
               wocd.ISSUED_QUANTITY__C             AS REV_QTY
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        JOIN ITEM__C itm ON itm.ID = wi.COMPONENT_ITEM_ID__C
        JOIN WORK_ORDER_COMPONENT_DETAIL__C wocd
          ON wocd.ID = wi.WORK_ORDER_COMPONENT_DETAIL_ID__C
         AND wocd.ISDELETED = FALSE
        WHERE itm.SERIAL_CONTROLLED__C = FALSE
    ) src
    WHERE tgt.ID = src.INV_ID;

    /* ════════════════════════════════════════════════════════════
       STEP 9 : RESTORE INVENTORY — SERIAL (qty+1, Available)
       ────────────────────────────────────────────────────────
       Each serial detail row''s LOCATION_ID__C points to the
       specific serial inventory record.
    ════════════════════════════════════════════════════════════ */

    UPDATE INVENTORY_ITEM_BY_LOCATION__C tgt
    SET QUANTITY__C       = tgt.QUANTITY__C + 1,
        SERIAL_STATUS__C  = ''Available'',
        LASTMODIFIEDDATE  = :V_NOW,
        LASTMODIFIEDBYID  = CURRENT_USER()
    FROM (
        SELECT wocd.LOCATION_ID__C AS INV_ID
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        JOIN ITEM__C itm ON itm.ID = wi.COMPONENT_ITEM_ID__C
        , TABLE(SPLIT_TO_TABLE(wi.SERIAL_NUMBERS__C, '','')) sn
        , WORK_ORDER_COMPONENT_DETAIL__C wocd
        WHERE wocd.WORK_ORDER_ID__C     = :V_WO_ID
          AND wocd.COMPONENT_ITEM_ID__C = wi.COMPONENT_ITEM_ID__C
          AND wocd.SERIAL_NUMBER__C     = TRIM(sn.VALUE)
          AND wocd.ISDELETED = FALSE
          AND itm.SERIAL_CONTROLLED__C = TRUE
          AND NULLIF(TRIM(wi.SERIAL_NUMBERS__C), '''') IS NOT NULL
    ) src
    WHERE tgt.ID = src.INV_ID;

    /* ════════════════════════════════════════════════════════════
       STEP 10 : RESTORE ITEM_PROJECT (increase on-hand)
       ────────────────────────────────────────────────────────
       Reversal returns material to inventory ⇒ positive delta.
    ════════════════════════════════════════════════════════════ */

    MERGE INTO ITEM_PROJECT__C T
    USING (
        SELECT wi.COMPONENT_ITEM_ID__C      AS ITEM_ID,
               :V_WO_PROJECT_ID              AS PROJECT_ID,
               SUM(wi.ISSUED_QUANTITY__C)    AS TOTAL_REV_QTY,
               MAX(NVL(istd.STANDARD_TOTAL_COST__C, 0)) AS STD_COST,
               SUM((  COALESCE(wocd.UNIT_MATERIAL_COST__C, 0)
                     + COALESCE(wocd.UNIT_LABOR_COST__C, 0)
                     + COALESCE(wocd.UNIT_OVERHEAD_COST__C, 0)
                   ) * wi.ISSUED_QUANTITY__C) AS TOTAL_REV_COST
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        JOIN WORK_ORDER_COMPONENT_DETAIL__C wocd
          ON wocd.ID = wi.WORK_ORDER_COMPONENT_DETAIL_ID__C
         AND wocd.ISDELETED = FALSE
        LEFT JOIN ITEM_STD__C istd
          ON istd.ITEM_ID__C = wi.COMPONENT_ITEM_ID__C
         AND istd.IS_ACTIVE__C = TRUE AND istd.ISDELETED = FALSE
        GROUP BY 1, 2
    ) S
    ON T.ITEM__C = S.ITEM_ID
       AND T.PROJECT__C = S.PROJECT_ID
       AND T.ISDELETED = FALSE
    WHEN MATCHED THEN
        UPDATE SET
            ONHAND_QUANTITY__C  = NVL(T.ONHAND_QUANTITY__C, 0) + S.TOTAL_REV_QTY,
            TOTAL_COST_VALUE__C = CASE
                WHEN :V_COST_METHOD = ''Standard Cost''
                THEN NVL(T.TOTAL_COST_VALUE__C, 0) + (S.TOTAL_REV_QTY * S.STD_COST)
                ELSE NVL(T.TOTAL_COST_VALUE__C, 0) + S.TOTAL_REV_COST
            END,
            AVERAGE_COST__C     = CASE
                WHEN :V_COST_METHOD = ''Standard Cost'' THEN T.AVERAGE_COST__C
                WHEN (NVL(T.ONHAND_QUANTITY__C, 0) + S.TOTAL_REV_QTY) > 0
                THEN (NVL(T.TOTAL_COST_VALUE__C, 0) + S.TOTAL_REV_COST)
                     / (NVL(T.ONHAND_QUANTITY__C, 0) + S.TOTAL_REV_QTY)
                ELSE 0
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
            S.ITEM_ID, S.PROJECT_ID, S.TOTAL_REV_QTY,
            CASE WHEN :V_COST_METHOD = ''Standard Cost''
                 THEN S.TOTAL_REV_QTY * S.STD_COST ELSE S.TOTAL_REV_COST END,
            CASE WHEN :V_COST_METHOD = ''Standard Cost''
                 THEN S.STD_COST
                 WHEN S.TOTAL_REV_QTY > 0
                 THEN S.TOTAL_REV_COST / S.TOTAL_REV_QTY ELSE 0 END,
            :V_NOW
        );

    /* ════════════════════════════════════════════════════════════
       STEP 11 : INSERT REVERSING COST TRANSACTIONS (WOISSR)
       ────────────────────────────────────────────────────────
       One cost row per issue line being reversed.
       Positive transaction quantity (material returning to
       inventory).  Negative extended cost (offsetting original).
       Costs read from the linked component detail record.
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
        wi.COMPONENT_ITEM_ID__C,
        :V_WO_PROJECT_ID,
        wi.ISSUED_QUANTITY__C,                              -- positive (material returning)
        (  COALESCE(wocd.UNIT_MATERIAL_COST__C, 0)
         + COALESCE(wocd.UNIT_LABOR_COST__C, 0)
         + COALESCE(wocd.UNIT_OVERHEAD_COST__C, 0)),
        -1 * (  COALESCE(wocd.UNIT_MATERIAL_COST__C, 0)
              + COALESCE(wocd.UNIT_LABOR_COST__C, 0)
              + COALESCE(wocd.UNIT_OVERHEAD_COST__C, 0)
             ) * wi.ISSUED_QUANTITY__C,                     -- negative (reversing cost)
        ''+'',
        :V_CREDIT_ACCOUNT,
        :V_DEBIT_ACCOUNT,
        ''WOISSR'',
        wocd.UNIQ_ID__C,
        wi.LOCATION_ID__C,
        ''Reversal''
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_ISSUE__C wi
      ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
     AND wi.WORK_ORDER_ID__C = :V_WO_ID
     AND wi.IS_DELETED__C    = FALSE
    JOIN WORK_ORDER_COMPONENT_DETAIL__C wocd
      ON wocd.ID = wi.WORK_ORDER_COMPONENT_DETAIL_ID__C
     AND wocd.ISDELETED = FALSE;

    /* ════════════════════════════════════════════════════════════
       STEP 12 : INSERT REVERSING GL TRANSACTIONS (WOISSR)
       ────────────────────────────────────────────────────────
       Two rows per issue line: Debit Inventory + Credit WIP.
       (Exact mirror of the original WOISS GL entries.)
       WOISSR mapping: Debit=GL008(Inv), Credit=GL012(WIP)
    ════════════════════════════════════════════════════════════ */

    INSERT INTO GL_TRANSACTIONS__C (
        COMPANYID, DIVISIONID__C, GLACCOUNT__C,
        ACCOUNTING_DATE__C, GLYEAR__C, GLPERIOD__C,
        DEBIT_AMOUNT__C, CREDIT_AMOUNT__C,
        CREATEDDATE, LASTMODIFIEDDATE,
        ITEMID__C, PROJECT_ID__C, TRANSACTION_TYPE__C
    )
    /* ── Debit leg (Inventory — material returning) ─── */
    SELECT
        :V_COMPANY_ID,
        :V_WO_DIVISION_ID,
        :V_DEBIT_ACCOUNT,
        :P_TRANSACTION_DATE,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        (  COALESCE(wocd.UNIT_MATERIAL_COST__C, 0)
         + COALESCE(wocd.UNIT_LABOR_COST__C, 0)
         + COALESCE(wocd.UNIT_OVERHEAD_COST__C, 0)
        ) * wi.ISSUED_QUANTITY__C,
        0,
        :V_NOW, :V_NOW,
        wi.COMPONENT_ITEM_ID__C,
        :V_WO_PROJECT_ID,
        ''Reversal''
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_ISSUE__C wi
      ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
     AND wi.WORK_ORDER_ID__C = :V_WO_ID
     AND wi.IS_DELETED__C    = FALSE
    JOIN WORK_ORDER_COMPONENT_DETAIL__C wocd
      ON wocd.ID = wi.WORK_ORDER_COMPONENT_DETAIL_ID__C
     AND wocd.ISDELETED = FALSE

    UNION ALL

    /* ── Credit leg (WIP — reversing WIP accumulation) ─ */
    SELECT
        :V_COMPANY_ID,
        :V_WO_DIVISION_ID,
        :V_CREDIT_ACCOUNT,
        :P_TRANSACTION_DATE,
        :V_GL_YEAR_ID,
        :V_GL_PERIOD_ID,
        0,
        (  COALESCE(wocd.UNIT_MATERIAL_COST__C, 0)
         + COALESCE(wocd.UNIT_LABOR_COST__C, 0)
         + COALESCE(wocd.UNIT_OVERHEAD_COST__C, 0)
        ) * wi.ISSUED_QUANTITY__C,
        :V_NOW, :V_NOW,
        wi.COMPONENT_ITEM_ID__C,
        :V_WO_PROJECT_ID,
        ''Reversal''
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_ISSUE__C wi
      ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
     AND wi.WORK_ORDER_ID__C = :V_WO_ID
     AND wi.IS_DELETED__C    = FALSE
    JOIN WORK_ORDER_COMPONENT_DETAIL__C wocd
      ON wocd.ID = wi.WORK_ORDER_COMPONENT_DETAIL_ID__C
     AND wocd.ISDELETED = FALSE;

    /* ════════════════════════════════════════════════════════════
       STEP 13 : UPDATE COMPONENT STATUSES
       ────────────────────────────────────────────────────────
       Qty Issued ↓, Qty Remaining ↑, Status recomputed.
       Aggregates by component item in case multiple issue lines
       for the same component are reversed in the same call.
    ════════════════════════════════════════════════════════════ */

    UPDATE WORK_ORDER_COMPONENTS__C tgt
    SET
        QUANTITY_ISSUED__C    = GREATEST(NVL(tgt.QUANTITY_ISSUED__C, 0) - src.REV_QTY, 0),
        QUANTITY_REMAINING__C = GREATEST(
            tgt.QTY_REQUIRED__C - GREATEST(NVL(tgt.QUANTITY_ISSUED__C, 0) - src.REV_QTY, 0), 0),
        COMPONENT_STATUS__C   = CASE
            WHEN GREATEST(NVL(tgt.QUANTITY_ISSUED__C, 0) - src.REV_QTY, 0) = 0
                THEN ''Open''
            WHEN GREATEST(NVL(tgt.QUANTITY_ISSUED__C, 0) - src.REV_QTY, 0) < tgt.QTY_REQUIRED__C
                THEN ''Partial''
            ELSE ''Issued''
        END,
        LASTMODIFIEDDATE      = :V_NOW,
        LASTMODIFIEDBYID      = CURRENT_USER()
    FROM (
        SELECT woc.ID                            AS COMP_ID,
               SUM(wi.ISSUED_QUANTITY__C)        AS REV_QTY
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        JOIN WORK_ORDER_COMPONENTS__C woc
          ON woc.WORK_ORDERID__C    = :V_WO_ID
         AND woc.INVENTORY_ITEMID__C = wi.COMPONENT_ITEM_ID__C
         AND woc.ISDELETED = FALSE
        GROUP BY woc.ID
    ) src
    WHERE tgt.ID = src.COMP_ID;

    /* ════════════════════════════════════════════════════════════
       STEP 14 : SOFT-DELETE COMPONENT DETAILS — NON-SERIAL
       ────────────────────────────────────────────────────────
       Direct FK from issue header → component detail.
    ════════════════════════════════════════════════════════════ */

    UPDATE WORK_ORDER_COMPONENT_DETAIL__C tgt
    SET ISDELETED          = TRUE,
        LASTMODIFIEDDATE   = :V_NOW,
        LASTMODIFIEDBYID   = CURRENT_USER()
    FROM (
        SELECT wi.WORK_ORDER_COMPONENT_DETAIL_ID__C AS DETAIL_ID
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        JOIN ITEM__C itm ON itm.ID = wi.COMPONENT_ITEM_ID__C
        WHERE itm.SERIAL_CONTROLLED__C = FALSE
    ) src
    WHERE tgt.ID = src.DETAIL_ID
      AND tgt.ISDELETED = FALSE;

    /* ════════════════════════════════════════════════════════════
       STEP 15 : SOFT-DELETE COMPONENT DETAILS — SERIAL
       ────────────────────────────────────────────────────────
       One detail row per serial number.  Match via WO + item +
       serial number from the issue record''s SERIAL_NUMBERS__C.
    ════════════════════════════════════════════════════════════ */

    UPDATE WORK_ORDER_COMPONENT_DETAIL__C tgt
    SET ISDELETED          = TRUE,
        LASTMODIFIEDDATE   = :V_NOW,
        LASTMODIFIEDBYID   = CURRENT_USER()
    FROM (
        SELECT wocd.ID AS DETAIL_ID
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
        JOIN ITEM__C itm ON itm.ID = wi.COMPONENT_ITEM_ID__C
        , TABLE(SPLIT_TO_TABLE(wi.SERIAL_NUMBERS__C, '','')) sn
        , WORK_ORDER_COMPONENT_DETAIL__C wocd
        WHERE wocd.WORK_ORDER_ID__C     = :V_WO_ID
          AND wocd.COMPONENT_ITEM_ID__C = wi.COMPONENT_ITEM_ID__C
          AND wocd.SERIAL_NUMBER__C     = TRIM(sn.VALUE)
          AND wocd.ISDELETED = FALSE
          AND itm.SERIAL_CONTROLLED__C = TRUE
          AND NULLIF(TRIM(wi.SERIAL_NUMBERS__C), '''') IS NOT NULL
    ) src
    WHERE tgt.ID = src.DETAIL_ID
      AND tgt.ISDELETED = FALSE;

    /* ════════════════════════════════════════════════════════════
       STEP 16 : SOFT-DELETE ISSUE HEADERS
       ────────────────────────────────────────────────────────
       Mark IS_DELETED__C = TRUE on the original issue records.
       Done last so all prior steps can still read these rows.
    ════════════════════════════════════════════════════════════ */

    UPDATE WORK_ORDER_ISSUE__C tgt
    SET IS_DELETED__C        = TRUE,
        LAST_MODIFIED_DATE__C = :V_NOW,
        LASTMODIFIEDDATE      = :V_NOW,
        LASTMODIFIEDBYID      = CURRENT_USER()
    FROM (
        SELECT wi.ID AS ISSUE_ID
        FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
        JOIN WORK_ORDER_ISSUE__C wi
          ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
         AND wi.WORK_ORDER_ID__C = :V_WO_ID
         AND wi.IS_DELETED__C    = FALSE
    ) src
    WHERE tgt.ID = src.ISSUE_ID;

    /* ════════════════════════════════════════════════════════════
       STEP 17 : COMMIT
    ════════════════════════════════════════════════════════════ */
    COMMIT;

    /* ── Build summary ────────────────────────────────────────── */
    SELECT COUNT(*),
           SUM(
               (  COALESCE(wocd.UNIT_MATERIAL_COST__C, 0)
                + COALESCE(wocd.UNIT_LABOR_COST__C, 0)
                + COALESCE(wocd.UNIT_OVERHEAD_COST__C, 0)
               ) * wi.ISSUED_QUANTITY__C
           )
    INTO :V_LINES_REVERSED, :V_TOTAL_REVERSED_COST
    FROM TABLE(FLATTEN(input => TRY_PARSE_JSON(:P_LINES_JSON))) f
    JOIN WORK_ORDER_ISSUE__C wi
      ON (wi.ID = f.value:issue_id::VARCHAR OR wi.NAME = f.value:issue_id::VARCHAR)
     AND wi.WORK_ORDER_ID__C = :V_WO_ID
    JOIN WORK_ORDER_COMPONENT_DETAIL__C wocd
      ON wocd.ID = wi.WORK_ORDER_COMPONENT_DETAIL_ID__C;

    RETURN ''SUCCESS: Work Order Issue Reversal completed.''
        || '' | Work Order: ''         || :V_WO_NAME
        || '' | Lines Reversed: ''     || :V_LINES_REVERSED
        || '' | Total Cost Reversed: '' || :V_TOTAL_REVERSED_COST
        || '' | Debit (Inv): ''        || :V_DEBIT_ACCOUNT
        || '' | Credit (WIP): ''       || :V_CREDIT_ACCOUNT
        || '' | GL Period: ''          || :V_GL_PERIOD_ID;

EXCEPTION
    WHEN OTHER THEN
        ROLLBACK;
        RETURN ''ERROR: Unexpected failure — '' || SQLERRM;

END;
';