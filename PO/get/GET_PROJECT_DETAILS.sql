CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.GET_PROJECT_DETAILS("P_DIVISION_ID" VARCHAR, "P_PROJECT_INPUT" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '

DECLARE

V_DIVISION_ID      VARCHAR;
V_PROJECT_INPUT    VARCHAR;
V_DIVISION_COUNT   NUMBER;

/* Project fields */
V_PROJECT_ID       VARCHAR;
V_PROJECT_NAME     VARCHAR;
V_PROJECT_CODE     VARCHAR;
V_PROJECT_DESC     VARCHAR;
V_IS_DELETED       BOOLEAN;

BEGIN

/* =========================
   CLEAN INPUTS
========================= */

V_DIVISION_ID   := UPPER(TRIM(P_DIVISION_ID));
V_PROJECT_INPUT := UPPER(TRIM(P_PROJECT_INPUT));

IF (V_DIVISION_ID IS NULL OR V_DIVISION_ID = '''') THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''INVALID_DIVISION'',
            ''message'',''Division ID cannot be empty''
        )
    );
END IF;

IF (V_PROJECT_INPUT IS NULL OR V_PROJECT_INPUT = '''') THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''INVALID_PROJECT'',
            ''message'',''Project name or code cannot be empty''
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
   STRICT PROJECT MATCH
========================= */

SELECT
    ID,
    NAME,
    PROJECT_CODE__C,
    DESCRIPTION__C,
    ISDELETED
INTO
    :V_PROJECT_ID,
    :V_PROJECT_NAME,
    :V_PROJECT_CODE,
    :V_PROJECT_DESC,
    :V_IS_DELETED
FROM PROJECT__C
WHERE DIVISION__C = :V_DIVISION_ID
AND (
        UPPER(TRIM(NAME)) = :V_PROJECT_INPUT
     OR UPPER(TRIM(PROJECT_CODE__C)) = :V_PROJECT_INPUT
    )
AND ISDELETED = FALSE;


/* =========================
   PROJECT NOT FOUND / MISMATCH
========================= */

IF (V_PROJECT_ID IS NULL) THEN
    RETURN TO_JSON(
        OBJECT_CONSTRUCT(
            ''status'',''ERROR'',
            ''exception'',''PROJECT_MISMATCH'',
            ''message'',''Project does not belong to the provided division''
        )
    );
END IF;


/* =========================
   SUCCESS RESPONSE
========================= */

RETURN TO_JSON(
    OBJECT_CONSTRUCT(
        ''status'',''SUCCESS'',
        ''data'', OBJECT_CONSTRUCT(
            ''division_id'', V_DIVISION_ID,
            ''project_id'', V_PROJECT_ID,
            ''project_name'', V_PROJECT_NAME,
            ''project_code'', V_PROJECT_CODE,
            ''description'', V_PROJECT_DESC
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