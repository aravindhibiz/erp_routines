CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.GET_LOCATION_DETAILS("P_DIVISION_ID" VARCHAR, "P_LOCATION_NAME" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '

DECLARE

/* Cleaned input */
V_DIVISION_ID        VARCHAR;
V_LOCATION_NAME      VARCHAR;

/* Validation */
V_DIVISION_COUNT     NUMBER;

/* Location fields */
V_LOCATION_ID        VARCHAR;
V_LOCATION_TYPE      VARCHAR;
V_LOCATION_ISDELETED BOOLEAN;

/* Inventory result */
V_INVENTORY_RESULT   VARIANT;

BEGIN

/* =========================
   CLEAN INPUT
========================= */

V_DIVISION_ID := UPPER(TRIM(P_DIVISION_ID));
V_LOCATION_NAME := UPPER(TRIM(P_LOCATION_NAME));

IF (V_DIVISION_ID IS NULL OR V_DIVISION_ID = '''') THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''INVALID_DIVISION'',
            ''message'',''Division ID cannot be empty''
        )
    );
END IF;

IF (V_LOCATION_NAME IS NULL OR V_LOCATION_NAME = '''') THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''INVALID_LOCATION'',
            ''message'',''Location name cannot be empty''
        )
    );
END IF;


/* =========================
   VALIDATE DIVISION EXISTS
========================= */

SELECT COUNT(*)
INTO :V_DIVISION_COUNT
FROM DIVISION__C
WHERE ID = :V_DIVISION_ID
AND ISDELETED = FALSE;

IF (V_DIVISION_COUNT = 0) THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''DIVISION_NOT_FOUND'',
            ''message'',''Invalid or deleted division ID''
        )
    );
END IF;


/* =========================
   FETCH LOCATION
========================= */

SELECT
    ID,
    LOCATION_TYPE__C,
    ISDELETED
INTO
    :V_LOCATION_ID,
    :V_LOCATION_TYPE,
    :V_LOCATION_ISDELETED
FROM LOCATION_ID__C
WHERE DIVISION_ID__C = :V_DIVISION_ID
AND UPPER(TRIM(NAME)) = :V_LOCATION_NAME
AND ISDELETED = FALSE;


/* LOCATION NOT FOUND */

IF (V_LOCATION_ID IS NULL) THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''LOCATION_NOT_FOUND'',
            ''message'',''Location not found for given division''
        )
    );
END IF;


/* =========================
   FETCH INVENTORY ITEMS
========================= */

SELECT ARRAY_AGG(
           OBJECT_CONSTRUCT(
               ''inventory_id'', I.ID,
               ''item_id'', I.ITEM_NO__C,
               ''project_id'', I.PROJECT__C,
               ''quantity'', I.QUANTITY__C,
               ''lot_no'', I.LOT_NO__C,
               ''serial_no'', I.SERIAL_NO__C,
               ''lot_expiration_date'', I.LOT_EXPIRATION_DATE__C,
               ''serial_status'', I.SERIAL_STATUS__C,
               ''site_id'', I.SITE_ID__C
           )
       )
INTO :V_INVENTORY_RESULT
FROM INVENTORY_ITEM_BY_LOCATION__C I
WHERE I.LOCATION__C = :V_LOCATION_ID
AND I.DIVISION__C = :V_DIVISION_ID
AND I.ISDELETED = FALSE;


/* =========================
   SUCCESS RESPONSE
========================= */

RETURN TO_JSON(
    OBJECT_CONSTRUCT(
        ''status'',''SUCCESS'',
        ''data'', OBJECT_CONSTRUCT(
            ''division_id'', V_DIVISION_ID,
            ''location_id'', V_LOCATION_ID,
            ''location_name'', V_LOCATION_NAME,
            ''location_type'', V_LOCATION_TYPE,
            ''inventory_items'', 
                COALESCE(V_INVENTORY_RESULT, ARRAY_CONSTRUCT())
        )
    )
);


/* =========================
   SYSTEM ERROR
========================= */

EXCEPTION
WHEN OTHER THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''SYSTEM_ERROR'',
            ''message'', SQLERRM
        )
    );

END;

';