CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.EXTRACT_WORK_ORDER_OPERATIONS("P_WORK_ORDER_IDENTIFIER" VARCHAR)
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

    -- Routing attributes
    v_routing_id            VARCHAR;
    v_routing_revision      VARCHAR;

    -- Processing variables
    v_operation_count       INTEGER DEFAULT 0;
    v_existing_count        INTEGER DEFAULT 0;
    v_now                   TIMESTAMP_TZ(9);

    -- Row-level variables for cursor
    v_routing_op_id         VARCHAR;
    v_op_number             NUMBER(10,0);
    v_op_type               VARCHAR;
    v_work_center_id        VARCHAR;
    v_setup_time            NUMBER(16,6);
    v_runtime               NUMBER(16,6);
    v_std_run_hours         NUMBER(16,6);
    v_std_machine_hours     NUMBER(16,6);
    v_machine_type          VARCHAR;
    v_schedule_type         VARCHAR;
    v_machine_number        VARCHAR;
    v_wc_name               VARCHAR;
    v_wc_status             VARCHAR;

    -- Loop control (WHILE-based iteration)
    v_op_ids                ARRAY;
    v_loop_idx              INTEGER DEFAULT 0;

    -- Generated values
    v_op_name               VARCHAR;
    
    V_RESPONSE_JSON         VARCHAR;
    V_PARSED_JSON           VARIANT;
    V_STATUS                VARCHAR;
    V_MESSAGE               VARCHAR;
    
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
    -- 3. PRECONDITION: Work Order is not Closed or Fully Completed
    -- =========================================================================
    IF (v_wo_closed = TRUE) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''WO_CLOSED'',
            ''message'',    ''Work Order '' || v_wo_number || '' is closed. Operation extraction is not permitted.''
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

    SELECT NAME, IS_ACTIVE__C
    INTO :v_parent_item_name, :v_parent_item_active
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
            ''message'',    ''Work Order Type "'' || v_wo_type || ''" is not supported for operation extraction.''
        );
    END IF;

    -- =========================================================================
    -- 6. PRECONDITION: Operations must not already be extracted (idempotency)
    -- =========================================================================
    SELECT COUNT(*)
    INTO :v_existing_count
    FROM WORK_ORDER_OPERATION__C
    WHERE WORK_ORDER_ID__C = :v_wo_id
      AND ISDELETED        = FALSE;

    IF (v_existing_count > 0) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''ALREADY_EXTRACTED'',
            ''message'',    ''Work Order '' || v_wo_number || '' already has '' || v_existing_count 
                          || '' operation(s). Extraction is not permitted on an already-extracted Work Order.''
        );
    END IF;

    -- =========================================================================
    -- STEP 1: Resolve applicable Routing
    --         Find the most recent effective routing for the Parent Item
    -- =========================================================================
    SELECT ID, REVISION__C
INTO :v_routing_id, :v_routing_revision
FROM
(
    SELECT ID, REVISION__C
        FROM ROUTING_MASTER__C
    WHERE INVENTORY_ITEM__C = :v_wo_parent_item_id
      AND IS_ACTIVE__C      = TRUE
            AND ISDELETED         = FALSE
            AND (:v_wo_site_id IS NULL OR SITE_ID__C IS NULL OR SITE_ID__C = :v_wo_site_id)
      AND (EFFECTIVE_FROM__C IS NULL OR EFFECTIVE_FROM__C <= :v_wo_due_date)
      AND (EFFECTIVE_TO__C   IS NULL OR EFFECTIVE_TO__C   >= :v_wo_due_date)
    ORDER BY EFFECTIVE_FROM__C DESC NULLS LAST
    LIMIT 1
);

    -- Handle missing routing based on WO Type
    IF (v_routing_id IS NULL) THEN
        IF (v_wo_type = ''Standard'') THEN
            -- Standard WOs require a routing
            RETURN OBJECT_CONSTRUCT(
                ''success'',    FALSE,
                ''error_code'', ''ROUTING_NOT_FOUND'',
                ''message'',    ''No active routing found for Parent Item "'' || v_parent_item_name 
                              || ''" effective for date '' || v_wo_due_date::VARCHAR 
                              || ''. A routing is required for Standard work orders.''
            );
        ELSE
            -- Rework / Refurbish / Disassembly / Labor-Only: routing is optional
            UPDATE WORK_ORDER__C
            SET STATUS__C        = ''Allocated'', 
            ROUTING_ID__C    = NULL,
            LASTMODIFIEDDATE = :v_now
            WHERE ID = :v_wo_id;

            RETURN OBJECT_CONSTRUCT(
                ''success'',              TRUE,
                ''work_order_id'',        v_wo_id,
                ''work_order_number'',    v_wo_number,
                ''work_order_type'',      v_wo_type,
                ''routing_id'',           NULL,
                ''operations_created'',   0,
                ''message'',              ''No routing found for '' || v_wo_type 
                                        || '' work order. Operations can be manually added.''
            );
        END IF;
    END IF;

    -- =========================================================================
    -- STEP 2 & 3 & 5 & 6: Iterate Routing Operations, validate, calculate,
    --                       and create WO Operation records
    --
    --  NOTE: Snowflake SQL scripting FOR-cursor rec.field access is unreliable.
    --        Pattern used: collect IDs into ARRAY, then SELECT INTO per row.
    -- =========================================================================
    SELECT ARRAY_AGG(ID)
INTO :v_op_ids
FROM (
    SELECT ID
    FROM ROUTING_OPERATION__C
    WHERE ROUTING_MASTERID__C = :v_routing_id
      AND ISDELETED           = FALSE
    ORDER BY OPERATION_NUMBER__C
);

    v_loop_idx := 0;

    WHILE (v_loop_idx < ARRAY_SIZE(v_op_ids)) DO

        v_routing_op_id := v_op_ids[v_loop_idx]::VARCHAR;
        v_loop_idx      := v_loop_idx + 1;

        -- Fetch all columns for this routing operation + its work center
        SELECT
            ro.OPERATION_NUMBER__C,
            ro.OPERATION_TYPE__C,
            ro.WORK_CENTERID__C,
            COALESCE(ro.SETUPTIME__C, 0),
            COALESCE(ro.RUNTIME__C, 0),
            COALESCE(ro.STANDARD_RUN_HOURS__C, 0),
            COALESCE(ro.STANDARD_MACHINE_HOURS__C, 0),
            ro.MACHINE_TYPE__C,
            ro.SCHEDULE_TYPE__C,
            ro.MACHINE_NUMBER__C,
            wc.NAME,
            wc.CENTER_STATUS__C
        INTO
            :v_op_number,
            :v_op_type,
            :v_work_center_id,
            :v_setup_time,
            :v_runtime,
            :v_std_run_hours,
            :v_std_machine_hours,
            :v_machine_type,
            :v_schedule_type,
            :v_machine_number,
            :v_wc_name,
            :v_wc_status
        FROM ROUTING_OPERATION__C ro
        LEFT JOIN WORK_CENTER__C wc
                        ON wc.ID = ro.WORK_CENTERID__C
                     AND wc.ISDELETED = FALSE
                WHERE ro.ID = :v_routing_op_id
                    AND ro.ISDELETED = FALSE;

        -- =================================================================
        -- STEP 2a: Validate Work Center exists and is active
        -- =================================================================
        IF (v_work_center_id IS NULL) THEN
            CONTINUE;  -- Skip operations without a work center
        END IF;

        IF (v_wc_status IS NULL OR UPPER(TRIM(v_wc_status)) != ''ACTIVE'') THEN
            CONTINUE;  -- Skip operations with inactive work center
        END IF;

        -- =================================================================
        -- STEP 3: Ensure all time values are non-negative
        -- =================================================================
        IF (v_setup_time < 0) THEN
            v_setup_time := 0;
        END IF;
        IF (v_std_run_hours < 0) THEN
            v_std_run_hours := 0;
        END IF;
        IF (v_std_machine_hours < 0) THEN
            v_std_machine_hours := 0;
        END IF;

        -- =================================================================
        -- STEP 6: Create Work Order Operation Record
        -- =================================================================

        v_op_name := ''OP '' || LPAD(v_op_number::VARCHAR, 4, ''0'')
                     || COALESCE('' - '' || v_wc_name, '''');

        INSERT INTO WORK_ORDER_OPERATION__C (
            ISDELETED,
            NAME,
            CREATEDDATE,
            CREATEDBYID,
            LASTMODIFIEDDATE,
            LASTMODIFIEDBYID,
            SYSTEMMODSTAMP,
            OPERATION_NUMBER__C,
            LABOR_HOURS_BOOKED__C,
            MACHINE_HOURS_BOOKED__C,
            RUN_STANDARD_HOURS__C,
            STANDARD_MACHINE_HOURS__C,
            RUN_TIME_TYPE__C,
            MACHINE_TYPE__C,
            SCHEDULE_TYPE__C,
            OPERATION_STATUS__C,
            OPERATION_DESCRIPTION__C,
            WORK_ORDER_ID__C,
            WORK_CENTER_ID__C,
            MACHINE_NUMBER__C,
            SETUP_HOUR__C,
            OPERATION_ACTIVE__C
        )
        VALUES (
            FALSE,
            :v_op_name,
            :v_now,
            ''SYSTEM'',
            :v_now,
            ''SYSTEM'',
            :v_now,
            :v_op_number,                    -- Operation Number (from routing)
            0,                              -- Labor Hours Booked (initialised)
            0,                              -- Machine Hours Booked (initialised)
            :v_std_run_hours,                -- Run Standard Hours (from routing)
            :v_std_machine_hours,            -- Standard Machine Hours (from routing)
            CASE
                WHEN :v_runtime > 0 THEN ''Run''
                ELSE NULL
            END,                            -- Run Time Type
            :v_machine_type,                 -- Machine Type (from routing)
            :v_schedule_type,                -- Schedule Type (from routing)
            ''Ready'',
            :v_op_type,
            :v_wo_id,                        -- Work Order reference
            :v_work_center_id,               -- Work Center reference
            :v_machine_number,               -- Machine Number (from routing)
            :v_setup_time,                   -- Setup Hours (from routing)
            TRUE                            -- Operation Active
        );

        v_operation_count := v_operation_count + 1;

    END WHILE;

    -- =========================================================================
    -- Post-processing validation
    -- =========================================================================
    IF (v_wo_type = ''Standard'' AND v_operation_count = 0) THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',    FALSE,
            ''error_code'', ''NO_ROUTING_OPERATIONS'',
            ''message'',    ''Routing "'' || v_routing_revision || ''" (ID: '' || v_routing_id 
                          || '') has no active operations with valid work centers. ''
                          || ''Cannot extract operations for Standard work order.''
        );
    END IF;

    -- =========================================================================
    -- STEP 7: Update Work Order last modified timestamp
    -- =========================================================================
    UPDATE WORK_ORDER__C
    SET STATUS__C        = ''Allocated'',
    ROUTING_ID__C    = :v_routing_id,
    LASTMODIFIEDDATE = :v_now
    WHERE ID = :v_wo_id;

    -- =========================================================================
    -- Return success response
    -- =========================================================================
    RETURN OBJECT_CONSTRUCT(
        ''success'',              TRUE,
        ''work_order_id'',        v_wo_id,
        ''work_order_number'',    v_wo_number,
        ''work_order_type'',      v_wo_type,
        ''parent_item'',          v_parent_item_name,
        ''routing_id'',           v_routing_id,
        ''routing_revision'',     v_routing_revision,
        ''operations_created'',   v_operation_count,
        ''message'',              ''Successfully extracted '' || v_operation_count 
                                || '' operation(s) for Work Order '' || v_wo_number || ''.''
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