-- =============================================================================
-- WO-TEST-10: FULL HAPPY PATH DEMO DATA SETUP
-- =============================================================================
-- This script prepares all supporting data for a complete Work Order demo flow:
--   1. Extract WO Components
--   2. Extract WO Operations
--   3. Generate WO Picklist
--   4. Work Order Issue
--   5. Time & Qty Booking
--   6. Work Order Receipt
-- =============================================================================
-- RUN THIS ENTIRE SCRIPT ONCE BEFORE STARTING THE DEMO
-- =============================================================================

USE SCHEMA SNOWFLAKE_LEARNING_DB.PUBLIC;

-- =============================================================================
-- SECTION 1: CREATE MISSING TABLES (GL_PERIOD__C, GL_TRANSACTIONS__C)
-- =============================================================================
-- These tables are referenced by WO Issue, Time & Qty Booking, and WO Receipt
-- but are not part of the original DDL scripts.
-- =============================================================================

CREATE TABLE IF NOT EXISTS GL_PERIOD__C (
    GP_NUM       NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID           VARCHAR(18) AS ('GP' || LPAD(GP_NUM::STRING, 6, '0')),
    ISDELETED    BOOLEAN DEFAULT FALSE,
    NAME         VARCHAR(80),
    CREATEDDATE  TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP(),
    FISCAL_YEAR__C       VARCHAR(18),
    PERIOD_NAME__C       VARCHAR(50),
    PERIOD_NUMBER__C     NUMBER(2,0),
    PERIOD_START_DATE__C TIMESTAMP_NTZ,
    PERIOD_END_DATE__C   TIMESTAMP_NTZ,
    IS_CLOSED__C         BOOLEAN DEFAULT FALSE,
    PRIMARY KEY (ID)
);

CREATE TABLE IF NOT EXISTS GL_TRANSACTIONS__C (
    GLT_NUM           NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID                VARCHAR(18) AS ('GLT' || LPAD(GLT_NUM::STRING, 6, '0')),
    ISDELETED         BOOLEAN DEFAULT FALSE,
    CREATEDDATE       TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP(),
    LASTMODIFIEDDATE  TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP(),
    COMPANYID         VARCHAR(18),
    DIVISIONID__C     VARCHAR(18),
    GLACCOUNT__C      VARCHAR(18),
    ACCOUNTING_DATE__C TIMESTAMP_NTZ,
    GLYEAR__C         VARCHAR(18),
    GLPERIOD__C       VARCHAR(18),
    DEBIT_AMOUNT__C   NUMBER(18,2),
    CREDIT_AMOUNT__C  NUMBER(18,2),
    ITEMID__C         VARCHAR(18),
    PROJECT_ID__C     VARCHAR(18),
    PRIMARY KEY (ID)
);


-- =============================================================================
-- SECTION 2: FIX EXISTING DATA
-- =============================================================================
-- Item records were inserted with 'DIV001', 'DIV002', 'DIV003' which don't
-- match the auto-generated Division IDs ('DIV000001', 'DIV000002', 'DIV000003').
-- Fix these so the Picklist procedure's division validation passes.
-- =============================================================================

-- Fix ITEM000001 (Steel Rod) – used as BOM component
UPDATE ITEM__C SET DIVISION__C = 'DIV000001'
WHERE ID = 'ITEM000001' AND ISDELETED = FALSE;

-- Fix ITEM000002 (Lubricant) – used as BOM component
UPDATE ITEM__C SET DIVISION__C = 'DIV000001'
WHERE ID = 'ITEM000002' AND ISDELETED = FALSE;

-- Fix ITEM000003 (Hydraulic Pump Model X) – Parent Item of WO-TEST-10
UPDATE ITEM__C SET DIVISION__C = 'DIV000001'
WHERE ID = 'ITEM000003' AND ISDELETED = FALSE;

-- Fix ITEM000006 (Packaging Carton) – BOM component, move to same division
UPDATE ITEM__C SET DIVISION__C = 'DIV000001'
WHERE ID = 'ITEM000006' AND ISDELETED = FALSE;

-- ----- Update WO-TEST-10 to populate required fields -----
UPDATE WORK_ORDER__C
SET INVENTORY_ITEM__C       = 'ITEM000003',     -- Finished good item
    DIVISION_ID__C           = 'DIV000001',      -- Manufacturing division
    WORK_ORDER_TOTAL_COST__C = 45000.00,         -- Total cost for unit cost calc in receipt
    STATUS__C                = 'Planned',         -- Reset to start of flow
    WO_CLOSED__C             = FALSE,
    QUANTITY_ACCEPTED__C     = NULL,              -- Reset accepted qty
    QTY_COMPLETED__C         = NULL               -- Reset completed qty
WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10'
  AND ISDELETED = FALSE;

select * from work_order__c where WORK_ORDER_NUMBER__C = 'WO-TEST-10' ;


-- =============================================================================
-- SECTION 3: INSERT ROUTING (for Extract WO Operations)
-- =============================================================================
-- ITEM000003 (Hydraulic Pump Model X) needs a Routing + Routing Operations
-- The error was: "No active routing found ... effective for date 2026-06-30"
-- =============================================================================

-- 3a. Routing Master for ITEM000003
INSERT INTO ROUTING__C (
    DIVISION__C,
    REVISION__C,
    RESPONSIBLE_PLANNER__C,
    RESPONSIBLE_ENGINEER__C,
    SITE_ID__C,
    SALESFORCE_RECORD_ID,
    INVENTORY_ITEM__C,
    EFFECTIVE_FROM__C,
    EFFECTIVE_TO__C,
    IS_ACTIVE__C
)
VALUES (
    'DIV000001',
    'REV-1',
    'MU000001',           -- Ravi Kumar
    'MU000001',           -- Ravi Kumar
    'SITE000001',
    NULL,
    'ITEM000003',          -- Hydraulic Pump Model X
    '2024-01-01',          -- Effective from
    '2099-12-31',          -- Effective to (covers 2026-06-30)
    TRUE                   -- Active routing
);

-- 3b. Routing Operations (3 operations for the routing we just created)
--     Routing ID is auto-generated. We select it dynamically.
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
)
SELECT
    10,                     -- OP 10: Machining
    'Machining',
    'WC000001',             -- Assembly Line 1 (Active, DIV000001)
    2.000000,               -- Runtime
    0.500000,               -- Setup time
    0.250000,
    0.250000,
    'CNC Mill',
    TRUE,
    1.500000,
    FALSE,                  -- Not outside operation
    NULL,
    2.000000,               -- Standard run hours
    1.500000,               -- Standard machine hours
    1.000000,
    'Forward',              -- NOT 'Outside' (avoids over-receipt block)
    NULL,
    'MAC000001',
    r.ID,                   -- Dynamic routing ID
    'LAB000001'
FROM ROUTING__C r
WHERE r.INVENTORY_ITEM__C = 'ITEM000003'
  AND r.IS_ACTIVE__C = TRUE
  AND r.REVISION__C = 'REV-1'
LIMIT 1;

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
)
SELECT
    20,                     -- OP 20: Assembly
    'Assembly',
    'WC000001',             -- Same active work center
    3.000000,
    0.750000,
    0.300000,
    0.300000,
    'Assembly Line',
    TRUE,
    1.000000,
    FALSE,
    NULL,
    3.000000,               -- Standard run hours
    2.000000,               -- Standard machine hours
    1.000000,
    'Forward',
    NULL,
    'MAC000001',
    r.ID,
    'LAB000001'
FROM ROUTING__C r
WHERE r.INVENTORY_ITEM__C = 'ITEM000003'
  AND r.IS_ACTIVE__C = TRUE
  AND r.REVISION__C = 'REV-1'
LIMIT 1;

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
)
SELECT
    30,                     -- OP 30: Quality Check
    'Inspection',
    'WC000001',
    1.000000,
    0.250000,
    0.100000,
    0.100000,
    NULL,                   -- No machine for QC
    FALSE,
    0.000000,
    FALSE,
    NULL,
    1.000000,
    0.000000,               -- No machine hours
    1.000000,
    'Forward',
    NULL,
    NULL,                   -- No machine
    r.ID,
    'LAB000001'
FROM ROUTING__C r
WHERE r.INVENTORY_ITEM__C = 'ITEM000003'
  AND r.IS_ACTIVE__C = TRUE
  AND r.REVISION__C = 'REV-1'
LIMIT 1;


-- =============================================================================
-- SECTION 4: INSERT GL PERIOD RECORDS
-- =============================================================================
-- All 3 procedures (WO Issue, Time & Qty Booking, WO Receipt) need GL Periods.
-- Transaction date will be around 2026-06-30 (WO due date).
-- =============================================================================

INSERT INTO GL_PERIOD__C (
    NAME, FISCAL_YEAR__C, PERIOD_NAME__C, PERIOD_NUMBER__C,
    PERIOD_START_DATE__C, PERIOD_END_DATE__C, IS_CLOSED__C
)
VALUES
('FY2026 - Jun', 'FY2026', 'June 2026',    6,  '2026-06-01 00:00:00', '2026-06-30 23:59:59', FALSE),
('FY2026 - Jul', 'FY2026', 'July 2026',    7,  '2026-07-01 00:00:00', '2026-07-31 23:59:59', FALSE),
('FY2026 - Feb', 'FY2026', 'February 2026', 2, '2026-02-01 00:00:00', '2026-02-28 23:59:59', FALSE);


-- =============================================================================
-- SECTION 5: INSERT MISSING LEDGER MAPPING – WORCPT (WO Receipt)
-- =============================================================================
-- Existing data has WORCPTR (reversal) but NOT WORCPT (receipt).
-- The WO Receipt procedure looks for TRANSACTION_ID__C = 'WORCPT'.
-- =============================================================================

INSERT INTO LEDGER_MAPPING__C (
    ISDELETED, CREATEDDATE, CREATEDBYID,
    LASTMODIFIEDDATE, LASTMODIFIEDBYID, SYSTEMMODSTAMP,
    SALESFORCE_RECORD_ID,
    TRANSACTION_ID__C, TRANSACTION_SUB_ID__C,
    CREDIT_ACCOUNT__C, DEBIT_ACCOUNT__C
)
VALUES (
    FALSE, CURRENT_TIMESTAMP(), 'USR000001',
    CURRENT_TIMESTAMP(), 'USR000001', CURRENT_TIMESTAMP(),
    NULL,
    'WORCPT', NULL,             -- Work Order Receipt
    'GL012',                    -- Credit: WIP account
    'GL008'                     -- Debit: Inventory account
);


-- =============================================================================
-- SECTION 6: INVENTORY FOR PACKAGING CARTON IN DIV000001
-- =============================================================================
-- ITEM000006 (Packaging Carton) is a BOM component for ITEM000003,
-- but only has inventory in DIV000002. Picklist looks in DIV000001.
-- =============================================================================

INSERT INTO INVENTORY_ITEM_BY_LOCATION__C (
    ISDELETED, NAME,
    DIVISION__C, ITEM_NO__C, PROJECT__C,
    SITE_ID__C, LOCATION__C,
    QUANTITY__C,
    LOT_NO__C, SERIAL_NO__C, SERIAL_STATUS__C,
    LOT_EXPIRATION_DATE__C
)
VALUES (
    FALSE, 'Packaging Carton - RM WH (DIV1)',
    'DIV000001', 'ITEM000006', 'PROJ000001',
    'SITE000001', 'LOC000001',
    200,                        -- 200 cartons in stock
    NULL, NULL, NULL, NULL      -- Not lot/serial controlled
);


-- =============================================================================
-- SECTION 7: CLEANUP PRIOR DEMO DATA (in case of re-run)
-- =============================================================================
-- Delete any previously extracted components, operations, picklists, issues,
-- bookings for WO-TEST-10 so the demo starts clean.
-- =============================================================================

-- Delete WO Issue records
DELETE FROM WORK_ORDER_ISSUE__C
WHERE WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10' AND ISDELETED = FALSE
);

-- Delete WO Component Details
DELETE FROM WORK_ORDER_COMPONENT_DETAIL__C
WHERE WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10' AND ISDELETED = FALSE
);

-- Delete Picklist Lines (via header)
DELETE FROM PICKLIST_LINE__C
WHERE PICKLIST_ID__C IN (
    SELECT ph.ID FROM PICKLIST_HEADER__C ph
    WHERE ph.WORK_ORDER_ID__C = (
        SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10' AND ISDELETED = FALSE
    )
);

-- Delete Picklist Headers
DELETE FROM PICKLIST_HEADER__C
WHERE WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10' AND ISDELETED = FALSE
);

-- Delete WO Operation Actuals
DELETE FROM WORK_ORDER_OPERATION_ACTUAL__C
WHERE WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10' AND ISDELETED = FALSE
);

-- Delete WO Operations
DELETE FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10' AND ISDELETED = FALSE
);

-- Delete WO Components
DELETE FROM WORK_ORDER_COMPONENTS__C
WHERE WORK_ORDERID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10' AND ISDELETED = FALSE
);

-- Reset WO-TEST-10 status back to Planned
UPDATE WORK_ORDER__C
SET STATUS__C            = 'Planned',
    QUANTITY_ACCEPTED__C = NULL,
    QTY_COMPLETED__C     = NULL,
    QTY_IN_PROGRESS__C   = NULL
WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10'
  AND ISDELETED = FALSE;


-- =============================================================================
-- SECTION 8: VERIFICATION QUERIES
-- =============================================================================

SELECT '--- ITEM DIVISION FIX ---' AS CHK;
SELECT ID, NAME, DIVISION__C, IS_ACTIVE__C
FROM ITEM__C
WHERE ID IN ('ITEM000001','ITEM000002','ITEM000003','ITEM000006')
  AND ISDELETED = FALSE;

SELECT '--- ROUTING FOR ITEM000003 ---' AS CHK;
SELECT r.ID, r.REVISION__C, r.INVENTORY_ITEM__C, r.IS_ACTIVE__C,
       r.EFFECTIVE_FROM__C, r.EFFECTIVE_TO__C
FROM ROUTING__C r
WHERE r.INVENTORY_ITEM__C = 'ITEM000003'
  AND r.IS_ACTIVE__C = TRUE;

SELECT '--- ROUTING OPERATIONS ---' AS CHK;
SELECT ro.ID, ro.OPERATION_NUMBER__C, ro.OPERATION_TYPE__C,
       ro.WORK_CENTERID__C, ro.SCHEDULE_TYPE__C,
       wc.NAME AS WC_NAME, wc.CENTER_STATUS__C
FROM ROUTING_OPERATION__C ro
LEFT JOIN WORK_CENTER__C wc ON wc.ID = ro.WORK_CENTERID__C
WHERE ro.ROUTING_MASTERID__C = (
    SELECT ID FROM ROUTING__C
    WHERE INVENTORY_ITEM__C = 'ITEM000003'
      AND IS_ACTIVE__C = TRUE AND REVISION__C = 'REV-1'
    LIMIT 1
)
ORDER BY ro.OPERATION_NUMBER__C;

SELECT '--- GL PERIODS ---' AS CHK;
SELECT ID, NAME, PERIOD_START_DATE__C, PERIOD_END_DATE__C, FISCAL_YEAR__C
FROM GL_PERIOD__C
WHERE FISCAL_YEAR__C = 'FY2026';

SELECT '--- LEDGER MAPPING (WORCPT) ---' AS CHK;
SELECT ID, TRANSACTION_ID__C, CREDIT_ACCOUNT__C, DEBIT_ACCOUNT__C
FROM LEDGER_MAPPING__C
WHERE TRANSACTION_ID__C = 'WORCPT' AND ISDELETED = FALSE;

SELECT '--- WO-TEST-10 STATUS ---' AS CHK;
SELECT ID, WORK_ORDER_NUMBER__C, STATUS__C, WORK_ORDER_TYPE__C,
       PARENT_ITEM__C, INVENTORY_ITEM__C, DIVISION_ID__C,
       QTY_REQUIRED__C, WORK_ORDER_TOTAL_COST__C, DUE_DATE__C
FROM WORK_ORDER__C
WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10' AND ISDELETED = FALSE;

SELECT '--- INVENTORY FOR BOM COMPONENTS (DIV000001) ---' AS CHK;
SELECT ibl.ID, ibl.NAME, ibl.ITEM_NO__C, ibl.DIVISION__C,
       ibl.QUANTITY__C, ibl.LOT_NO__C, ibl.LOCATION__C
FROM INVENTORY_ITEM_BY_LOCATION__C ibl
WHERE ibl.DIVISION__C = 'DIV000001'
  AND ibl.ITEM_NO__C IN ('ITEM000001','ITEM000002','ITEM000006')
  AND ibl.ISDELETED = FALSE;

SELECT '--- SETUP COMPLETE: READY FOR DEMO ---' AS CHK;


-- =============================================================================
-- =============================================================================
-- ==                     DEMO EXECUTION SCRIPT                               ==
-- =============================================================================
-- =============================================================================
-- Run each step one at a time, verifying the result before proceeding.
-- =============================================================================


-- =============================================================================
-- STEP 1: EXTRACT WORK ORDER COMPONENTS
-- =============================================================================
-- Expected: SUCCESS – 3 components created (Steel Rod, Lubricant, Packaging Carton)

    CALL EXTRACT_WORK_ORDER_COMPONENTS('WO-TEST-10');

    -- Verify components
    SELECT 'STEP 1 - Components' AS CHK, woc.*
    FROM WORK_ORDER_COMPONENTS__C woc
    WHERE woc.WORK_ORDERID__C = (
        SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10'
    ) AND woc.ISDELETED = FALSE;

    -- Status should still be 'Planned'
    SELECT 'STEP 1 - WO Status' AS CHK, STATUS__C
    FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10';


-- =============================================================================
-- STEP 2: EXTRACT WORK ORDER OPERATIONS
-- =============================================================================
-- Expected: SUCCESS – 3 operations created (OP 10, 20, 30)
-- WO Status changes: Planned → Allocated

    CALL EXTRACT_WORK_ORDER_OPERATIONS('WO-TEST-10');

    -- Verify operations
    SELECT 'STEP 2 - Operations' AS CHK, woo.ID, woo.NAME,
           woo.OPERATION_NUMBER__C, woo.WORK_CENTER_ID__C,
           woo.RUN_STANDARD_HOURS__C, woo.STANDARD_MACHINE_HOURS__C,
           woo.SETUP_HOUR__C, woo.OPERATION_ACTIVE__C
    FROM WORK_ORDER_OPERATION__C woo
    WHERE woo.WORK_ORDER_ID__C = (
        SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10'
    ) AND woo.ISDELETED = FALSE
    ORDER BY woo.OPERATION_NUMBER__C;

    -- Status should now be 'Allocated'
    SELECT 'STEP 2 - WO Status (expect: Allocated)' AS CHK, STATUS__C
    FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10';


-- =============================================================================
-- STEP 3: GENERATE WORK ORDER PICKLIST
-- =============================================================================
-- Expected: SUCCESS – Picklist header + lines created
-- WO Status changes: Allocated → Pick List records generated

    CALL GENERATE_WORK_ORDER_PICKLIST('WO-TEST-10', FALSE);

    -- Verify picklist header
    SELECT 'STEP 3 - Picklist Header' AS CHK, ph.*
    FROM PICKLIST_HEADER__C ph
    WHERE ph.WORK_ORDER_ID__C = (
        SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10'
    ) AND ph.ISDELETED = FALSE;

    -- Verify picklist lines
    SELECT 'STEP 3 - Picklist Lines' AS CHK,
           pl.NAME, pl.COMPONENT_ITEM_ID__C, pl.PICK_QUANTITY__C,
           pl.INVENTORY_LOCATION_ID__C, pl.LOT_REQUIRED__C, pl.SERIAL_REQUIRED__C
    FROM PICKLIST_LINE__C pl
    WHERE pl.PICKLIST_ID__C IN (
        SELECT ph.ID FROM PICKLIST_HEADER__C ph
        WHERE ph.WORK_ORDER_ID__C = (
            SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10'
        )
    ) AND pl.ISDELETED = FALSE;

    -- Status should now be 'Pick List records generated'
    SELECT 'STEP 3 - WO Status (expect: Pick List records generated)' AS CHK, STATUS__C
    FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10';


-- =============================================================================
-- STEP 4: WORK ORDER ISSUE
-- =============================================================================
-- Issue ITEM000001 (Steel Rod) component for WO-TEST-10
-- Parameters:
--   P_WORK_ORDER_IDENTIFIER     = 'WO-TEST-10'
--   P_WO_COMPONENT_IDENTIFIER   = <auto-ID of Steel Rod component>
--   P_ISSUE_QUANTITY             = 32 (matching QTY_REQUIRED)
--   P_TRANSACTION_DATE           = '2026-06-30'
--   P_SITE_ID                    = 'SITE000001'
--   P_LOCATION_ID                = 'LOC000001'  (Raw Material Warehouse)
--   P_LOT_NO                     = 'LOT-ST-001'  (Steel Rod is lot-controlled)
--   P_SERIAL_NUMBERS             = NULL (not serial controlled)
--   P_UNIT_MATERIAL_COST         = 30.00
--   P_UNIT_LABOR_COST            = 10.00
--   P_UNIT_OVERHEAD_COST         = 5.50
--   P_ALLOW_OVER_ISSUE           = FALSE
--   P_ALLOW_ISSUE_WITHOUT_PICKLIST = FALSE
--
-- NOTE: The WO_COMPONENT_IDENTIFIER is the auto-generated ID. Use the
--       query below to find it:

    SELECT 'Component IDs for Issue' AS CHK,
           woc.ID AS COMPONENT_ID, woc.NAME,
           woc.INVENTORY_ITEMID__C, woc.QTY_REQUIRED__C
    FROM WORK_ORDER_COMPONENTS__C woc
    WHERE woc.WORK_ORDERID__C = (
        SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10'
    ) AND woc.ISDELETED = FALSE;

-- Replace <STEEL_ROD_COMPONENT_ID> with the actual ID from above (e.g. 'WOC000xxx'):


    CALL WORK_ORDER_ISSUE(
        'WO-TEST-10',                          -- P_WORK_ORDER_IDENTIFIER
        'Steel Rod 10mm',             -- P_WO_COMPONENT_IDENTIFIER (from query above)
        32.000000,                              -- P_ISSUE_QUANTITY
        '2026-06-30'::DATE,                     -- P_TRANSACTION_DATE
        'SITE000001',                           -- P_SITE_ID
        'LOC000001',                            -- P_LOCATION_ID
        'LOT-ST-001',                           -- P_LOT_NO
        NULL,                                   -- P_SERIAL_NUMBERS
        30.000000,                              -- P_UNIT_MATERIAL_COST
        10.000000,                              -- P_UNIT_LABOR_COST
        5.500000,                               -- P_UNIT_OVERHEAD_COST
        FALSE,                                  -- P_ALLOW_OVER_ISSUE
        FALSE                                   -- P_ALLOW_ISSUE_WITHOUT_PICKLIST
    );

    SHOW PROCEDURES LIKE 'GET_WORK_ORDER_DETAILS';

-- NEW CALL
    CALL WORK_ORDER_ISSUE(
    'WO-TEST-10',                      -- P_WORK_ORDER_IDENTIFIER
    'Steel Rod 10mm',                  -- P_WO_COMPONENT_IDENTIFIER
    32.000000,                         -- P_ISSUE_QUANTITY
    '2026-06-30'::DATE,                -- P_TRANSACTION_DATE
    'DIV001 - Raw Material Warehouse', -- P_LOCATION_IDENTIFIER (NAME, not ID)
    'LOT-ST-001',                      -- P_LOT_NO
    NULL,                              -- P_SERIAL_NUMBERS
    30.000000,                         -- P_UNIT_MATERIAL_COST
    10.000000,                         -- P_UNIT_LABOR_COST
    5.500000,                          -- P_UNIT_OVERHEAD_COST
    FALSE,                             -- P_ALLOW_OVER_ISSUE
    FALSE                              -- P_ALLOW_ISSUE_WITHOUT_PICKLIST
);

-- check check

select * from location_id__c;
select * from work_order_component_detail__c where site_id__c = 'SITE000001';
SELECT 
    woc.ID,
    woc.INVENTORY_ITEMID__C,
    i.SERIAL_CONTROLLED__C,
    i.LOT_CONTROLLED__C
FROM WORK_ORDER_COMPONENTS__C woc
JOIN ITEM__C i 
  ON i.ID = woc.INVENTORY_ITEMID__C
WHERE woc.ID = 'WOC000115';

SELECT *
FROM INVENTORY_ITEM_BY_LOCATION__C
WHERE ITEM_NO__C = 'ITEM000001'
  AND SITE_ID__C = 'SITE000001'
  AND LOCATION__C = 'LOC000001'
  AND LOT_NO__C = 'LOT-ST-001';


  SELECT ID, SERIAL_CONTROLLED__C
FROM ITEM__C
WHERE ID = 'ITEM000003';

SELECT ID FROM WORK_ORDER__C
WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10';

SELECT
        ID, QTY_REQUIRED__C, QUANTITY_ISSUED__C, QUANTITY_REMAINING__C,
        QUANTITY_ALLOCATED__C, INVENTORY_ITEMID__C
FROM WORK_ORDER_COMPONENTS__C
WHERE NAME = 'Steel Rod 10mm'
AND WORK_ORDERID__C = 'WO000021';

SELECT * FROM WORK_ORDER_COMPONENTS__C
WHERE WORK_ORDERID__C = 'WO000021';

DESC TABLE WORK_ORDER_ISSUE__C;
DESC TABLE WORK_ORDER_COMPONENT_DETAIL__C;
DESC TABLE COST_TRANSACTIONS__C;
DESC TABLE ITEM_PROJECT__C;

SELECT *
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = 'W0000021';

SELECT *
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = 'WO000021'
  AND OPERATION_NUMBER__C = 10
  AND ISDELETED = FALSE;

-- NOTE: If WO_ISSUE errors on "Item mismatch", that is a known code issue
-- where V_COMP_ITEM_ID is cast as ::BOOLEAN instead of ::VARCHAR in the proc.
-- You may need to fix that cast in wo_issue.sql line ~158.
-- If it still fails, you can skip Step 4 and proceed to Step 5.


-- =============================================================================
-- STEP 5: TIME & QUANTITY BOOKING
-- =============================================================================
-- Book 2 hours of Labor against Operation 10 for 5 qty completed
-- Parameters:
--   P_WORK_ORDER_IDENTIFIER = 'WO-TEST-10'
--   P_OPERATION_NUMBER      = 10
--   P_MFG_USER_ID           = 'MU000001'  (Ravi Kumar, Active)
--   P_BOOKING_TYPE           = 'Labor'
--   P_TRANSACTION_DATE       = '2026-06-30'
--   P_TIME_ENTRY_METHOD      = 'Hours'
--   P_HOURS                  = 2
--   P_QUANTITY               = 5

    CALL TIME_AND_QTY_BOOKING(
        'WO-TEST-10',          -- P_WORK_ORDER_IDENTIFIER
        10,                    -- P_OPERATION_NUMBER (OP 10)
        'Ravi kumar',            -- P_MFG_USER_ID (Ravi Kumar)
        'Labor',               -- P_BOOKING_TYPE
        '2026-06-30'::DATE,    -- P_TRANSACTION_DATE
        'Hours',               -- P_TIME_ENTRY_METHOD
        2,                     -- P_HOURS
        NULL,                  -- P_TIME_IN
        NULL,                  -- P_TIME_OUT
        NULL,                  -- P_TIMER_DURATION
        5,                     -- P_QUANTITY (5 of 10 completed)
        FALSE                  -- P_SETUP_INDICATOR
    );
    

    -- check check
    select * from manufacturing_user__c;

    
    CALL GET_WORK_ORDER_DETAILS('WO-TEST-10');

    SELECT GP.ID, GP.FISCAL_YEAR__C
FROM GL_PERIOD__C GP
WHERE '2026-06-30' BETWEEN GP.PERIOD_START_DATE__C AND GP.PERIOD_END_DATE__C;

SELECT *
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = 'W0000021'
  AND OPERATION_NUMBER__C = 10
  AND ISDELETED = FALSE;

SELECT * FROM COST_TRANSACTIONS__C
WHERE TRANSACTION_ID__C = 'WOTIME';

  select * from work_order_operation__c;

    SHOW PROCEDURES LIKE 'TIME_AND_QTY_BOOKING';
    DESC PROCEDURE TIME_AND_QTY_BOOKING(VARCHAR, NUMBER, VARCHAR, VARCHAR, DATE, VARCHAR, NUMBER, TIMESTAMP_NTZ, TIMESTAMP_NTZ, NUMBER, NUMBER, BOOLEAN);
    
SELECT * FROM WORK_ORDER_OPERATION_ACTUAL__C
WHERE WORK_ORDER_ID__C = 'WO000021';

SELECT * FROM COST_TRANSACTIONS__C
WHERE TRANSACTION_ID__C = 'WOTIME';

SELECT WORK_ORDER_ID__C, OPERATION_NUMBER__C, OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = 'W0000021';


    -- Verify operation hours updated
    SELECT 'STEP 5 - Operation After Booking' AS CHK,
           woo.ID, woo.OPERATION_NUMBER__C, woo.LABOR_HOURS_BOOKED__C,
           woo.MACHINE_HOURS_BOOKED__C, woo.OPERATION_ACTIVE__C
    FROM WORK_ORDER_OPERATION__C woo
    WHERE woo.WORK_ORDER_ID__C = (
        SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10'
    ) AND woo.ISDELETED = FALSE
    ORDER BY woo.OPERATION_NUMBER__C;


-- =============================================================================
-- STEP 6: WORK ORDER RECEIPT
-- =============================================================================
-- Receive 10 units of Hydraulic Pump Model X into Finished Goods Warehouse
-- WO Status changes: Pick List records generated → Receipt completed

    CALL WORK_ORDER_RECEIPT(
        'WO-TEST-10',                                  -- P_WORK_ORDER_IDENTIFIER
        'DIV001 - Finished Goods Warehouse',         -- P_LOCATION_IDENTIFIER (matches Location name)
        '2026-06-30 00:00:00'::TIMESTAMP_NTZ,          -- P_TRANSACTION_DATE
        10.000000,                                      -- P_QTY_TO_ACCEPT (full qty)
        NULL,                                           -- P_LOT_NO
        NULL,                                           -- P_LOT_EXPIRATION_DATE
        NULL,                                           -- P_SERIAL_NO
        FALSE                                           -- P_OVER_RECEIPT_ALLOWED
    );


 -- Check Check

 SELECT ID, NAME, DIVISION_ID__C
FROM LOCATION_ID__C
WHERE DIVISION_ID__C = 'DIV000001';

desc table location_id__c;

SELECT ID,
       PERIOD_START_DATE__C,
       PERIOD_END_DATE__C,
       FISCAL_YEAR__C
FROM GL_PERIOD__C
ORDER BY PERIOD_START_DATE__C;

SELECT *
FROM GL_PERIOD__C
WHERE '2026-06-30' 
      BETWEEN PERIOD_START_DATE__C AND PERIOD_END_DATE__C;
    

    -- Verify final WO status
    SELECT 'STEP 6 - Final WO Status (expect: Receipt completed)' AS CHK,
           wo.ID, wo.WORK_ORDER_NUMBER__C, wo.STATUS__C,
           wo.QTY_REQUIRED__C, wo.QUANTITY_ACCEPTED__C,
           wo.QTY_COMPLETED__C, wo.QTY_IN_PROGRESS__C
    FROM WORK_ORDER__C wo
    WHERE wo.WORK_ORDER_NUMBER__C = 'WO-TEST-10' AND wo.ISDELETED = FALSE;

    -- Verify inventory received into FG Warehouse
    SELECT 'STEP 6 - Inventory After Receipt' AS CHK, ibl.*
    FROM INVENTORY_ITEM_BY_LOCATION__C ibl
    WHERE ibl.ITEM_NO__C = 'ITEM000003'
      AND ibl.DIVISION__C = 'DIV000001'
      AND ibl.ISDELETED = FALSE;


-- =============================================================================
-- DEMO COMPLETE!
-- =============================================================================
-- Summary of status transitions:
--   Planned
--     → (Extract Components) → Planned        [components created]
--     → (Extract Operations) → Allocated       [operations created]
--     → (Generate Picklist)  → Pick List records generated
--     → (WO Issue)           → Pick List records generated  [material issued]
--     → (Time & Qty Booking) → Pick List records generated  [labor booked]
--     → (WO Receipt)         → Receipt completed            [FG received]
-- =============================================================================


-- =============================================================================
-- FULL CLEANUP (uncomment to reset everything)
-- =============================================================================

DELETE FROM WORK_ORDER_ISSUE__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10');

DELETE FROM WORK_ORDER_COMPONENT_DETAIL__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10');

DELETE FROM PICKLIST_LINE__C WHERE PICKLIST_ID__C IN (
    SELECT ph.ID FROM PICKLIST_HEADER__C ph WHERE ph.WORK_ORDER_ID__C = (
        SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10'
));

DELETE FROM PICKLIST_HEADER__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10');

DELETE FROM WORK_ORDER_OPERATION_ACTUAL__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10');

DELETE FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10');

DELETE FROM WORK_ORDER_COMPONENTS__C
WHERE WORK_ORDERID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10');

UPDATE WORK_ORDER__C
SET STATUS__C = 'Planned', QUANTITY_ACCEPTED__C = NULL, QTY_COMPLETED__C = NULL, QTY_IN_PROGRESS__C = NULL
WHERE WORK_ORDER_NUMBER__C = 'WO-TEST-10';
