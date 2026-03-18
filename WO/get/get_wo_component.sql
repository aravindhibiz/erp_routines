CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.GET_WORK_ORDER_COMPONENT_DETAILS("P_WO_INPUT" VARCHAR, "P_COMPONENT_NAME" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '

DECLARE

V_INPUT VARCHAR;
V_RESULT VARCHAR;

V_QTY_REQUIRED NUMBER(16,6);
V_QUANTITY_ISSUED NUMBER(16,6);
V_QUANTITY_REMAINING NUMBER(16,6);
V_QUANTITY_ALLOCATED NUMBER(16,6);
V_INVENTORY_ITEMID VARCHAR;
V_ID VARCHAR;

/* NEW VARIABLES */
V_QUANTITY_PER NUMBER(16,6);
V_COMPONENT_STATUS VARCHAR;
V_REQUIRED_DATE DATE;
V_OPERATION_NUMBER NUMBER(5,2);
V_BACKFLUSH BOOLEAN;
V_SCRAP_FACTOR NUMBER(5,2);
V_UOM VARCHAR;
V_SITE_ID VARCHAR;
V_PROJECT_ID VARCHAR;

BEGIN

BEGIN TRANSACTION;

/* =========================
   CLEAN INPUT
========================= */

V_INPUT := UPPER(TRIM(P_COMPONENT_NAME));


/* =========================
   VALIDATE INPUT
========================= */

IF (V_INPUT IS NULL OR V_INPUT = '''') THEN

    ROLLBACK;

    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''INVALID_INPUT'',
            ''message'',''Component Name cannot be empty''
        )
    );

END IF;


/* =========================
   FETCH COMPONENT
========================= */

SELECT
        ID,
        QTY_REQUIRED__C,
        QUANTITY_ISSUED__C,
        QUANTITY_REMAINING__C,
        QUANTITY_ALLOCATED__C,
        INVENTORY_ITEMID__C,

        /* NEW FIELDS */
        QUANTITY_PER__C,
        COMPONENT_STATUS__C,
        REQUIRED_DATE__C,
        OPERATION_NUMBER__C,
        BACKFLUSH__C,
        SCRAP_FACTOR__C,
        UOM__C,
        SITE_ID__C,
        PROJECT_ID__C

INTO
        :V_ID,
        :V_QTY_REQUIRED,
        :V_QUANTITY_ISSUED,
        :V_QUANTITY_REMAINING,
        :V_QUANTITY_ALLOCATED,
        :V_INVENTORY_ITEMID,

        /* NEW VARIABLES */
        :V_QUANTITY_PER,
        :V_COMPONENT_STATUS,
        :V_REQUIRED_DATE,
        :V_OPERATION_NUMBER,
        :V_BACKFLUSH,
        :V_SCRAP_FACTOR,
        :V_UOM,
        :V_SITE_ID,
        :V_PROJECT_ID

FROM WORK_ORDER_COMPONENTS__C
WHERE (
       UPPER(TRIM(NAME)) = :V_INPUT
)
AND WORK_ORDERID__C = :P_WO_INPUT;


/* =========================
   NOT FOUND
========================= */

IF (V_ID IS NULL) THEN

    ROLLBACK;

    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''COMPONENT_NAME_NOT_FOUND'',
            ''message'',''Component does not exist.''
        )
    );

END IF;


/* =========================
   SUCCESS RESPONSE
========================= */

V_RESULT := TO_JSON(
    OBJECT_CONSTRUCT(
        ''status'',''SUCCESS'',
        ''data'', OBJECT_CONSTRUCT(

            ''qty_required'', V_QTY_REQUIRED,
            ''qty_issued'', V_QUANTITY_ISSUED,
            ''qty_remaining'', V_QUANTITY_REMAINING,
            ''qty_allocated'', V_QUANTITY_ALLOCATED,
            ''inventory_item'', V_INVENTORY_ITEMID,

            /* NEW RETURN FIELDS */
            ''qty_per'', V_QUANTITY_PER,
            ''component_status'', V_COMPONENT_STATUS,
            ''required_date'', V_REQUIRED_DATE,
            ''operation_number'', V_OPERATION_NUMBER,
            ''backflush'', V_BACKFLUSH,
            ''scrap_factor'', V_SCRAP_FACTOR,
            ''uom'', V_UOM,
            ''site_id'', V_SITE_ID,
            ''project_id'', V_PROJECT_ID

        )
    )
);

COMMIT;

RETURN :V_RESULT;


/* =========================
   SYSTEM ERROR
========================= */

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