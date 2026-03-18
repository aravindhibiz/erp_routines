CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.EXTRACT_WORK_ORDER_COMPONENTS("P_WORK_ORDER_IDENTIFIER" VARCHAR, "P_COMPONENT_ITEM_IDS" VARCHAR DEFAULT null)
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE
    -- Work Order attributes
    v_wo_id                 VARCHAR;
    v_wo_number             VARCHAR;
    v_wo_type               VARCHAR;
    v_wo_status             VARCHAR;
    v_wo_qty                NUMBER(16,6);
    v_wo_due_date           DATE;
    v_wo_closed             BOOLEAN;
    v_wo_parent_item_id     VARCHAR;
    v_wo_site_id            VARCHAR;
    v_wo_project_id         VARCHAR;

    -- Parent Item attributes
    v_parent_item_active    BOOLEAN;
    v_parent_item_name      VARCHAR;
    v_parent_item_division  VARCHAR;
    v_parent_item_uom       VARCHAR;

    -- Processing variables
    v_component_count       INTEGER DEFAULT 0;
    v_existing_count        INTEGER DEFAULT 0;
    v_result                VARIANT;
    v_error_message         VARCHAR;
    v_now                   TIMESTAMP_TZ(9);

    -- Row-level variables for cursor (inline FOR loop — see BOM explosion section)
    v_comp_item_id          VARCHAR;
    v_qty_per               NUMBER(16,6);
    v_scrap_pct             NUMBER(4,2);
    v_yield_pct             NUMBER(5,2);
    v_setup_qty             NUMBER(8,2);
    v_is_qty_fixed          BOOLEAN;
    v_comp_name             VARCHAR;
    v_comp_active           BOOLEAN;
    v_comp_type             VARCHAR;

    -- Calculated quantity
    v_required_qty          NUMBER(16,6);
    
    V_RESPONSE_JSON          VARCHAR;
    V_PARSED_JSON            VARIANT;
    V_STATUS                 VARCHAR;
    V_MESSAGE                VARCHAR;
    
BEGIN
    -- =========================================================================
    -- 0. Initialise
    -- =========================================================================
    v_now := CURRENT_TIMESTAMP();

    -- =========================================================================
    -- 1. PRECONDITION: Work Order must exist
    -- =========================================================================
    
    CALL GET_WORK_ORDER_DETAILS(:P_WORK_ORDER_IDENTIFIER) INTO :V_RESPONSE_JSON;
    
    V_PARSED_JSON := PARSE_JSON(:V_RESPONSE_JSON);
    V_STATUS := V_PARSED_JSON:"status"::VARCHAR;
    V_MESSAGE := V_PARSED_JSON:"message"::VARCHAR;
    
    IF (V_STATUS = ''SUCCESS'') THEN
        v_wo_id := V_PARSED_JSON[''data''][''work_order_id'']::VARCHAR;
        v_wo_number := V_PARSED_JSON[''data''][''work_order_number'']::VARCHAR;
        v_wo_type := V_PARSED_JSON[''data''][''work_order_type'']::VARCHAR;
        v_wo_status := V_PARSED_JSON[''data''][''status'']::VARCHAR;
        v_wo_qty := V_PARSED_JSON[''data''][''quantity'']::NUMBER;
        v_wo_due_date := V_PARSED_JSON[''data''][''due_date'']::DATE;
        v_wo_closed := V_PARSED_JSON[''data''][''wo_closed'']::BOOLEAN;
        v_wo_parent_item_id := V_PARSED_JSON[''data''][''parent_item'']::VARCHAR;
        v_wo_site_id := V_PARSED_JSON[''data''][''site_id'']::VARCHAR;
        v_wo_project_id := V_PARSED_JSON[''data''][''project_id__c'']::VARCHAR;
        
    ELSE
        ROLLBACK;
        RETURN COALESCE(V_MESSAGE,''ERROR: Work Order does not exist'');
    END IF;

    -- =========================================================================
    -- 2. PRECONDITION: Status allows modification (Planned / Firm)
    -- =========================================================================
    IF (v_wo_status NOT IN (''Planned'', ''Firm'')) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''INVALID_STATUS'',
            ''message'',    ''Work Order '' || v_wo_number || '' has status "'' || v_wo_status
                          || ''". Extraction is only allowed for Planned or Firm work orders.''
        );
    END IF;

    -- =========================================================================
    -- 3. PRECONDITION: Work Order is not Closed
    -- =========================================================================
    IF (v_wo_closed = TRUE) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''WO_CLOSED'',
            ''message'',    ''Work Order '' || v_wo_number || '' is closed. Component extraction is not permitted.''
        );
    END IF;

    -- =========================================================================
    -- 4. PRECONDITION: Parent Item exists and is active
    -- =========================================================================
    IF (v_wo_parent_item_id IS NULL) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''NO_PARENT_ITEM'',
            ''message'',    ''Work Order '' || v_wo_number || '' does not have a Parent Item assigned.''
        );
    END IF;

        SELECT NAME, IS_ACTIVE__C, DIVISION__C, STOCK_UOM__C
        INTO :v_parent_item_name, :v_parent_item_active, :v_parent_item_division, :v_parent_item_uom
    FROM ITEM__C
    WHERE ID        = :v_wo_parent_item_id
      AND ISDELETED = FALSE;

    IF (v_parent_item_name IS NULL) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''PARENT_ITEM_NOT_FOUND'',
            ''message'',    ''Parent Item ID '' || v_wo_parent_item_id || '' does not exist or is deleted.''
        );
    END IF;

    IF (v_parent_item_active = FALSE) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''PARENT_ITEM_INACTIVE'',
            ''message'',    ''Parent Item "'' || v_parent_item_name || ''" is inactive.''
        );
    END IF;

    -- =========================================================================
    -- 5. PRECONDITION: Work Order Type is supported
    -- =========================================================================
    IF (v_wo_type NOT IN (''Standard'', ''Rework'', ''Refurbish'', ''Disassembly'', ''Labor-Only'')) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''UNSUPPORTED_WO_TYPE'',
            ''message'',    ''Work Order Type "'' || v_wo_type || ''" is not supported for component extraction.''
        );
    END IF;

    -- =========================================================================
    -- 6. PRECONDITION: Not already extracted (idempotency)
    -- =========================================================================
    SELECT COUNT(*)
    INTO :v_existing_count
    FROM WORK_ORDER_COMPONENTS__C
    WHERE WORK_ORDERID__C = :v_wo_id
      AND ISDELETED       = FALSE;

    IF (v_existing_count > 0) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''ALREADY_EXTRACTED'',
            ''message'',    ''Work Order '' || v_wo_number || '' already has '' || v_existing_count
                          || '' component(s). Extraction is not permitted on an already-extracted Work Order.''
        );
    END IF;

    -- =========================================================================
    -- LABOR-ONLY: no components required
    -- =========================================================================
    IF (v_wo_type = ''Labor-Only'') THEN

        UPDATE WORK_ORDER__C
        SET LASTMODIFIEDDATE = :v_now
        WHERE ID = :v_wo_id;

        RETURN OBJECT_CONSTRUCT(
            ''success'',            TRUE,
            ''work_order_id'',      v_wo_id,
            ''work_order_number'',  v_wo_number,
            ''work_order_type'',    v_wo_type,
            ''components_created'', 0,
            ''message'',            ''Labor-Only work order — no component extraction required.''
        );
    END IF;

    -- =========================================================================
    -- REWORK: parent item becomes the sole component
    -- =========================================================================
    IF (v_wo_type = ''Rework'') THEN

        LET v_rework_req_qty NUMBER(16,6) := v_wo_qty;

        -- -------------------------------------------------------------------
        -- BUG 2 FIX: all scripting variables in VALUES must use :variable
        -- -------------------------------------------------------------------
        INSERT INTO WORK_ORDER_COMPONENTS__C (
            ISDELETED,
            NAME,
            CREATEDDATE,
            CREATEDBYID,
            LASTMODIFIEDDATE,
            LASTMODIFIEDBYID,
            SYSTEMMODSTAMP,
            QUANTITY_ALLOCATED__C,
            QUANTITY_ISSUED__C,
            QUANTITY_REMAINING__C,
            QUANTITY_PER__C,
            QTY_REQUIRED__C,
            PROJECT_ID__C,
            SITE_ID__C,
            WORK_ORDERID__C,
            INVENTORY_ITEMID__C,
            COMPONENT_STATUS__C,
            REQUIRED_DATE__C,
            OPERATION_NUMBER__C,
            BACKFLUSH__C,
            SCRAP_FACTOR__C,
            UOM__C
        )
        VALUES (
            FALSE,
            :v_parent_item_name,     -- FIX: was v_parent_item_name
            :v_now,
            ''SYSTEM'',
            :v_now,
            ''SYSTEM'',
            :v_now,
            0,
            0,
            :v_rework_req_qty,       -- FIX: was v_rework_req_qty
            1,
            :v_rework_req_qty,       -- FIX: was v_rework_req_qty
            :v_wo_project_id,        -- FIX: was v_wo_project_id
            :v_wo_site_id,           -- FIX: was v_wo_site_id
            :v_wo_id,                -- FIX: was v_wo_id
            :v_wo_parent_item_id,    -- FIX: was v_wo_parent_item_id
            :v_wo_status,            -- FIX: was v_wo_status
            :v_wo_due_date,          -- FIX: was v_wo_due_date
            NULL,
            FALSE,
            0,
            :v_parent_item_uom
        );

        v_component_count := 1;

        UPDATE WORK_ORDER__C
        SET LASTMODIFIEDDATE = :v_now
        WHERE ID = :v_wo_id;

        RETURN OBJECT_CONSTRUCT(
            ''success'',            TRUE,
            ''work_order_id'',      v_wo_id,
            ''work_order_number'',  v_wo_number,
            ''work_order_type'',    v_wo_type,
            ''components_created'', v_component_count,
            ''message'',            ''Rework work order — parent item added as component.''
        );
    END IF;

    -- =========================================================================
    -- STANDARD / REFURBISH / DISASSEMBLY: BOM explosion — INSERT...SELECT
    --
    -- Snowflake Scripting FOR loop record accessors (rec.FIELD) fail for any
    -- cursor, named or inline, regardless of alias naming. The only reliable
    -- solution is to avoid cursors entirely and use a single INSERT...SELECT
    -- with all filter and quantity logic expressed in SQL.
    -- =========================================================================
    INSERT INTO WORK_ORDER_COMPONENTS__C (
        ISDELETED,
        NAME,
        CREATEDDATE,
        CREATEDBYID,
        LASTMODIFIEDDATE,
        LASTMODIFIEDBYID,
        SYSTEMMODSTAMP,
        QUANTITY_ALLOCATED__C,
        QUANTITY_ISSUED__C,
        QUANTITY_REMAINING__C,
        QUANTITY_PER__C,
        QTY_REQUIRED__C,
        PROJECT_ID__C,
        SITE_ID__C,
        WORK_ORDERID__C,
        INVENTORY_ITEMID__C,
        COMPONENT_STATUS__C,
        REQUIRED_DATE__C,
        OPERATION_NUMBER__C,
        BACKFLUSH__C,
        SCRAP_FACTOR__C,
        UOM__C
    )
    SELECT
        FALSE,
        i.NAME,
        :v_now,
        ''SYSTEM'',
        :v_now,
        ''SYSTEM'',
        :v_now,
        0,
        0,
        GREATEST(0, ROUND(
            CASE WHEN b.IS_QUANTITY_FIXED__C = TRUE
                 THEN b.QUANTITY_PER__C
                 ELSE ((b.QUANTITY_PER__C * :v_wo_qty)
                                 / NULLIF(COALESCE(b.YIELD_PERCENT__C, 100), 0) * 100.0)
                             * (1 + COALESCE(b.SCRAP_PERCENT__C, 0) / 100.0)
                      + COALESCE(b.SETUP_QUANTITY__C, 0)
            END
        , 6)),
        b.QUANTITY_PER__C,
        GREATEST(0, ROUND(
            CASE WHEN b.IS_QUANTITY_FIXED__C = TRUE
                 THEN b.QUANTITY_PER__C
                 ELSE ((b.QUANTITY_PER__C * :v_wo_qty)
                                 / NULLIF(COALESCE(b.YIELD_PERCENT__C, 100), 0) * 100.0)
                             * (1 + COALESCE(b.SCRAP_PERCENT__C, 0) / 100.0)
                      + COALESCE(b.SETUP_QUANTITY__C, 0)
            END
        , 6)),
        :v_wo_project_id,
        :v_wo_site_id,
        :v_wo_id,
        b.COMPONENT_ITEM__C,
        :v_wo_status,
        :v_wo_due_date,
        b.OPERATION_SEQ__C,
        FALSE,
        COALESCE(b.SCRAP_PERCENT__C, 0),
        b.UOM__C
    FROM BOM__C b
    INNER JOIN ITEM__C i
        ON  i.ID           = b.COMPONENT_ITEM__C
        AND i.ISDELETED    = FALSE
        AND i.IS_ACTIVE__C = TRUE
    WHERE b.PARENT_ITEM__C = :v_wo_parent_item_id
         AND COALESCE(b.IS_ACTIVE__C, TRUE) = TRUE
      AND b.ISDELETED      = FALSE
         AND (COALESCE(b.EFFECTIVE_DATE__C, b.FROM_DATE__C) IS NULL OR COALESCE(b.EFFECTIVE_DATE__C, b.FROM_DATE__C)::DATE <= :v_wo_due_date)
         AND (COALESCE(b.OBSOLETE_DATE__C, b.TO_DATE__C)   IS NULL OR COALESCE(b.OBSOLETE_DATE__C, b.TO_DATE__C)::DATE   >= :v_wo_due_date)
      AND (   :v_wo_type != ''Refurbish''
             OR NULLIF(TRIM(:P_COMPONENT_ITEM_IDS), '''') IS NULL
           OR ARRAY_CONTAINS(b.COMPONENT_ITEM__C::VARIANT, SPLIT(:P_COMPONENT_ITEM_IDS, '','')))
      AND (   :v_wo_type != ''Disassembly''
             OR COALESCE(i.ITEM_CATEGORY__C, '''') IN (''Consumable'', ''Auxiliary''));

    v_component_count := SQLROWCOUNT;


    -- =========================================================================
    -- Post-processing: Standard WOs must produce at least one component
    -- =========================================================================
    IF (v_wo_type = ''Standard'' AND v_component_count = 0) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''NO_BOM_COMPONENTS'',
            ''message'',    ''No active BOM components found for Parent Item "'' || v_parent_item_name
                          || ''" effective for date '' || v_wo_due_date::VARCHAR || ''.''
        );
    END IF;

    UPDATE WORK_ORDER__C
    SET LASTMODIFIEDDATE = :v_now
    WHERE ID = :v_wo_id;

    RETURN OBJECT_CONSTRUCT(
        ''success'',            TRUE,
        ''work_order_id'',      v_wo_id,
        ''work_order_number'',  v_wo_number,
        ''work_order_type'',    v_wo_type,
        ''parent_item'',        v_parent_item_name,
        ''components_created'', v_component_count,
        ''message'',            ''Successfully extracted '' || v_component_count
                              || '' component(s) for Work Order '' || v_wo_number || ''.''
    );

EXCEPTION
    WHEN STATEMENT_ERROR THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''STATEMENT_ERROR'',
            ''message'',    ''SQL error during extraction: '' || SQLERRM,
            ''sqlstate'',   SQLSTATE
        );
    WHEN EXPRESSION_ERROR THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''EXPRESSION_ERROR'',
            ''message'',    ''Expression error during extraction: '' || SQLERRM,
            ''sqlstate'',   SQLSTATE
        );
    WHEN OTHER THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''UNEXPECTED_ERROR'',
            ''message'',    ''Unexpected error during extraction: '' || SQLERRM,
            ''sqlstate'',   SQLSTATE
        );
END;
';