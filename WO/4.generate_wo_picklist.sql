CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.GENERATE_WORK_ORDER_PICKLIST("P_WORK_ORDER_IDENTIFIER" VARCHAR, "P_INCLUDE_BACKFLUSH_COMPONENTS" BOOLEAN DEFAULT FALSE)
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
    v_wo_closed             BOOLEAN;
    v_wo_parent_item_id     VARCHAR;
    v_wo_site_id            VARCHAR;
    v_wo_project_id         VARCHAR;
    v_wo_qty                NUMBER(16,6);
    v_wo_due_date           DATE;

    -- Parent Item attributes
    v_parent_item_name      VARCHAR;
    v_parent_item_division  VARCHAR;
    v_parent_item_active    BOOLEAN;

    -- Division attributes
    v_division_id           VARCHAR;
    v_division_name         VARCHAR;
    v_division_active       BOOLEAN;

    -- Work Center from first WO Operation
    v_default_work_center   VARCHAR DEFAULT NULL;

    -- Processing variables
    v_existing_picklist     INTEGER DEFAULT 0;
    v_component_count       INTEGER DEFAULT 0;
    v_picklist_uniq_id      VARCHAR;
    v_picklist_header_id    VARCHAR;
    v_picklist_line_count   INTEGER DEFAULT 0;
    v_shortage_line_count   INTEGER DEFAULT 0;
    v_skipped_inactive      INTEGER DEFAULT 0;
    v_skipped_inactive_names VARCHAR DEFAULT '''';
    v_now                   TIMESTAMP_NTZ(9);
    v_exists                INTEGER DEFAULT 0;

    -- Row-level variables for component loop
    v_comp_row_id          VARCHAR;
    v_comp_item_id          VARCHAR;
    v_comp_qty_required     NUMBER(16,6);
    v_comp_qty_issued       NUMBER(16,6);
    v_comp_name             VARCHAR;
    v_comp_status           VARCHAR;
    v_comp_backflush        BOOLEAN;
    v_lot_controlled        BOOLEAN;
    v_serial_controlled     BOOLEAN;
    v_item_category         VARCHAR;
    v_item_active           BOOLEAN;

    -- Pick quantity
    v_pick_qty              NUMBER(16,6);
    v_pick_remaining        NUMBER(16,6);

    -- Row-level variables for inventory loop
    v_inv_loc_id            VARCHAR;
    v_inv_qty               NUMBER(10,0);
    v_inv_lot               VARCHAR;
    v_inv_serial            VARCHAR;
    v_inv_expiry            TIMESTAMP_NTZ(9);
    v_inv_location          VARCHAR;
    v_inv_loc_name          VARCHAR;

    -- Line-level
    v_line_pick_qty         NUMBER(12,6);
    v_line_name             VARCHAR;

    V_RESPONSE_JSON          VARCHAR;
    V_PARSED_JSON            VARIANT;
    V_STATUS                 VARCHAR;
    V_MESSAGE                VARCHAR;
    
    -- =========================================================================
    -- [FIX-15] DECLARE cursors with ? placeholders
    -- These are compiled at CREATE PROCEDURE time with known column names.
    -- Bind values are supplied at OPEN time via USING clause.
    -- =========================================================================
    c_components CURSOR FOR
        SELECT 
                        ID,
            INVENTORY_ITEMID__C,
            QTY_REQUIRED__C,
            QUANTITY_ISSUED__C,
            NAME,
                        COMPONENT_STATUS__C,
                        COALESCE(BACKFLUSH__C, FALSE) AS BACKFLUSH__C
        FROM WORK_ORDER_COMPONENTS__C
        WHERE WORK_ORDERID__C = ?
          AND ISDELETED = FALSE
        ORDER BY NAME ASC;

    c_inventory CURSOR FOR
        SELECT 
            ID,
            QUANTITY__C,
            LOT_NO__C,
            SERIAL_NO__C,
            LOT_EXPIRATION_DATE__C,
            LOCATION__C,
            NAME
        FROM INVENTORY_ITEM_BY_LOCATION__C
        WHERE ITEM_NO__C    = ?
          AND DIVISION__C   = ?
          AND QUANTITY__C   > 0
          AND ISDELETED     = FALSE
          AND (? IS NULL 
               OR PROJECT__C IS NULL 
               OR PROJECT__C = ?)
        ORDER BY 
            LOT_EXPIRATION_DATE__C ASC NULLS LAST,
            LOCATION__C ASC NULLS LAST,
            QUANTITY__C DESC;

BEGIN
    -- =========================================================================
    -- 0. Initialise
    -- =========================================================================
    v_now := CURRENT_TIMESTAMP();

    -- =========================================================================
    -- 1. PRECONDITION: Work Order must exist and be active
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
    -- 2. PRECONDITION: Status allows picklist generation
    -- =========================================================================
    IF (v_wo_status NOT IN (''Allocated'', ''Ready for activity'')) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''INVALID_STATUS'',
            ''message'',    ''Work Order '' || v_wo_number || '' has status "'' || v_wo_status 
                          || ''". Picklist generation is only allowed for Allocated or Ready for activity work orders.''
        );
    END IF;

    -- =========================================================================
    -- 3. PRECONDITION: Work Order is not Closed
    -- =========================================================================
    IF (v_wo_closed = TRUE) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''WO_CLOSED'',
            ''message'',    ''Work Order '' || v_wo_number || '' is closed. Picklist generation is not permitted.''
        );
    END IF;

    -- =========================================================================
    -- 4. PRECONDITION: Work Order Type permits picklist
    -- =========================================================================
    IF (v_wo_type = ''Labor-Only'') THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',              TRUE,
            ''work_order_id'',        v_wo_id,
            ''work_order_number'',    v_wo_number,
            ''work_order_type'',      v_wo_type,
            ''picklist_header_id'',   NULL,
            ''picklist_lines_created'', 0,
            ''shortage_lines'',       0,
            ''message'',              ''Labor-Only work order — picklist generation is not applicable.''
        );
    END IF;

    -- =========================================================================
    -- 4b. PRECONDITION: Parent Item exists and is active
    -- =========================================================================
    IF (v_wo_parent_item_id IS NULL) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''NO_PARENT_ITEM'',
            ''message'',    ''Work Order '' || v_wo_number || '' does not have a Parent Item assigned.''
        );
    END IF;

    SELECT COUNT(*)
    INTO :v_exists
    FROM ITEM__C
    WHERE ID        = :v_wo_parent_item_id
      AND ISDELETED = FALSE;

    IF (v_exists = 0) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''PARENT_ITEM_NOT_FOUND'',
            ''message'',    ''Parent Item ID '' || v_wo_parent_item_id || '' does not exist or is deleted.''
        );
    END IF;

    SELECT NAME, IS_ACTIVE__C, DIVISION__C
    INTO :v_parent_item_name, :v_parent_item_active, :v_parent_item_division
    FROM ITEM__C
    WHERE ID        = :v_wo_parent_item_id
      AND ISDELETED = FALSE;

    IF (v_parent_item_active = FALSE) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''PARENT_ITEM_INACTIVE'',
            ''message'',    ''Parent Item "'' || v_parent_item_name || ''" is inactive.''
        );
    END IF;

    -- =========================================================================
    -- PRECONDITION: Division validation
    -- =========================================================================
    IF (v_parent_item_division IS NULL) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''NO_ITEM_DIVISION'',
            ''message'',    ''Parent Item "'' || v_parent_item_name || ''" does not have a Division assigned.''
        );
    END IF;

    SELECT COUNT(*)
    INTO :v_exists
    FROM DIVISION__C
    WHERE ID        = :v_parent_item_division
      AND ISDELETED = FALSE;

    IF (v_exists = 0) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''DIVISION_NOT_FOUND'',
            ''message'',    ''Division ID '' || v_parent_item_division 
                          || '' assigned to Parent Item "'' || v_parent_item_name 
                          || ''" does not exist or is deleted.''
        );
    END IF;

    SELECT ID, NAME, IS_ACTIVE__C
    INTO :v_division_id, :v_division_name, :v_division_active
    FROM DIVISION__C
    WHERE ID        = :v_parent_item_division
      AND ISDELETED = FALSE;

    IF (v_division_active = FALSE) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''DIVISION_INACTIVE'',
            ''message'',    ''Division "'' || v_division_name || ''" is inactive. ''
                          || ''Picklist generation cannot proceed against an inactive division.''
        );
    END IF;

    -- =========================================================================
    -- 5. PRECONDITION: Work Order Components must have been extracted
    -- =========================================================================
    SELECT COUNT(*)
    INTO :v_component_count
    FROM WORK_ORDER_COMPONENTS__C
    WHERE WORK_ORDERID__C = :v_wo_id
      AND ISDELETED       = FALSE;

    IF (v_component_count = 0) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''NO_COMPONENTS'',
            ''message'',    ''Work Order '' || v_wo_number || '' has no extracted components. ''
                          || ''Run Extract Work Order Components before generating a picklist.''
        );
    END IF;

    -- =========================================================================
    -- 6. PRECONDITION: Picklist must not already exist
    -- =========================================================================
    SELECT COUNT(*)
    INTO :v_existing_picklist
    FROM PICKLIST_HEADER__C
    WHERE WORK_ORDER_ID__C = :v_wo_id
      AND ISDELETED        = FALSE;

    IF (v_existing_picklist > 0) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''PICKLIST_EXISTS'',
            ''message'',    ''Work Order '' || v_wo_number || '' already has '' || v_existing_picklist 
                          || '' picklist(s). Regeneration is not permitted.''
        );
    END IF;

    -- =========================================================================
    -- Resolve default Work Center from first WO Operation (if any)
    -- =========================================================================
    SELECT COUNT(*)
    INTO :v_exists
    FROM WORK_ORDER_OPERATION__C
    WHERE WORK_ORDER_ID__C    = :v_wo_id
      AND ISDELETED           = FALSE
      AND OPERATION_ACTIVE__C = TRUE
      AND WORK_CENTER_ID__C   IS NOT NULL;

    IF (v_exists > 0) THEN
        SELECT WORK_CENTER_ID__C
        INTO :v_default_work_center
        FROM WORK_ORDER_OPERATION__C
        WHERE WORK_ORDER_ID__C    = :v_wo_id
          AND ISDELETED           = FALSE
          AND OPERATION_ACTIVE__C = TRUE
          AND WORK_CENTER_ID__C   IS NOT NULL
        ORDER BY OPERATION_NUMBER__C ASC
        LIMIT 1;
    END IF;

    -- =========================================================================
    -- BEGIN TRANSACTION
    -- =========================================================================
    BEGIN TRANSACTION;

    -- =========================================================================
    -- Create Picklist Header
    -- =========================================================================
    v_picklist_uniq_id := REPLACE(UUID_STRING(), ''-'', '''');
    v_picklist_uniq_id := SUBSTRING(v_picklist_uniq_id, 1, 18);

    INSERT INTO PICKLIST_HEADER__C (
        ISDELETED,
        NAME,
        CREATEDDATE,
        CREATEDBYID,
        LASTMODIFIEDDATE,
        LASTMODIFIEDBYID,
        SYSTEMMODSTAMP,
        PICKLIST_DATE__C,
        INCLUDE_BACKFLUSH_COMPONENTS__C,
        STATUS__C,
        WORK_ORDER_ID__C,
        UNIQ_ID__C
    )
    VALUES (
        FALSE,
        ''PL-'' || :v_wo_number,
        :v_now,
        ''SYSTEM'',
        :v_now,
        ''SYSTEM'',
        :v_now,
        :v_now,
        :P_INCLUDE_BACKFLUSH_COMPONENTS,
        ''Open'',
        :v_wo_id,
        :v_picklist_uniq_id
    );

        SELECT ID
        INTO :v_picklist_header_id
        FROM PICKLIST_HEADER__C
        WHERE UNIQ_ID__C = :v_picklist_uniq_id;
          
    -- =========================================================================
    -- [FIX-15] Open component cursor with USING — bind v_wo_id to ?
    -- =========================================================================
    OPEN c_components USING (v_wo_id);

    FOR comp_rec IN c_components DO

                v_comp_row_id       := comp_rec.ID;
        v_comp_item_id      := comp_rec.INVENTORY_ITEMID__C;
                v_comp_backflush    := comp_rec.BACKFLUSH__C;

        -- Check component item exists
        SELECT COUNT(*)
        INTO :v_exists
        FROM ITEM__C
        WHERE ID = :v_comp_item_id
          AND ISDELETED = FALSE;
        
        IF (v_exists = 0) THEN
            CONTINUE;
        END IF;

        v_comp_qty_required := COALESCE(comp_rec.QTY_REQUIRED__C, 0);
        v_comp_qty_issued   := COALESCE(comp_rec.QUANTITY_ISSUED__C, 0);
        v_comp_name         := comp_rec.NAME;
        v_comp_status       := comp_rec.COMPONENT_STATUS__C;

        -- Fetch item attributes separately
                SELECT LOT_CONTROLLED__C, SERIAL_CONTROLLED__C, ITEM_CATEGORY__C, IS_ACTIVE__C
                INTO :v_lot_controlled, :v_serial_controlled, :v_item_category, :v_item_active
        FROM ITEM__C
        WHERE ID        = :v_comp_item_id
          AND ISDELETED = FALSE;

        v_lot_controlled    := COALESCE(v_lot_controlled, FALSE);
        v_serial_controlled := COALESCE(v_serial_controlled, FALSE);

        -- =================================================================
        -- Filter: Skip inactive items
        -- =================================================================
        IF (v_item_active = FALSE) THEN
            v_skipped_inactive := v_skipped_inactive + 1;
            IF (v_skipped_inactive_names != '''') THEN
                v_skipped_inactive_names := v_skipped_inactive_names || '', '';
            END IF;
            v_skipped_inactive_names := v_skipped_inactive_names || v_comp_name;
            CONTINUE;
        END IF;

        -- =================================================================
        -- Filter: Exclude backflush components unless explicitly requested
        -- =================================================================
        IF (COALESCE(:P_INCLUDE_BACKFLUSH_COMPONENTS, FALSE) = FALSE
            AND COALESCE(v_comp_backflush, FALSE) = TRUE) THEN
            CONTINUE;
        END IF;

        -- =================================================================
        -- Filter: Skip closed components
        -- =================================================================
        IF (v_comp_status = ''Closed'') THEN
            CONTINUE;
        END IF;

        -- =================================================================
        -- Filter: Rework WO — exclude parent item component
        -- =================================================================
        IF (v_wo_type = ''Rework'' AND v_comp_item_id = v_wo_parent_item_id) THEN
            CONTINUE;
        END IF;

        -- =================================================================
        -- Filter: Disassembly WO — consumable / auxiliary only
        -- =================================================================
        IF (v_wo_type = ''Disassembly'') THEN
            IF (v_item_category NOT IN (''Consumable'', ''Auxiliary'')) THEN
                CONTINUE;
            END IF;
        END IF;

        -- =================================================================
        -- Calculate Pick Quantity
        -- =================================================================
        v_pick_qty := v_comp_qty_required - v_comp_qty_issued;

        IF (v_pick_qty <= 0) THEN
            CONTINUE;
        END IF;

        -- =================================================================
        -- [FIX-15] Open inventory cursor with USING — bind parameters:
        --   ?1 = v_comp_item_id       (ITEM_NO__C)
        --   ?2 = v_parent_item_division (DIVISION__C)
        --   ?3 = v_wo_project_id       (IS NULL check)
        --   ?4 = v_wo_project_id       (= comparison)
        -- =================================================================
        v_pick_remaining := v_pick_qty;

        OPEN c_inventory USING (v_comp_item_id, v_parent_item_division, v_wo_project_id, v_wo_project_id);

        FOR inv_rec IN c_inventory DO

            IF (v_pick_remaining <= 0) THEN
                CONTINUE;
            END IF;

            v_inv_loc_id   := inv_rec.ID;
            v_inv_qty      := inv_rec.QUANTITY__C;
            v_inv_lot      := inv_rec.LOT_NO__C;
            v_inv_serial   := inv_rec.SERIAL_NO__C;
            v_inv_expiry   := inv_rec.LOT_EXPIRATION_DATE__C;
            v_inv_location := inv_rec.LOCATION__C;
            v_inv_loc_name := inv_rec.NAME;

            -- Serial-controlled: one line per serial, qty = 1
            IF (v_serial_controlled = TRUE AND v_inv_serial IS NOT NULL) THEN
                v_line_pick_qty := 1;
            ELSE
                IF (v_inv_qty >= v_pick_remaining) THEN
                    v_line_pick_qty := v_pick_remaining;
                ELSE
                    v_line_pick_qty := v_inv_qty;
                END IF;
            END IF;

            -- Build line name with available qty metadata
            v_line_name := v_comp_name || '' @ '' || COALESCE(v_inv_loc_name, ''Unknown'')
                           || '' [Avail: '' || v_inv_qty::VARCHAR || '']'';

            INSERT INTO PICKLIST_LINE__C (
                ISDELETED,
                NAME,
                CREATEDDATE,
                CREATEDBYID,
                LASTMODIFIEDDATE,
                LASTMODIFIEDBYID,
                SYSTEMMODSTAMP,
                PICKLIST_ID__C,
                COMPONENT_ITEM_ID__C,
                WORK_ORDER_COMPONENT_ID__C,
                PICK_QUANTITY__C,
                INVENTORY_LOCATION_ID__C,
                LOT_REQUIRED__C,
                SERIAL_REQUIRED__C,
                WORK_CENTER_ID__C
            )
            VALUES (
                FALSE,
                :v_line_name,
                :v_now,
                ''SYSTEM'',
                :v_now,
                ''SYSTEM'',
                :v_now,
                :v_picklist_header_id,
                :v_comp_item_id,
                :v_comp_row_id,
                :v_line_pick_qty,
                :v_inv_loc_id,
                :v_lot_controlled,
                :v_serial_controlled,
                :v_default_work_center
            );

            v_pick_remaining      := v_pick_remaining - v_line_pick_qty;
            v_picklist_line_count := v_picklist_line_count + 1;

        END FOR; -- inventory

        CLOSE c_inventory;

        -- =================================================================
        -- Shortage handling: create line with NULL location
        -- =================================================================
        IF (v_pick_remaining > 0) THEN

            v_line_name := v_comp_name || '' @ UNASSIGNED [Shortage: '' 
                           || ROUND(v_pick_remaining, 6)::VARCHAR || '']'';

            INSERT INTO PICKLIST_LINE__C (
                ISDELETED,
                NAME,
                CREATEDDATE,
                CREATEDBYID,
                LASTMODIFIEDDATE,
                LASTMODIFIEDBYID,
                SYSTEMMODSTAMP,
                PICKLIST_ID__C,
                COMPONENT_ITEM_ID__C,
                WORK_ORDER_COMPONENT_ID__C,
                PICK_QUANTITY__C,
                INVENTORY_LOCATION_ID__C,
                LOT_REQUIRED__C,
                SERIAL_REQUIRED__C,
                WORK_CENTER_ID__C
            )
            VALUES (
                FALSE,
                :v_line_name,
                :v_now,
                ''SYSTEM'',
                :v_now,
                ''SYSTEM'',
                :v_now,
                :v_picklist_header_id,
                :v_comp_item_id,
                :v_comp_row_id,
                :v_pick_remaining,
                NULL,
                :v_lot_controlled,
                :v_serial_controlled,
                :v_default_work_center
            );

            v_picklist_line_count := v_picklist_line_count + 1;
            v_shortage_line_count := v_shortage_line_count + 1;

        END IF;

    END FOR; -- components

    CLOSE c_components;

    -- =========================================================================
    -- Post-processing: Validate at least one line was created
    -- =========================================================================
    IF (v_picklist_line_count = 0) THEN
        ROLLBACK;

        LET v_msg VARCHAR := ''No eligible components found for picklist generation after applying ''
                              || ''type filters and quantity checks for Work Order '' || v_wo_number || ''.'';
        IF (v_skipped_inactive > 0) THEN
            v_msg := v_msg || '' '' || v_skipped_inactive::VARCHAR 
                     || '' inactive component(s) skipped: ['' || v_skipped_inactive_names || ''].'';
        END IF;

        RETURN OBJECT_CONSTRUCT(
            ''success'',                      FALSE,
            ''error_code'',                   ''NO_ELIGIBLE_COMPONENTS'',
            ''components_skipped_inactive'',  v_skipped_inactive,
            ''message'',                      v_msg
        );
    END IF;

    -- =========================================================================
    -- Update Work Order Status
    -- =========================================================================
    UPDATE WORK_ORDER__C
    SET STATUS__C        = ''Pick List records generated'',
        LASTMODIFIEDDATE = :v_now
    WHERE ID = :v_wo_id;

    -- =========================================================================
    -- COMMIT TRANSACTION
    -- =========================================================================
    COMMIT;

    -- =========================================================================
    -- Return success response
    -- =========================================================================
    RETURN OBJECT_CONSTRUCT(
        ''success'',                      TRUE,
        ''work_order_id'',                v_wo_id,
        ''work_order_number'',            v_wo_number,
        ''work_order_type'',              v_wo_type,
        ''division'',                     v_division_name,
        ''picklist_header_id'',           v_picklist_header_id,
        ''picklist_status'',              ''Open'',
        ''picklist_lines_created'',       v_picklist_line_count,
        ''shortage_lines'',               v_shortage_line_count,
        ''default_work_center_id'',       v_default_work_center,
        ''components_skipped_inactive'',  v_skipped_inactive,
        ''skipped_inactive_names'',       CASE WHEN v_skipped_inactive > 0 
                                             THEN v_skipped_inactive_names 
                                             ELSE NULL END,
        ''message'',                      ''Successfully generated picklist with '' || v_picklist_line_count 
                                        || '' line(s) for Work Order '' || v_wo_number || ''.''
                                        || CASE WHEN v_shortage_line_count > 0 
                                                THEN '' Warning: '' || v_shortage_line_count::VARCHAR 
                                                     || '' shortage line(s) with unassigned locations.''
                                                ELSE '''' END
                                        || CASE WHEN v_skipped_inactive > 0 
                                                THEN '' Warning: '' || v_skipped_inactive::VARCHAR 
                                                     || '' inactive component(s) skipped: ['' 
                                                     || v_skipped_inactive_names || ''].''
                                                ELSE '''' END
    );

EXCEPTION
    WHEN STATEMENT_ERROR THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''STATEMENT_ERROR'',
            ''message'',    ''SQL error during picklist generation: '' || SQLERRM,
            ''sqlstate'',   SQLSTATE
        );
    WHEN EXPRESSION_ERROR THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''EXPRESSION_ERROR'',
            ''message'',    ''Expression error during picklist generation: '' || SQLERRM,
            ''sqlstate'',   SQLSTATE
        );
    WHEN OTHER THEN
        ROLLBACK;
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''UNEXPECTED_ERROR'',
            ''message'',    ''Unexpected error during picklist generation: '' || SQLERRM,
            ''sqlstate'',   SQLSTATE
        );
END;
';