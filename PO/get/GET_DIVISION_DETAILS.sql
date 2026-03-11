CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.GET_DIVISION_DETAILS("P_COMPANY_ID" VARCHAR, "P_DIVISION_INPUT" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

V_COMPANY_ID        VARCHAR;
V_DIVISION_INPUT    VARCHAR;

/* Validation */
V_COMPANY_COUNT     NUMBER;

/* Division fields */
V_DIV_ID            VARCHAR;
V_DIV_NAME          VARCHAR;
V_DIV_CODE          VARCHAR;
V_DIV_DESC          VARCHAR;
V_COST_METHOD       VARCHAR;
V_DIV_ACTIVE        BOOLEAN;
V_DIV_ADDRESS_ID    VARCHAR;

/* Address fields */
V_ADDR1             VARCHAR;
V_ADDR2             VARCHAR;
V_CITY              VARCHAR;
V_STATE             VARCHAR;
V_COUNTRY           VARCHAR;
V_ZIP               VARCHAR;
V_PHONE             VARCHAR;
V_EMAIL             VARCHAR;
V_WEBSITE           VARCHAR;

BEGIN

/* =========================
   CLEAN INPUTS
========================= */

V_COMPANY_ID     := UPPER(TRIM(P_COMPANY_ID));
V_DIVISION_INPUT := UPPER(TRIM(P_DIVISION_INPUT));

IF (V_COMPANY_ID IS NULL OR V_COMPANY_ID = '''') THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''INVALID_COMPANY'',
            ''message'',''Company ID cannot be empty''
        )
    );
END IF;

IF (V_DIVISION_INPUT IS NULL OR V_DIVISION_INPUT = '''') THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''INVALID_DIVISION'',
            ''message'',''Division name or code cannot be empty''
        )
    );
END IF;


/* =========================
   COMPANY VALIDATION
========================= */

SELECT COUNT(*)
INTO :V_COMPANY_COUNT
FROM COMPANY__C
WHERE ID = :V_COMPANY_ID
AND ISDELETED = FALSE;

IF (V_COMPANY_COUNT = 0) THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''COMPANY_NOT_FOUND'',
            ''message'',''Invalid or deleted company ID''
        )
    );
END IF;


/* =========================
   STRICT DIVISION MATCH
========================= */

SELECT
    ID,
    NAME,
    DIVISION_CODE__C,
    DESCRIPTION__C,
    COST_METHOD__C,
    IS_ACTIVE__C
INTO
    :V_DIV_ID,
    :V_DIV_NAME,
    :V_DIV_CODE,
    :V_DIV_DESC,
    :V_COST_METHOD,
    :V_DIV_ACTIVE
FROM DIVISION__C
WHERE COMPANY_ID__C = :V_COMPANY_ID
AND (
        UPPER(TRIM(NAME)) = :V_DIVISION_INPUT
     OR UPPER(TRIM(DIVISION_CODE__C)) = :V_DIVISION_INPUT
    )
AND ISDELETED = FALSE;


/* =========================
   DIVISION MISMATCH
========================= */

IF (V_DIV_ID IS NULL) THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''DIVISION_MISMATCH'',
            ''message'',''Division does not belong to the provided company''
        )
    );
END IF;


/* =========================
   FETCH ADDRESS
========================= */

IF (V_DIV_ADDRESS_ID IS NOT NULL) THEN

    SELECT
        ADDR1__C,
        ADDR2__C,
        CITY__C,
        STATEPROV__C,
        COUNTRY__C,
        ZIPCODE__C,
        PHONE__C,
        EMAIL__C,
        WEBSITE__C
    INTO
        :V_ADDR1,
        :V_ADDR2,
        :V_CITY,
        :V_STATE,
        :V_COUNTRY,
        :V_ZIP,
        :V_PHONE,
        :V_EMAIL,
        :V_WEBSITE
    FROM ADDRESS__C
    WHERE ID = :V_DIV_ADDRESS_ID;

END IF;


/* =========================
   SUCCESS / INACTIVE
========================= */

RETURN TO_JSON(
    OBJECT_CONSTRUCT(
        ''status'', CASE WHEN V_DIV_ACTIVE THEN ''SUCCESS'' ELSE ''INACTIVE'' END,
        ''data'', OBJECT_CONSTRUCT(
            ''company_id'', V_COMPANY_ID,
            ''division_id'', V_DIV_ID,
            ''division_name'', V_DIV_NAME,
            ''division_code'', V_DIV_CODE,
            ''description'', V_DIV_DESC,
            ''cost_method'', V_COST_METHOD,
            ''is_active'', V_DIV_ACTIVE,
            ''address'', OBJECT_CONSTRUCT(
                ''address_id'', V_DIV_ADDRESS_ID,
                ''address1'', V_ADDR1,
                ''address2'', V_ADDR2,
                ''city'', V_CITY,
                ''state'', V_STATE,
                ''country'', V_COUNTRY,
                ''zipcode'', V_ZIP,
                ''phone'', V_PHONE,
                ''email'', V_EMAIL,
                ''website'', V_WEBSITE
            )
        )
    )
);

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