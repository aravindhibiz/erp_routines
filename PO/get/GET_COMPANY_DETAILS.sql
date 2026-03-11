CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.GET_COMPANY_DETAILS("P_COMPANY_INPUT" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '

DECLARE

/* Input */
V_INPUT               VARCHAR;

/* Company fields */
V_ID                  VARCHAR;
V_NAME                VARCHAR;
V_DESC                VARCHAR;
V_ACTIVE              BOOLEAN;
V_CURRENCY            VARCHAR;
V_CODE                VARCHAR;
V_ADDRESS_ID          VARCHAR;
V_ISDELETED           BOOLEAN;

/* Address fields */
V_ADDR1               VARCHAR;
V_ADDR2               VARCHAR;
V_ADDR3               VARCHAR;
V_CITY                VARCHAR;
V_STATE               VARCHAR;
V_COUNTRY             VARCHAR;
V_ZIP                 VARCHAR;
V_PHONE               VARCHAR;
V_EMAIL               VARCHAR;
V_WEBSITE             VARCHAR;

BEGIN

/* =========================
   CLEAN INPUT
========================= */

V_INPUT := UPPER(TRIM(P_COMPANY_INPUT));

IF (V_INPUT IS NULL OR V_INPUT = '''') THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''INVALID_INPUT'',
            ''message'',''Company name or code cannot be empty''
        )
    );
END IF;


/* =========================
   FETCH COMPANY (NAME OR CODE)
========================= */

SELECT
    ID,
    NAME,
    DESCRIPTION__C,
    IS_ACTIVE__C,
    CURRENCY__C,
    COMPANY_CODE__C,
    ISDELETED
INTO
    :V_ID,
    :V_NAME,
    :V_DESC,
    :V_ACTIVE,
    :V_CURRENCY,
    :V_CODE,
    :V_ISDELETED
FROM COMPANY__C
WHERE (
       UPPER(TRIM(NAME)) = :V_INPUT
    OR UPPER(TRIM(COMPANY_CODE__C)) = :V_INPUT
);


/* =========================
   VALIDATIONS
========================= */

IF (V_ID IS NULL) THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''COMPANY_NOT_FOUND'',
            ''message'',''Company not found''
        )
    );
END IF;

IF (V_ISDELETED = TRUE) THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''COMPANY_DELETED'',
            ''message'',''Company record is deleted''
        )
    );
END IF;


/* =========================
   FETCH ADDRESS (IF EXISTS)
========================= */

IF (V_ADDRESS_ID IS NOT NULL) THEN

    SELECT
        ADDR1__C,
        ADDR2__C,
        ADDR3__C,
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
        :V_ADDR3,
        :V_CITY,
        :V_STATE,
        :V_COUNTRY,
        :V_ZIP,
        :V_PHONE,
        :V_EMAIL,
        :V_WEBSITE
    FROM ADDRESS__C
    WHERE ID = :V_ADDRESS_ID;

END IF;


/* =========================
   SUCCESS RESPONSE
========================= */

RETURN TO_JSON(
    OBJECT_CONSTRUCT(
        ''status'', CASE WHEN V_ACTIVE THEN ''SUCCESS'' ELSE ''INACTIVE'' END,
        ''data'', OBJECT_CONSTRUCT(
            ''company_id'', V_ID,
            ''company_name'', V_NAME,
            ''company_code'', V_CODE,
            ''company_description'', V_DESC,
            ''currency_id'', V_CURRENCY,
            ''is_active'', V_ACTIVE,

            ''address'', OBJECT_CONSTRUCT(
                ''address1'', V_ADDR1,
                ''address2'', V_ADDR2,
                ''address3'', V_ADDR3,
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