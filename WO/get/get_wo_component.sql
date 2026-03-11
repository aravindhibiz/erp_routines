CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.GET_WORK_ORDER_COMPONENT_DETAILS("P_WO_INPUT" VARCHAR, "P_COMPONENT_NAME" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '

DECLARE

V_INPUT VARCHAR;
V_RESULT VARCHAR;
V_QTY_REQUIRED NUMBER;
V_QUANTITY_ISSUED NUMBER;
V_QUANTITY_REMAINING NUMBER;
V_QUANTITY_ALLOCATED NUMBER;
V_INVENTORY_ITEMID VARCHAR;
V_ID VARCHAR;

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
   FETCH Work Order
   (NAME OR Order Number)
========================= */

SELECT
        ID, QTY_REQUIRED__C, QUANTITY_ISSUED__C, QUANTITY_REMAINING__C,
        QUANTITY_ALLOCATED__C, INVENTORY_ITEMID__C
INTO
        :V_ID,
        :V_QTY_REQUIRED,
        :V_QUANTITY_ISSUED,
        :V_QUANTITY_REMAINING,
        :V_QUANTITY_ALLOCATED,
        :V_INVENTORY_ITEMID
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
            ''inventory_item'', V_INVENTORY_ITEMID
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