CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.PUBLIC.GET_VENDOR_DETAILS("P_COMPANY_ID" VARCHAR, "P_VENDOR_INPUT" VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE

/* =========================
   INPUT
========================= */
V_COMPANY_INPUT      VARCHAR;
V_VENDOR_INPUT       VARCHAR;

/* =========================
   VENDOR FIELDS
========================= */
V_ID                         VARCHAR;
V_NAME                       VARCHAR;
V_VENDOR_NO                  VARCHAR;
V_STATUS                     VARCHAR;
V_CURRENCY_ID                VARCHAR;
V_CURRENCY_CODE              VARCHAR;
V_VENDOR_LEAD_TIME           NUMBER(16,6);
V_VENDOR_SHIP_LEAD_TIME      NUMBER(16,6);
V_DIRECT_MATERIAL            BOOLEAN;
V_INDIRECT_MATERIAL          BOOLEAN;
V_HOLD_FOR_PAYMENT           BOOLEAN;
V_TAX_EXEMPT                 BOOLEAN;
V_SERVICE_INDICATOR          BOOLEAN;
V_INACTIVE                   BOOLEAN;
V_PAYMENT_TERMS              VARCHAR;
V_VAT_CLASS                  VARCHAR;
V_VENDOR_LOCATION            VARCHAR;
V_VENDADDRESS                VARCHAR;

BEGIN

/* =========================
   CLEAN INPUT
========================= */

V_VENDOR_INPUT  := UPPER(TRIM(P_VENDOR_INPUT));

IF (P_COMPANY_ID IS NULL OR P_COMPANY_ID = '''') THEN
    RETURN TO_JSON(OBJECT_CONSTRUCT(
        ''status'',''ERROR'',
        ''exception'',''INVALID_COMPANY_INPUT'',
        ''message'',''Company identifier cannot be empty''
    ));
END IF;

IF (V_VENDOR_INPUT IS NULL OR V_VENDOR_INPUT = '''') THEN
    RETURN TO_JSON(OBJECT_CONSTRUCT(
        ''status'',''ERROR'',
        ''exception'',''INVALID_VENDOR_INPUT'',
        ''message'',''Vendor name or code cannot be empty''
    ));
END IF;


/* =========================
   FETCH VENDOR
========================= */


SELECT
    ID,
    NAME,
    VENDOR_NO__C,
    STATUS__C,
    CUSTCUR__C,
    CURRENCY_CODE__C,
    VENDOR_LEAD_TIME__C,
    VENDOR_SHIPMENT_LEAD_TIME__C,
    DIRECT_MATERIAL_INDICATOR__C,
    INDIRECT_MATERIAL_INDICATOR__C,
    HOLD_FOR_PAYMENT__C,
    TAX_EXEMPT__C,
    SERVICE_INDICATOR__C,
    PAYMENT_TERMS__C,
    VAT_CLASS__C,
    VENDORLOCATION__C,
    IS_ACTIVE__C,
    VENDOR_ADDRESS__C
INTO
    :V_ID,
    :V_NAME,
    :V_VENDOR_NO,
    :V_STATUS,
    :V_CURRENCY_ID,
    :V_CURRENCY_CODE,
    :V_VENDOR_LEAD_TIME,
    :V_VENDOR_SHIP_LEAD_TIME,
    :V_DIRECT_MATERIAL,
    :V_INDIRECT_MATERIAL,
    :V_HOLD_FOR_PAYMENT,
    :V_TAX_EXEMPT,
    :V_SERVICE_INDICATOR,
    :V_PAYMENT_TERMS,
    :V_VAT_CLASS,
    :V_VENDOR_LOCATION,
    :V_INACTIVE,
    :V_VENDADDRESS
FROM VENDOR__C
WHERE COMPANY__C = :P_COMPANY_ID
  AND (
        UPPER(TRIM(NAME)) = :V_VENDOR_INPUT
     OR UPPER(TRIM(VENDOR_NO__C)) = :V_VENDOR_INPUT
  )
LIMIT 1;


/* =========================
   VALIDATIONS
========================= */

IF (V_ID IS NULL) THEN
    RETURN TO_JSON(OBJECT_CONSTRUCT(
        ''status'',''ERROR'',
        ''exception'',''VENDOR_NOT_FOUND'',
        ''message'',''Vendor not found for specified Company''
    ));
END IF;

IF (V_INACTIVE = TRUE) THEN
    RETURN TO_JSON(OBJECT_CONSTRUCT(
        ''status'',''ERROR'',
        ''exception'',''VENDOR_INACTIVE'',
        ''message'',''Vendor record is not active''
    ));
END IF;


/* =========================
   SUCCESS RESPONSE
========================= */

RETURN TO_JSON(
    OBJECT_CONSTRUCT(
        ''status'',
            CASE WHEN V_INACTIVE THEN ''INACTIVE'' ELSE ''SUCCESS'' END,
        ''data'',
            OBJECT_CONSTRUCT(
                ''vendor_id'', V_ID,
                ''vendor_name'', V_NAME,
                ''vendor_no'', V_VENDOR_NO,
                ''status'', V_STATUS,
                ''currency_id'', V_CURRENCY_ID,
                ''currency_code'', V_CURRENCY_CODE,
                ''vendor_lead_time'', V_VENDOR_LEAD_TIME,
                ''shipment_lead_time'', V_VENDOR_SHIP_LEAD_TIME,
                ''direct_material_indicator'', V_DIRECT_MATERIAL,
                ''indirect_material_indicator'', V_INDIRECT_MATERIAL,
                ''hold_for_payment'', V_HOLD_FOR_PAYMENT,
                ''tax_exempt'', V_TAX_EXEMPT,
                ''service_indicator'', V_SERVICE_INDICATOR,
                ''payment_terms'', V_PAYMENT_TERMS,
                ''vat_class'', V_VAT_CLASS,
                ''vendor_location'', V_VENDOR_LOCATION,
                ''vendor_active'', V_INACTIVE,
                ''vendor_address'', V_VENDADDRESS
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