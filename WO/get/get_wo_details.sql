CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.GET_WORK_ORDER_DETAILS("P_WO_INPUT" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '

DECLARE

V_INPUT VARCHAR;

V_ID VARCHAR;
V_NAME VARCHAR;
V_WORK_ORDER_NUMBER__C VARCHAR;
V_WORK_ORDER_TYPE__C VARCHAR;
V_STATUS__C VARCHAR;

V_QTY__C NUMBER(16,6);
V_QTY_REQUIRED__C NUMBER(16,6);
V_QUANTITY_ACCEPTED__C NUMBER(16,6);

V_DUE_DATE__C DATE;
V_WO_CLOSED__C BOOLEAN;

V_PARENT_ITEM__C VARCHAR;
V_SITE_ID__C VARCHAR;
V_PROJECT_ID__C VARCHAR;
V_DIVISION_ID__C VARCHAR;
V_INVENTORY_ITEM__C VARCHAR;

V_WORK_ORDER_TOTAL_COST__C NUMBER(12,2);

/* NEW FIELDS */
V_CLOSED_DATE__C DATE;
V_RELEASE_DATE__C DATE;
V_PRIORITY__C NUMBER(5,2);
V_START_DATE__C DATE;
V_ROUTING_ID__C VARCHAR;
V_BOM_ID__C VARCHAR;

V_RESULT VARCHAR;

BEGIN

BEGIN TRANSACTION;

-- CLEAN INPUT
V_INPUT := UPPER(TRIM(P_WO_INPUT));

-- VALIDATE INPUT
IF (V_INPUT IS NULL OR V_INPUT = '''') THEN

    ROLLBACK;

    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''INVALID_INPUT'',
            ''message'',''Work Order Name or number cannot be empty''
        )
    );

END IF;

-- FETCH WORK ORDER

SELECT
        ID,
        NAME,
        WORK_ORDER_NUMBER__C,
        WORK_ORDER_TYPE__C,
        STATUS__C,
        COALESCE(QTY_REQUIRED__C, QUANTITY_ORDERED__C),
        QTY_REQUIRED__C,
        QUANTITY_ACCEPTED__C,
        DUE_DATE__C,
        WO_CLOSED__C,
        PARENT_ITEM__C,
        SITE_ID__C,
        PROJECT_ID__C,
        DIVISION_ID__C,
        INVENTORY_ITEM__C,
        WORK_ORDER_TOTAL_COST__C,

        /* NEW FIELDS */
        CLOSED_DATE__C,
        RELEASE_DATE__C,
        PRIORITY__C,
        START_DATE__C,
        ROUTING_ID__C,
        BOM_ID__C

INTO
        :V_ID,
        :V_NAME,
        :V_WORK_ORDER_NUMBER__C,
        :V_WORK_ORDER_TYPE__C,
        :V_STATUS__C,
        :V_QTY__C,
        :V_QTY_REQUIRED__C,
        :V_QUANTITY_ACCEPTED__C,
        :V_DUE_DATE__C,
        :V_WO_CLOSED__C,
        :V_PARENT_ITEM__C,
        :V_SITE_ID__C,
        :V_PROJECT_ID__C,
        :V_DIVISION_ID__C,
        :V_INVENTORY_ITEM__C,
        :V_WORK_ORDER_TOTAL_COST__C,

        /* NEW FIELD VARIABLES */
        :V_CLOSED_DATE__C,
        :V_RELEASE_DATE__C,
        :V_PRIORITY__C,
        :V_START_DATE__C,
        :V_ROUTING_ID__C,
        :V_BOM_ID__C

FROM WORK_ORDER__C
WHERE (
        UPPER(TRIM(NAME)) = :V_INPUT
     OR UPPER(TRIM(WORK_ORDER_NUMBER__C)) = :V_INPUT
)
AND ISDELETED = FALSE
LIMIT 1;

-- NOT FOUND
IF (V_ID IS NULL) THEN

    ROLLBACK;

    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''WORK_ORDER_NOT_FOUND'',
            ''message'',''Work Order does not exist or is deleted.''
        )
    );

END IF;

-- SUCCESS RESPONSE

V_RESULT := TO_JSON(
    OBJECT_CONSTRUCT(
        ''status'',''SUCCESS'',
        ''data'', OBJECT_CONSTRUCT(
            ''work_order_id'', V_ID,
            ''work_order_name'', V_NAME,
            ''work_order_number'', V_WORK_ORDER_NUMBER__C,
            ''work_order_type'', V_WORK_ORDER_TYPE__C,
            ''status'', V_STATUS__C,
            ''quantity'', V_QTY__C,
            ''quantity_required'', V_QTY_REQUIRED__C,
            ''quantity_accepted__c'', V_QUANTITY_ACCEPTED__C,
            ''due_date'', V_DUE_DATE__C,
            ''wo_closed'', V_WO_CLOSED__C,
            ''parent_item'', V_PARENT_ITEM__C,
            ''site_id'', V_SITE_ID__C,
            ''project_id__c'', V_PROJECT_ID__C,
            ''division_id'', V_DIVISION_ID__C,
            ''inventory_item'', V_INVENTORY_ITEM__C,
            ''wo_total_cost'', V_WORK_ORDER_TOTAL_COST__C,

            /* NEW RESPONSE FIELDS */
            ''closed_date'', V_CLOSED_DATE__C,
            ''release_date'', V_RELEASE_DATE__C,
            ''priority'', V_PRIORITY__C,
            ''start_date'', V_START_DATE__C,
            ''routing_id'', V_ROUTING_ID__C,
            ''bom_id'', V_BOM_ID__C
        )
    )
);

COMMIT;

RETURN :V_RESULT;

EXCEPTION
WHEN OTHER THEN

    ROLLBACK;

    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''SYSTEM_ERROR'',
            ''message'', SQLERRM
        )
    );

END;

';