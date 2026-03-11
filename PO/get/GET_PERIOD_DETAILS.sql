CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.GET_PERIOD_DETAILS("P_COMPANY_ID" VARCHAR, "P_TRANSACTION_DATE" DATE)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

V_TRANSACTION_DATE DATE;
V_COMPANY_ID VARCHAR;

V_PERIOD_ID VARCHAR;
V_GL_YEAR VARCHAR;

BEGIN

/* Assign input to variables */
V_TRANSACTION_DATE := P_TRANSACTION_DATE;
V_COMPANY_ID := UPPER(TRIM(P_COMPANY_ID));

/* Validate transaction date */
IF (V_TRANSACTION_DATE IS NULL) THEN
    RETURN TO_JSON(OBJECT_CONSTRUCT(
        ''status'',''ERROR'',
        ''exception'',''INVALID_TRANSACTION_DATE'',
        ''message'',''Transaction Date should be provided.''
    ));
END IF;

/* Validate company id */
IF (V_COMPANY_ID IS NULL OR V_COMPANY_ID = '''') THEN
    RETURN TO_JSON(OBJECT_CONSTRUCT(
        ''status'',''ERROR'',
        ''exception'',''INVALID_COMPANY_ID'',
        ''message'',''Company not found''
    ));
END IF;

/* Fetch period and fiscal year */
SELECT
    p.ID,
    p.FISCAL_YEAR__C
INTO
    V_PERIOD_ID,
    V_GL_YEAR
FROM GL_PERIOD__C p,
     GL_YEAR__C g
WHERE g.ID = p.FISCAL_YEAR__C
AND UPPER(g.COMPANY__C) = :V_COMPANY_ID
AND :V_TRANSACTION_DATE BETWEEN p.PERIOD_START_DATE__C AND p.PERIOD_END_DATE__C
;

/* Handle no data */
IF (V_PERIOD_ID IS NULL) THEN
    RETURN TO_JSON(OBJECT_CONSTRUCT(
        ''status'',''ERROR'',
        ''exception'',''PERIOD_NOT_FOUND'',
        ''message'',''Period not found''
    ));
END IF;

/* Success */
RETURN TO_JSON(
    OBJECT_CONSTRUCT(
        ''status'',''SUCCESS'',
        ''data'', OBJECT_CONSTRUCT(
            ''period_id'', V_PERIOD_ID,
            ''gl_year'', V_GL_YEAR
        )
    )
);

END;
';