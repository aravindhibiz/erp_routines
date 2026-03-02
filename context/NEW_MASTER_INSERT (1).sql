INSERT INTO CURRENCY__C (
    ISDELETED,
    NAME,
    CREATEDDATE,
    CREATEDBYID,
    LASTMODIFIEDDATE,
    LASTMODIFIEDBYID,
    SYSTEMMODSTAMP,
    CURRENCY_CODE__C,
    DESCRIPTION__C,
    SALESFORCE_RECORD_ID
) VALUES

-- CURR000001
(FALSE, 'US Dollar',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(),
 'USD', 'United States Dollar', NULL),

-- CURR000002
(FALSE, 'Euro',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(),
 'EUR', 'Euro Member Countries', NULL),

-- CURR000003
(FALSE, 'Singapore Dollar',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(),
 'SGD', 'Singapore Dollar', NULL),

-- CURR000004
(FALSE, 'Indian Rupee',
 CURRENT_TIMESTAMP(), 'USR000004',
 CURRENT_TIMESTAMP(), 'USR000004',
 CURRENT_TIMESTAMP(),
 'INR', 'Indian Rupee', NULL),

-- CURR000005
(FALSE, 'Canadian Dollar',
 CURRENT_TIMESTAMP(), 'USR000005',
 CURRENT_TIMESTAMP(), 'USR000005',
 CURRENT_TIMESTAMP(),
 'CAD', 'Canadian Dollar', NULL);
 
 INSERT INTO UOM__C (
    ISDELETED,
    NAME,
    CREATEDDATE,
    CREATEDBYID,
    LASTMODIFIEDDATE,
    LASTMODIFIEDBYID,
    SYSTEMMODSTAMP,
    CODE__C,
    DESCRIPTION__C,
    TYPE__C,
    SALESFORCE_RECORD_ID
) VALUES

-- UOM000001
(FALSE, 'Each',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(),
 'EA', 'Individual unit', 'Quantity', NULL),

-- UOM000002
(FALSE, 'Kilogram',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(),
 'KG', 'Weight in kilograms', 'Weight', NULL),

-- UOM000003
(FALSE, 'Hour',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(),
 'HR', 'Time in hours', 'Time', NULL);
 
 INSERT INTO FOB_CODES__C (
    ISDELETED,
    NAME,
    CREATEDDATE,
    CREATEDBYID,
    LASTMODIFIEDDATE,
    LASTMODIFIEDBYID,
    SYSTEMMODSTAMP,
    FOB_CODE__C,
    DESCRIPTION__C,
    OWNER_TRANSFER_POINT__C,
    FREIGHT_RESPONSIBILITY__C,
    ISACTIVE__C,
    SALESFORCE_RECORD_ID
) VALUES

-- FOB000001
(FALSE, 'FOB Origin',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(),
 'FOB_ORIGIN', 'Ownership transfers at seller',
 'Seller Dock', 'Buyer', TRUE, NULL),

-- FOB000002
(FALSE, 'FOB Destination',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(),
 'FOB_DEST', 'Ownership transfers at buyer',
 'Buyer Dock', 'Seller', TRUE, NULL),

-- FOB000003
(FALSE, 'Ex Works',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(),
 'EXW', 'Buyer responsible from origin',
 'Factory Gate', 'Buyer', TRUE, NULL);

 INSERT INTO FREIGHT_TERM__C (
    ISDELETED,
    NAME,
    CREATEDDATE,
    CREATEDBYID,
    LASTMODIFIEDDATE,
    LASTMODIFIEDBYID,
    SYSTEMMODSTAMP,
    FREIGHT_CODE__C,
    DESCRIPTION__C,
    PAYMENT_TYPE__C,
    FOB_ASSOCIATED__C,
    IS_ACTIVE__C,
    SALESFORCE_RECORD_ID
) VALUES
(FALSE, 'Prepaid',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(),
 'PREPAID', 'Freight prepaid by seller',
 'Seller', 'FOB000002', TRUE, NULL),

(FALSE, 'Collect',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(),
 'COLLECT', 'Freight paid by buyer',
 'Buyer', 'FOB000001', TRUE, NULL),

(FALSE, 'Third Party',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(),
 'THIRD_PARTY', 'Paid by third party',
 'Third Party', 'FOB000003', TRUE, NULL);

INSERT INTO SHIPPING_METHOD__C (
    ISDELETED,
    NAME,
    CREATEDDATE,
    CREATEDBYID,
    LASTMODIFIEDDATE,
    LASTMODIFIEDBYID,
    SYSTEMMODSTAMP,
    SHIP_CODE__C,
    DESCRIPTION__C,
    TRANSPORT_MODE__C,
    TRANSIT_TIME__C,
    SALESFORCE_RECORD_ID
) VALUES

-- SHIP000001
(FALSE, 'Ground Shipping',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(),
 'GROUND', 'Road transport',
 'Road', 5, NULL),

-- SHIP000002
(FALSE, 'Air Freight',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(),
 'AIR', 'Air transport',
 'Air', 2, NULL),

-- SHIP000003
(FALSE, 'Sea Freight',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(),
 'SEA', 'Ocean shipping',
 'Sea', 14, NULL);
 
INSERT INTO COMPANY__C (
    ISDELETED,
    NAME,
    CREATEDBYID,
    LASTMODIFIEDBYID,
    SYSTEMMODSTAMP,
    DESCRIPTION__C,
    IS_ACTIVE__C,
    CREATEDDATE,
    LASTMODIFIEDDATE,
    CURRENCY__C,
    SALESFORCE_RECORD_ID,
    COMPANY_CODE__C
) VALUES

-- COMP000001
(FALSE, 'Manufacturing Corporation',
 'USR000001', 'USR000001', CURRENT_TIMESTAMP(),
 'Parent manufacturing company', TRUE,
 CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP(),
 'CURR000001', NULL, 'SMC'),

-- COMP000002
(FALSE, 'Trading Services Ltd',
 'USR000002', 'USR000002', CURRENT_TIMESTAMP(),
 'Trading and distribution company', TRUE,
 CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP(),
 'CURR000002', NULL, 'STS'),

-- COMP000003
(FALSE, 'Asia Operations',
 'USR000003', 'USR000003', CURRENT_TIMESTAMP(),
 'Asia regional operations', TRUE,
 CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP(),
 'CURR000003', NULL, 'SAO');

 UPDATE COMPANY__C c
SET ADDRESS_C = a.ID
FROM ADDRESS__C a
WHERE c.ID = a.COMPANY_ID__C;


INSERT INTO DIVISION__C (
    ISDELETED,
    NAME,
    CREATEDBYID,
    LASTMODIFIEDBYID,
    SYSTEMMODSTAMP,
    DESCRIPTION__C,
    COMPANY_ID__C,
    COST_METHOD__C,
    CREATEDDATE,
    LASTMODIFIEDDATE,
    IS_ACTIVE__C,
    SALESFORCE_RECORD_ID,
    DIVISION_CODE__C
) VALUES

(FALSE, 'Manufacturing Division',
 'USR000001', 'USR000001', CURRENT_TIMESTAMP(),
 'Core manufacturing operations', 'COMP000001',
 'Standard Cost', CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP(),
 TRUE, NULL, 'MFG'),

(FALSE, 'Distribution Division',
 'USR000002', 'USR000002', CURRENT_TIMESTAMP(),
 'Trading & distribution operations', 'COMP000002',
 'FIFO', CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP(),
 TRUE, NULL, 'DIST'),

(FALSE, 'Asia Division',
 'USR000003', 'USR000003', CURRENT_TIMESTAMP(),
 'Asia regional operations', 'COMP000003',
 'Weighted Avg', CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP(),
 TRUE, NULL, 'ASIA'),

(FALSE, 'Warehouse Division',
 'USR000001', 'USR000001', CURRENT_TIMESTAMP(),
 'Warehouse operations', 'COMP000001',
 'Standard Cost', CURRENT_TIMESTAMP(), CURRENT_TIMESTAMP(),
 TRUE, NULL, 'WH');
 UPDATE DIVISION__C c
SET ADDRESS__C = a.ID
FROM ADDRESS__C a
WHERE c.ID = a.DIVID__C;

INSERT INTO SITE__C (
    ISDELETED,
    NAME,
    CREATEDDATE,
    CREATEDBYID,
    LASTMODIFIEDDATE,
    LASTMODIFIEDBYID,
    SYSTEMMODSTAMP,
    DIVISION__C,
    SITE_NO__C,
    DESCRIPTION__C,
    RELATED_SITE__C,
    LOCATION_ACCOUNT__C,
    SALESFORCE_RECORD_ID,
    SITE_CODE__C
) VALUES

(FALSE, 'CHN',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(), 'USR000001',
 CURRENT_TIMESTAMP(),
 'DIV000001', 'CHN',
 'Primary manufacturing plant',
 NULL, 'ACC000001', NULL, 'CHN'),

(FALSE, 'MUM',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(), 'USR000002',
 CURRENT_TIMESTAMP(),
 'DIV000002', 'MUM',
 'Central distribution warehouse',
 NULL, 'ACC000002', NULL, 'MUM'),

(FALSE, 'SIN',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(), 'USR000003',
 CURRENT_TIMESTAMP(),
 'DIV000003', 'SIN',
 'Asia regional office',
 NULL, 'ACC000003', NULL, 'SIN');
 
INSERT INTO PROJECT__C (
    NAME,
    DESCRIPTION__C,
    DIVISION__C,
    CREATEDDATE,
    LASTMODIFIEDDATE,
    ISDELETED,
    SALESFORCE_RECORD_ID,
    PROJECT_CODE__C
) VALUES

(
    'Manufacturing Automation',
    'Manufacturing automation project',
    'DIV000001',
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP(),
    FALSE,
    NULL,
    'MFG-AUTO'
),

(
    'Trading Platform Modernization',
    'Trading platform modernization',
    'DIV000002',
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP(),
    FALSE,
    NULL,
    'DIST-MOD'
),

(
    'Asia Business Expansion',
    'Asia business expansion initiative',
    'DIV000003',
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP(),
    FALSE,
    NULL,
    'ASIA-EXP'
);

INSERT INTO VAT_CLASS__C (
    NAME,
    DIVISION__C,
    VAT_PERCENT__C,
    SALESFORCE_RECORD_ID
) VALUES

(
    'Standard VAT',
    'DIV000001',
    0.18,
    NULL
),

(
    'Reduced VAT',
    'DIV000002',
    0.05,
    NULL
),

(
    'Zero VAT',
    'DIV000003',
    0.0000,
    NULL
);
-- =========================================
-- PAYMENT_TERMS__C
-- =========================================
INSERT INTO PAYMENT_TERMS__C (
    NAME,
    DUE_IN_DAYS__C,
    DISCOUNT_PERCENTAGE__C,
    CREATEDDATE,
    LASTMODIFIEDDATE,
    ISDELETED,
    FINANCE_CHARGE_BASE_DATE_METHOD__C,
    FINANCIAL_CHARGE_PERCENTAGE__C,
    FINANCE_CHARGE_DAYS_FROM_BASE_DATE__C,
    DUE_DATE_PROX_DAY__C,
    DUE_DATE_CALCULATION_METHOD__C,
    CODE__C,
    DESCRIPTION__C,
    DISCOUNT_DAYS_FROM_BASE_DATE__C,
    PAYABLES_DISCOUNT_BASE_DATE_METHOD__C,
    SALESFORCE_RECORD_ID
) VALUES

(
    'Net 30',
    30,
    0.0000,
    '2024-01-01',
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
    FALSE,
    'Invoice Date',
    1.50,
    30,
    'Business Day',
    'Fixed',
    'NET30',
    'Payment due in 30 days',
    0,
    'Invoice Date',
    NULL
),

(
    'Net 45',
    45,
    0.0000,
    '2024-01-01',
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
    FALSE,
    'Invoice Date',
    2.00,
    45,
    'Business Day',
    'Fixed',
    'NET45',
    'Payment due in 45 days',
    0,
    'Invoice Date',
    NULL
),

(
    '2% 10 Net 30',
    30,
    0.0200,
    '2024-01-01',
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
    FALSE,
    'Invoice Date',
    1.50,
    30,
    'Business Day',
    'Fixed',
    '2N30',
    '2% discount if paid in 10 days',
    10,
    'Invoice Date',
    NULL
);

 INSERT INTO WORK_CENTER__C (
    ISDELETED,
    CREATEDDATE,
    CREATEDBYID,
    LASTMODIFIEDDATE,
    LASTMODIFIEDBYID,
    SYSTEMMODSTAMP,
    WORK_CENTER_NO__C,
    DESCRIPTION__C,
    DIVISION__C,
    CENTER_STATUS__C,
    LABOR_CAPACITY__C,
    MACHINE_PRODUCTION__C,
    LABOR_DAY_LENGTH_HRS__C,
    MACHINE_DAY_LENGTH_HRS__C,
    SCHEDULE_FACTOR__C,
    QUEUE_DAYS__C,
    NAME
) VALUES
(
    FALSE,
    CURRENT_TIMESTAMP(),
    'USR000001',
    CURRENT_TIMESTAMP(),
    'USR000001',
    CURRENT_TIMESTAMP(),

    'WC-MFG-01',
    'Primary Manufacturing Assembly Line',
    'DIV000001',
    'Active',
    25.000000,
    500.000000,
    8.000000,
    8.000000,
    0.90,
    1.000000,
    'Assembly Line 1'
),
(
    FALSE,
    CURRENT_TIMESTAMP(),
    'USR000002',
    CURRENT_TIMESTAMP(),
    'USR000002',
    CURRENT_TIMESTAMP(),
    
    'WC-DIST-01',
    'Distribution Processing Center',
    'DIV000002',
    'Active',
    10.000000,
    300.000000,
    8.000000,
    8.000000,
    0.88,
    0.500000,
    'Distribution Center'
),

(
    FALSE,
    CURRENT_TIMESTAMP(),
    'USR000003',
    CURRENT_TIMESTAMP(),
    'USR000003',
    CURRENT_TIMESTAMP(),
    
    'WC-ASIA-01',
    'Asia Regional Manufacturing Line',
    'DIV000003',
    'Active',
    18.000000,
    450.000000,
    8.000000,
    8.000000,
    0.92,
    1.500000,
    'Asia Ops Line'
);

INSERT INTO LABOR__C (
    LABOR_GRADE_NUMBER__C,
    DESCRIPTION__C,
    DIVISION__C,
    LABOR_STATUS__C,
    LABOR_HOURLY_RATE__C,
    RATE_FACTOR__C,
    ADD_AMOUNT_PER_HOUR,
    LABOR_TYPE__C,
    DEFAULT_PAY_TYPE__C,
    EFFECTIVE_START_DATE__C,
    SALESFORCE_RECORD_ID
) VALUES
(
    'L1',
    'Assembly Operator',
    'DIV000001',
    'Active',
    250.000000,
    1.000000,
    0.000000,
    'Direct',
    'Hourly',
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
    NULL
),
(
    'L2',
    'Distribution Operator',
    'DIV000002',
    'Active',
    350.000000,
    1.000000,
    0.000000,
    'Direct',
    'Hourly',
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
    NULL
),
(
    'L3',
    'Supervisor',
    'DIV000003',
    'Active',
    500.000000,
    1.000000,
    0.000000,
    'Indirect',
    'Hourly',
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
    NULL
);
INSERT INTO MANUFACTURING_USER__C (
    NAME,
    USER_NO__C,
    USER_MAIL__C,
    USER_STATUS__C,
    COMPANY__C,
    DIVISION__C,
    SALESFORCE_RECORD_ID
) VALUES
(
    'Ravi Kumar',
    'SF-001',
    'ravi.kumar@smc.com',
    'Active',
    'COMP000001',
    'DIV000001',
    NULL
),
(
    'Ananya Singh',
    'SF-002',
    'ananya.singh@sts.com',
    'Active',
    'COMP000002',
    'DIV000002',
    NULL
),
(
    'Li Wei',
    'SF-003',
    'li.wei@sao.com',
    'Active',
    'COMP000003',
    'DIV000003',
    NULL
);
INSERT INTO BOM__C (
    NAME,
    DIVISION__C,
    STATUS__C,
    FROM_DATE__C,
    TO_DATE__C,
    REVISION__C,
    QUANTITY_PER__C,
    IS_QUANTITY_FIXED__C,
    UOM__C,
    PARENT_UOM__C,
    SCRAP__C,
    ISDELETED,
    CREATEDDATE,
    LASTMODIFIEDDATE,
    SALESFORCE_RECORD_ID,
    PARENT_ITEM__C,
    COMPONENT_ITEM__C,
    YIELD__C,
    SETUP_QUANTITY__C
) VALUES
(
    'BOM FG A',
    'DIV000001',
    'Active',
    '2024-01-01 00:00:00 +00:00',
    '2099-12-31 00:00:00 +00:00',
    'A',
    2.000000,
    TRUE,
    'UOM000001',
    'UOM000001',
    2.50,
    FALSE,
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP(),
    NULL,
    'ITEM-FG-001',
    'ITEM-RM-001',
    98.00,
    100.00
),
(
    'BOM FG B',
    'DIV000002',
    'Active',
    '2024-01-01 00:00:00 +00:00',
    '2099-12-31 00:00:00 +00:00',
    'A',
    1.000000,
    TRUE,
    'UOM000001',
    'UOM000001',
    1.00,
    FALSE,
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP(),
    NULL,
    'ITEM-FG-002',
    'ITEM-RM-002',
    99.00,
    50.00
);
INSERT INTO ROUTING__C (
    DIVISION__C,
    REVISION__C,
    RESPONSIBLE_PLANNER__C,
    RESPONSIBLE_ENGINEER__C,
    SITE_ID__C,
    SALESFORCE_RECORD_ID,
    INVENTORY_ITEM__C
) VALUES
(
    'DIV000001',
    'A',
    'MU000001',
    'MU000001',
    'SITE000001',
    NULL,
    'ITEM-FG-001'
),
(
    'DIV000002',
    'A',
    'MU000002',
    'MU000002',
    'SITE000002',
    NULL,
    'ITEM-FG-002'
);
    
INSERT INTO CONTRACT__C (
    ACCOUNTID,
    STATUS,
    CONTRACTTERM,
    STARTDATE,
    BILLINGCITY,
    BILLINGCOUNTRY,
    BILLINGPOSTALCODE,
    BILLINGSTATE,
    BILLINGSTREET,
    SHIPPINGCITY,
    SHIPPINGCOUNTRY,
    SHIPPINGPOSTALCODE,
    SHIPPINGSTATE,
    SHIPPINGSTREET,
    SPECIALTERMS,
    DESCRIPTION,
    CUSTOMERSIGNEDID,
    COMPANYSIGNEDID,
    SALESFORCE_RECORD_ID
) VALUES
(
    'ACC000001',
    'Activated',
    12,
    '2024-01-01',
    'New York',
    'USA',
    '10001',
    'NY',
    '123 Madison Ave',
    'New York',
    'USA',
    '10001',
    'NY',
    '123 Madison Ave',
    'Standard annual contract',
    'Manufacturing supply contract',
    'CONSIGN000001',
    'USR000001',
    NULL
),
(
    'ACC000002',
    'Draft',
    24,
    '2024-02-01',
    'Berlin',
    'Germany',
    '10115',
    'Berlin',
    'Unter den Linden 1',
    'Berlin',
    'Germany',
    '10115',
    'Berlin',
    'Unter den Linden 1',
    'Includes AMC',
    'Trading service contract',
    'CONSIGN000002',
    'USR000002',
    NULL
),
(
    'ACC000003',
    'Activated',
    36,
    '2024-03-01',
    'Singapore',
    'Singapore',
    '018956',
    'SG',
    'Marina Bay Sands',
    'Singapore',
    'Singapore',
    '018956',
    'SG',
    'Marina Bay Sands',
    'Multi-year pricing',
    'Asia regional contract',
    'CONSIGN000003',
    'USR000003',
    NULL
);



INSERT INTO ROUTING_OPERATION__C (
    OPERATION_NUMBER__C,
    OPERATION_TYPE__C,
    WORK_CENTERID__C,
    RUNTIME__C,
    SETUPTIME__C,
    MOVE_HOURS__C,
    QUEUETIME__C,
    MACHINE_TYPE__C,
    ALLOW_SCRAP__C,
    SCRAP_FACTOR__C,
    IS_OUTSIDE_OP__C,
    SUBCONTRACT_LEAD_TIME__C,
    STANDARD_RUN_HOURS__C,
    STANDARD_MACHINE_HOURS__C,
    RUN_HOURS_DIVIDE_BY__C,
    SCHEDULE_TYPE__C,
    SALESFORCE_RECORD_ID,
    MACHINE_NUMBER__C,
    ROUTING_MASTERID__C,
    LABOR_GRADE__C
) VALUES
(
    10,
    'Cutting',
    'WC000001',
    1.500000,
    0.500000,
    0.250000,
    0.250000,
    'CNC',
    TRUE,
    2.000000,
    FALSE,
    NULL,
    1.500000,
    1.250000,
    1.000000,
    'Forward',
    NULL,
    'MAC000001',
    'RM000001',
    'LAB000001'
),
(
    20,
    'Assembly',
    'WC000002',
    2.000000,
    0.750000,
    0.300000,
    0.300000,
    'Assembly Line',
    TRUE,
    1.500000,
    FALSE,
    NULL,
    2.000000,
    1.750000,
    1.000000,
    'Forward',
    NULL,
    'MAC000002',
    'RM000002',
    'LAB000002'
);

INSERT INTO CUSTOMER__C (
    NAME,
    CUSTNO__C,
    COMPANY__C,
    STATUS__C,
    CUSTCUR__C,
    CREDIT_HOLD__C,
    CREDIT_LIMIT__C,
    TAX_EXEMPT__C,
    DEFAULT_SHIPPING_METHOD__C,
    DEFAULT_FOB_CODE__C,
    CREATEDDATE,
    LASTMODIFIEDDATE,
    SALESFORCE_RECORD_ID,
    PAYMENT_TERMS__C,
    VAT_CLASS__C,
    CUSTOMER_LEAD_TIME__C,
    IS_ACTIVE__C,
    CUSTOMER_ADDRESS__C,
    ISDELETED
) VALUES
(
    'US Manufacturing Customer',
    'US-CUST-001',
    'COMP000001',
    'Active',
    'CURR000001',
    FALSE,
    500000.00,
    FALSE,
    'SHIP000001',
    'FOB000001',
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP(),
    NULL,
    'PT000001',
    'VAT000001',
    5.000000,
    TRUE,
    NULL,
    FALSE
),
(
    'EU Trading Customer',
    'EU-CUST-001',
    'COMP000002',
    'Active',
    'CURR000002',
    FALSE,
    300000.00,
    FALSE,
    'SHIP000002',
    'FOB000002',
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP(),
    NULL,
    'PT000002',
    'VAT000002',
    7.000000,
    TRUE,
    NULL,
    FALSE
),
(
    'SG Regional Customer',
    'SG-CUST-001',
    'COMP000003',
    'Active',
    'CURR000003',
    FALSE,
    400000.00,
    TRUE,
    'SHIP000003',
    'FOB000003',
    CURRENT_TIMESTAMP(),
    CURRENT_TIMESTAMP(),
    NULL,
    'PT000003',
    'VAT000003',
    6.000000,
    TRUE,
    NULL,
    FALSE
);
UPDATE CUSTOMER__C c
SET CUSTOMER_ADDRESS__C = a.ID
FROM ADDRESS__C a
WHERE c.ID = a.CUSTID__C;

INSERT INTO VENDOR__C (
    NAME,
    VENDOR_NO__C,
    COMPANY__C,
    STATUS__C,
    CUSTCUR__C,
    CURRENCY_CODE__C,
    VENDOR_LEAD_TIME__C,
    VENDOR_SHIPMENT_LEAD_TIME__C,
    DIRECT_MATERIAL_INDICATOR__C,
    INDIRECT_MATERIAL_INDICATOR__C,
    HOLD_FOR_PAYMENT__C,
    DEFAULT_SHIPPING_METHOD__C,
    DEFAULT_FOB_CODE__C,
    DEFAULT_CARRIER_CODE__C,
    DEFAULT_FREIGHT_TERM__C,
    TAX_EXEMPT__C,
    SERVICE_INDICATOR__C,
    SALESFORCE_RECORD_ID,
    PAYMENT_TERMS__C,
    VAT_CLASS__C,
    VENDORLOCATION__C
) VALUES
(
    'US Raw Material Supplier',
    'US-VEND-001',
    'COMP000001',
    'Active',
    'CURR000001',
    'USD',
    15.000000,
    7.000000,
    TRUE,
    FALSE,
    FALSE,
    'SHIP000001',
    'FOB000001',
    'CAR000001',
    'FRT000001',
    FALSE,
    FALSE,
    NULL,
    'PT000001',
    'VAT000001',
    NULL
),
(
    'EU Packaging Supplier',
    'EU-VEND-001',
    'COMP000002',
    'Active',
    'CURR000002',
    'EUR',
    12.000000,
    5.000000,
    FALSE,
    TRUE,
    FALSE,
    'SHIP000002',
    'FOB000002',
    'CAR000002',
    'FRT000002',
    FALSE,
    FALSE,
    NULL,
    'PT000002',
    'VAT000002',
    NULL
),
(
    'SG Component Supplier',
    'SG-VEND-001',
    'COMP000003',
    'Active',
    'CURR000003',
    'SGD',
    10.000000,
    4.000000,
    TRUE,
    FALSE,
    FALSE,
    'SHIP000003',
    'FOB000003',
    'CAR000003',
    'FRT000003',
    FALSE,
    FALSE,
    NULL,
    'PT000003',
    'VAT000003',
    NULL
);
UPDATE VENDOR__C
SET VENDORLOCATION__C = 'LOC001'
WHERE ID = 'VEND001';
UPDATE VENDOR__C
SET VENDORLOCATION__C = 'LOC002'
WHERE ID = 'VEND002';
UPDATE VENDOR__C
SET VENDORLOCATION__C = 'LOC003'
WHERE ID = 'VEND003';

 UPDATE VENDOR__C c
SET VENDOR_ADDRESS__C = a.ID
FROM ADDRESS__C a
WHERE c.ID = a.VENDID__C;



INSERT INTO ADDRESS__C (
NAME, OWN__C, COMPANY_ID__C, DIVID__C, VENDID__C, CUSTID__C,
DFLT__C, ADDR1__C, EMAIL__C, CITY__C,
COUNTRY__C, ISCOUNTRY__C, PHONE__C, STATEPROV__C, STREET__C,
VERIFIED__C, ADDR_TYPE__C, WEBSITE__C, ZIPCODE__C, SALESFORCE_RECORD_ID
) VALUES

-- COMPANY ADDRESSES
('COMP000001 BILL','COMPANY','COMP000001',NULL,NULL,NULL,TRUE,
'100 Madison Ave','billing@smc.com','New York',
'USA','US','+1-212-1000','NY','Madison Ave',
TRUE,'BILL_TO','www.smc.com','10001',NULL),

('COMP000002 BILL','COMPANY','COMP000002',NULL,NULL,NULL,TRUE,
'50 Alexanderplatz','billing@sts.com','Berlin',
'Germany','DE','+49-30-2000','Berlin','Alexanderplatz',
TRUE,'BILL_TO','www.sts.com','10178',NULL),

('COMP000003 BILL','COMPANY','COMP000003',NULL,NULL,NULL,TRUE,
'88 Marina Bay','billing@sao.com','Singapore',
'Singapore','SG','+65-6000','SG','Marina Bay',
TRUE,'BILL_TO','www.sao.com','018956',NULL),

-- DIVISION ADDRESSES
('DIV000001 PLANT','DIVISION',NULL,'DIV000001',NULL,NULL,TRUE,
'Industrial Zone A','plant@smc.com','New York',
'USA','US','+1-212-1100','NY','Plant Road',
TRUE,'SHIP_TO',NULL,'10005',NULL),

('DIV000002 WAREHOUSE','DIVISION',NULL,'DIV000002',NULL,NULL,TRUE,
'Logistik Park 12','warehouse@sts.com','Berlin',
'Germany','DE','+49-30-2100','Berlin','Logistik Park',
TRUE,'SHIP_TO',NULL,'10115',NULL),

('DIV000003 OPS','DIVISION',NULL,'DIV000003',NULL,NULL,TRUE,
'Asia Ops Park','ops@sao.com','Singapore',
'Singapore','SG','+65-6100','SG','Ops Street',
TRUE,'SHIP_TO',NULL,'018900',NULL),

-- CUSTOMER ADDRESSES
('CUST000001 BILL','CUSTOMER',NULL,NULL,NULL,'CUST000001',TRUE,
'22 Wall Street','us-cust@abc.com','New York',
'USA','US','+1-212-1200','NY','Wall Street',
TRUE,'BILL_TO',NULL,'10007',NULL),

('CUST000002 BILL','CUSTOMER',NULL,NULL,NULL,'CUST000002',TRUE,
'45 Trade Center','eu-cust@abc.de','Berlin',
'Germany','DE','+49-30-2200','Berlin','Trade Center',
TRUE,'BILL_TO',NULL,'10117',NULL),

('CUST000003 BILL','CUSTOMER',NULL,NULL,NULL,'CUST000003',TRUE,
'99 Asia Hub','sg-cust@asia.com','Singapore',
'Singapore','SG','+65-6200','SG','Asia Hub',
TRUE,'BILL_TO',NULL,'018877',NULL),

-- VENDOR ADDRESSES
('VEND000001 BILL','VENDOR',NULL,NULL,'VEND000001',NULL,TRUE,
'88 Steel Park','vendor@ussteel.com','Chicago',
'USA','US','+1-312-3000','IL','Steel Park',
TRUE,'BILL_TO',NULL,'60601',NULL),

('VEND000002 BILL','VENDOR',NULL,NULL,'VEND000002',NULL,TRUE,
'12 Transport Strasse','vendor@logi.de','Berlin',
'Germany','DE','+49-30-2300','Berlin','Transport Strasse',
TRUE,'BILL_TO',NULL,'10119',NULL),

('VEND000003 BILL','VENDOR',NULL,NULL,'VEND000003',NULL,TRUE,
'77 Component Road','vendor@ac.sg','Singapore',
'Singapore','SG','+65-6300','SG','Component Road',
TRUE,'BILL_TO',NULL,'017777',NULL);

UPDATE ADDRESS__C
SET ADDR_TYPE__C = 'SHIP_TO'
WHERE ID = 'ADDR000009';