-- =============================================================================
-- COMPLETE WORK ORDER HAPPY PATH DEMO (10-Step Flow)
-- =============================================================================
-- Forward Flow:
--   Step 0: Create Work Order              → Planned
--   Step 1: Extract WO Components          → Planned
--   Step 2: Extract WO Operations          → Allocated
--   Step 3: Generate WO Picklist           → Pick List records generated
--   Step 4: Work Order Issue (V2)          → Pick List records generated
--   Step 5: Time & Quantity Booking        → Pick List records generated
--   Step 6: Work Order Receipt             → Receipt completed
--
-- Reversal Flow (undo in reverse order):
--   Step 7: Work Order Receipt Reversal    → Pick List records generated
--   Step 8: Time & Qty Booking Reversal    → Pick List records generated
--   Step 9: Work Order Issue Reversal      → Pick List records generated
-- =============================================================================
-- IMPORTANT: After Step 0, note the WO number from the output and replace
--            ALL <WO_NUMBER> placeholders with it (e.g. 'WO-000301').
-- =============================================================================

USE SCHEMA SNOWFLAKE_LEARNING_DB.PUBLIC;


-- FOR REFERENCE:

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





-- ╔══════════════════════════════════════════════════════════════════════════════╗
-- ║                         FORWARD FLOW                                       ║
-- ╚══════════════════════════════════════════════════════════════════════════════╝


-- =============================================================================
-- STEP 0: CREATE WORK ORDER
-- =============================================================================
-- Creates a new Standard WO for Hydraulic Pump Model X, qty=10, due 2026-06-30
-- Expected: SUCCESS → Status = 'Planned'
-- =============================================================================

CALL CREATE_WORK_ORDER(
    'Hydraulic Pump Assembly WO',       -- P_WORK_ORDER_NAME
    'Manufacturing Division',           -- P_DIVISION_NAME   (→ DIV000001)
    'Hydraulic Pump Model X',           -- P_PARENT_ITEM_NAME (→ ITEM000003)
    10.00,                              -- P_QTY_REQUIRED
    '2026-06-30'::DATE,                 -- P_DUE_DATE
    'Manufacturing Automation',         -- P_PROJECT_NAME    (→ PROJ000001)
    'Standard',                         -- P_WORK_ORDER_TYPE
    'CHN'                               -- P_SITE_NAME       (→ SITE000001)
);

-- ┌──────────────────────────────────────────────────────────────────────────┐
-- │  >>> NOTE THE work_order_number FROM THE OUTPUT (e.g. "WO-000301") <<<  │
-- │  Replace <WO_NUMBER> in ALL subsequent steps with this value.           │
-- └──────────────────────────────────────────────────────────────────────────┘

-- VERIFY Step 0:
SELECT 'STEP 0 - Created WO' AS CHK,
       ID, NAME, WORK_ORDER_NUMBER__C, STATUS__C, WORK_ORDER_TYPE__C,
       PARENT_ITEM__C, INVENTORY_ITEM__C, DIVISION_ID__C,
       QTY_REQUIRED__C, WORK_ORDER_TOTAL_COST__C, DUE_DATE__C
FROM WORK_ORDER__C
WHERE NAME = 'Hydraulic Pump Assembly WO' AND ISDELETED = FALSE;


-- =============================================================================
-- STEP 1: EXTRACT WORK ORDER COMPONENTS
-- =============================================================================
-- Pulls BOM for ITEM000003 → creates 3 WO Components
-- Status stays: Planned
-- =============================================================================

CALL EXTRACT_WORK_ORDER_COMPONENTS('<WO_NUMBER>');

-- VERIFY Step 1:
SELECT 'STEP 1 - Components' AS CHK,
       woc.ID, woc.NAME, woc.INVENTORY_ITEMID__C,
       woc.QTY_REQUIRED__C, woc.QUANTITY_REMAINING__C,
       woc.COMPONENT_STATUS__C
FROM WORK_ORDER_COMPONENTS__C woc
WHERE woc.WORK_ORDERID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woc.ISDELETED = FALSE;

SELECT 'STEP 1 - Status (expect: Planned)' AS CHK, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>';


-- =============================================================================
-- STEP 2: EXTRACT WORK ORDER OPERATIONS
-- =============================================================================
-- Pulls Routing → creates 3 WO Operations (OP 10, 20, 30)
-- Status: Planned → Allocated
-- =============================================================================

CALL EXTRACT_WORK_ORDER_OPERATIONS('<WO_NUMBER>');

-- VERIFY Step 2:
SELECT 'STEP 2 - Operations' AS CHK,
       woo.ID, woo.OPERATION_NUMBER__C, woo.WORK_CENTER_ID__C,
       woo.RUN_STANDARD_HOURS__C, woo.STANDARD_MACHINE_HOURS__C,
       woo.LABOR_HOURS_BOOKED__C, woo.OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C woo
WHERE woo.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woo.ISDELETED = FALSE
ORDER BY woo.OPERATION_NUMBER__C;

SELECT 'STEP 2 - Status (expect: Allocated)' AS CHK, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>';


-- =============================================================================
-- STEP 3: GENERATE WORK ORDER PICKLIST
-- =============================================================================
-- Creates Picklist Header + Lines for all 3 components
-- Status: Allocated → Pick List records generated
-- =============================================================================

CALL GENERATE_WORK_ORDER_PICKLIST('<WO_NUMBER>', FALSE);

-- VERIFY Step 3:
SELECT 'STEP 3 - Picklist Header' AS CHK, ph.ID, ph.NAME, ph.STATUS__C
FROM PICKLIST_HEADER__C ph
WHERE ph.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND ph.ISDELETED = FALSE;

SELECT 'STEP 3 - Picklist Lines' AS CHK,
       pl.NAME, pl.COMPONENT_ITEM_ID__C, pl.PICK_QUANTITY__C,
       pl.INVENTORY_LOCATION_ID__C
FROM PICKLIST_LINE__C pl
WHERE pl.PICKLIST_ID__C IN (
    SELECT ph.ID FROM PICKLIST_HEADER__C ph
    WHERE ph.WORK_ORDER_ID__C = (
        SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
    )
) AND pl.ISDELETED = FALSE;

SELECT 'STEP 3 - Status (expect: Pick List records generated)' AS CHK, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>';


-- =============================================================================
-- STEP 4: WORK ORDER ISSUE (V2 — Batch Multi-Component)
-- =============================================================================
-- Issues all 3 components in a single atomic transaction via JSON array.
-- NOTE: Replace the component_id values with actual IDs from Step 1 verify.
--       You can use either the WOC ID (e.g. 'WOC000401') or the NAME.
-- =============================================================================

-- First, get the component IDs to use in the JSON:
SELECT 'Component IDs for Issue JSON' AS CHK,
       woc.ID AS COMPONENT_ID, woc.NAME,
       woc.INVENTORY_ITEMID__C, woc.QTY_REQUIRED__C
FROM WORK_ORDER_COMPONENTS__C woc
WHERE woc.WORK_ORDERID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woc.ISDELETED = FALSE
ORDER BY woc.NAME;

-- Replace <COMP_ID_1>, <COMP_ID_2>, <COMP_ID_3> with actual IDs from above:
-- Typically: Steel Rod=ITEM000001, Lubricant=ITEM000002, Packaging Carton=ITEM000006

CALL WORK_ORDER_ISSUE_V2(
    '<WO_NUMBER>',                          -- P_WORK_ORDER_IDENTIFIER
    '2026-06-30',                           -- P_TRANSACTION_DATE
    '[
      {
        "component_id"       : "<COMP_ID_1>",
        "issue_qty"          : 20,
        "location_name"      : "DIV001 - Raw Material Warehouse",
        "lot_no"             : "LOT-ST-001",
        "serial_list"        : null,
        "unit_material_cost" : 30.00,
        "unit_labor_cost"    : 10.00,
        "unit_overhead_cost" : 5.50
      },
      {
        "component_id"       : "<COMP_ID_2>",
        "issue_qty"          : 10,
        "location_name"      : "DIV001 - Raw Material Warehouse",
        "lot_no"             : null,
        "serial_list"        : null,
        "unit_material_cost" : 80.00,
        "unit_labor_cost"    : 20.00,
        "unit_overhead_cost" : 10.00
      },
      {
        "component_id"       : "<COMP_ID_3>",
        "issue_qty"          : 10,
        "location_name"      : "DIV001 - Raw Material Warehouse",
        "lot_no"             : null,
        "serial_list"        : null,
        "unit_material_cost" : 10.00,
        "unit_labor_cost"    : 0.00,
        "unit_overhead_cost" : 0.00
      }
    ]',
    FALSE,                                  -- P_ALLOW_OVER_ISSUE
    FALSE                                   -- P_ALLOW_ISSUE_WITHOUT_PICKLIST
);

-- VERIFY Step 4:
-- 4a. Issue records created
SELECT 'STEP 4a - Issue Records' AS CHK,
       woi.ID, woi.NAME, woi.COMPONENT_ITEM_ID__C,
       woi.ISSUED_QUANTITY__C, woi.TRANSACTION_DATE__C,
       woi.IS_DELETED__C
FROM WORK_ORDER_ISSUE__C woi
WHERE woi.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woi.IS_DELETED__C = FALSE;

-- 4b. Component Detail records
SELECT 'STEP 4b - Component Details' AS CHK,
       wocd.ID, wocd.NAME, wocd.COMPONENT_ITEM_ID__C,
       wocd.ISSUED_QUANTITY__C, wocd.TOTAL_COMPONENT_COST__C,
       wocd.UNIT_MATERIAL_COST__C, wocd.UNIT_LABOR_COST__C, wocd.UNIT_OVERHEAD_COST__C
FROM WORK_ORDER_COMPONENT_DETAIL__C wocd
WHERE wocd.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND wocd.ISDELETED = FALSE;

-- 4c. Component status updated
SELECT 'STEP 4c - Component Status' AS CHK,
       woc.NAME, woc.QTY_REQUIRED__C, woc.QUANTITY_ISSUED__C,
       woc.QUANTITY_REMAINING__C, woc.COMPONENT_STATUS__C
FROM WORK_ORDER_COMPONENTS__C woc
WHERE woc.WORK_ORDERID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woc.ISDELETED = FALSE;

-- 4d. Inventory decreased
SELECT 'STEP 4d - Inventory After Issue' AS CHK,
       ibl.ITEM_NO__C, ibl.QUANTITY__C, ibl.LOT_NO__C, ibl.LOCATION__C
FROM INVENTORY_ITEM_BY_LOCATION__C ibl
WHERE ibl.DIVISION__C = 'DIV000001'
  AND ibl.ITEM_NO__C IN ('ITEM000001','ITEM000002','ITEM000006')
  AND ibl.ISDELETED = FALSE;

-- 4e. Cost Transactions
SELECT 'STEP 4e - Cost Transactions' AS CHK, ct.*
FROM COST_TRANSACTIONS__C ct
WHERE ct.TRANSACTION_ID__C = 'WOISS'
ORDER BY ct.CREATEDDATE DESC LIMIT 6;

-- 4f. GL Transactions
SELECT 'STEP 4f - GL Transactions' AS CHK, glt.*
FROM GL_TRANSACTIONS__C glt
ORDER BY glt.CREATEDDATE DESC LIMIT 10;

SELECT 'STEP 4 - Status (expect: Pick List records generated)' AS CHK, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>';


-- =============================================================================
-- STEP 5: TIME & QUANTITY BOOKING
-- =============================================================================
-- Book 2 hours of Labor against Operation 10, 5 units completed
-- Status stays: Pick List records generated
-- =============================================================================

-- 5a. Simulate WIP cost accumulation (CREATE_WORK_ORDER sets cost to 0)
UPDATE WORK_ORDER__C
SET WORK_ORDER_TOTAL_COST__C = 45000.00    -- 10 units × $4,500 std cost
WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>' AND ISDELETED = FALSE;

CALL TIME_AND_QTY_BOOKING(
    '<WO_NUMBER>',              -- P_WORK_ORDER_IDENTIFIER
    10,                         -- P_OPERATION_NUMBER (OP 10)
    'Ravi Kumar',               -- P_MFG_USER_IDENTIFIER
    'Labor',                    -- P_BOOKING_TYPE
    '2026-06-30'::DATE,         -- P_TRANSACTION_DATE
    'Hours',                    -- P_TIME_ENTRY_METHOD
    2,                          -- P_HOURS
    NULL,                       -- P_TIME_IN
    NULL,                       -- P_TIME_OUT
    NULL,                       -- P_TIMER_DURATION
    5,                          -- P_QUANTITY
    FALSE                       -- P_SETUP_INDICATOR
);

-- VERIFY Step 5:
-- 5a. Operation hours updated
SELECT 'STEP 5a - Operation After Booking' AS CHK,
       woo.OPERATION_NUMBER__C, woo.LABOR_HOURS_BOOKED__C,
       woo.MACHINE_HOURS_BOOKED__C, woo.OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C woo
WHERE woo.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woo.ISDELETED = FALSE
ORDER BY woo.OPERATION_NUMBER__C;

-- 5b. Operation Actual (qty completed)
SELECT 'STEP 5b - Operation Actual' AS CHK,
       woa.WORK_ORDER_ID__C, woa.OPERATION_ID__C,
       woa.QUANTITY_COMPLETED__C, woa.MFG_USER_ID__C
FROM WORK_ORDER_OPERATION_ACTUAL__C woa
WHERE woa.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
);

-- 5c. Cost & GL Transactions for OPLAB
SELECT 'STEP 5c - Labor Cost Transactions' AS CHK, ct.*
FROM COST_TRANSACTIONS__C ct
WHERE ct.TRANSACTION_ID__C = 'OPLAB'
ORDER BY ct.CREATEDDATE DESC LIMIT 3;

SELECT 'STEP 5 - Status (expect: Pick List records generated)' AS CHK, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>';


-- =============================================================================
-- STEP 6: WORK ORDER RECEIPT
-- =============================================================================
-- Receive 10 units of Hydraulic Pump into Finished Goods Warehouse
-- Status: Pick List records generated → Receipt completed
-- =============================================================================

CALL WORK_ORDER_RECEIPT(
    '<WO_NUMBER>',                                  -- P_WORK_ORDER_IDENTIFIER
    'DIV001 - Finished Goods Warehouse',            -- P_LOCATION_IDENTIFIER
    '2026-06-30 00:00:00'::TIMESTAMP_NTZ,           -- P_TRANSACTION_DATE
    10.000000,                                      -- P_QTY_TO_ACCEPT
    NULL,                                           -- P_LOT_NO
    NULL,                                           -- P_LOT_EXPIRATION_DATE
    NULL,                                           -- P_SERIAL_NO
    FALSE                                           -- P_OVER_RECEIPT_ALLOWED
);

-- VERIFY Step 6:
-- 6a. Final WO status + quantities
SELECT 'STEP 6a - WO Final State' AS CHK,
       wo.WORK_ORDER_NUMBER__C, wo.STATUS__C,
       wo.QTY_REQUIRED__C, wo.QUANTITY_ACCEPTED__C,
       wo.QTY_IN_PROGRESS__C, wo.WORK_ORDER_TOTAL_COST__C
FROM WORK_ORDER__C wo
WHERE wo.WORK_ORDER_NUMBER__C = '<WO_NUMBER>' AND wo.ISDELETED = FALSE;

-- 6b. Finished Goods inventory created
SELECT 'STEP 6b - FG Inventory' AS CHK,
       ibl.ID, ibl.ITEM_NO__C, ibl.LOCATION__C,
       ibl.QUANTITY__C, ibl.DIVISION__C
FROM INVENTORY_ITEM_BY_LOCATION__C ibl
WHERE ibl.ITEM_NO__C = 'ITEM000003'
  AND ibl.DIVISION__C = 'DIV000001'
  AND ibl.ISDELETED = FALSE;

-- 6c. Item Project on-hand increased
SELECT 'STEP 6c - Item Project On-Hand' AS CHK,
       ip.ITEM__C, ip.PROJECT__C, ip.ONHAND_QUANTITY__C
FROM ITEM_PROJECT__C ip
WHERE ip.ITEM__C = 'ITEM000003' AND ip.PROJECT__C = 'PROJ000001';

-- 6d. Cost Transactions for WORCPT
SELECT 'STEP 6d - Receipt Cost Txns' AS CHK, ct.*
FROM COST_TRANSACTIONS__C ct
WHERE ct.TRANSACTION_ID__C = 'WORCPT'
ORDER BY ct.CREATEDDATE DESC LIMIT 3;

SELECT 'STEP 6 - Status (expect: Receipt completed)' AS CHK, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>';


-- ╔══════════════════════════════════════════════════════════════════════════════╗
-- ║                      REVERSAL FLOW                                         ║
-- ║  Reversals are done in reverse order: Receipt → Booking → Issue            ║
-- ╚══════════════════════════════════════════════════════════════════════════════╝


-- =============================================================================
-- STEP 7: WORK ORDER RECEIPT REVERSAL
-- =============================================================================
-- Reverses the full receipt of 10 units
-- Status: Receipt completed → Pick List records generated
-- =============================================================================

CALL WORK_ORDER_RECEIPT_REVERSAL(
    '<WO_NUMBER>',                                  -- P_WORK_ORDER_IDENTIFIER
    'DIV001 - Finished Goods Warehouse',            -- P_LOCATION_IDENTIFIER
    '2026-06-30 12:00:00'::TIMESTAMP_NTZ,           -- P_TRANSACTION_DATE
    10.000000,                                      -- P_QTY_TO_REVERSE
    NULL,                                           -- P_LOT_NO
    NULL,                                           -- P_SERIAL_NO
    'Demo reversal - undo full receipt'             -- P_REVERSAL_REASON
);

-- VERIFY Step 7:
-- 7a. WO status rolled back
SELECT 'STEP 7a - WO After Receipt Reversal' AS CHK,
       wo.WORK_ORDER_NUMBER__C, wo.STATUS__C,
       wo.QTY_REQUIRED__C, wo.QUANTITY_ACCEPTED__C,
       wo.QTY_IN_PROGRESS__C
FROM WORK_ORDER__C wo
WHERE wo.WORK_ORDER_NUMBER__C = '<WO_NUMBER>' AND wo.ISDELETED = FALSE;

-- 7b. FG Inventory decreased (should be 0 or reduced by 10)
SELECT 'STEP 7b - FG Inventory After Reversal' AS CHK,
       ibl.ITEM_NO__C, ibl.LOCATION__C, ibl.QUANTITY__C
FROM INVENTORY_ITEM_BY_LOCATION__C ibl
WHERE ibl.ITEM_NO__C = 'ITEM000003'
  AND ibl.DIVISION__C = 'DIV000001'
  AND ibl.ISDELETED = FALSE;

-- 7c. Item Project on-hand decreased
SELECT 'STEP 7c - Item Project After Reversal' AS CHK,
       ip.ITEM__C, ip.ONHAND_QUANTITY__C
FROM ITEM_PROJECT__C ip
WHERE ip.ITEM__C = 'ITEM000003' AND ip.PROJECT__C = 'PROJ000001';

-- 7d. Reversing Cost Transaction (WORCPTR)
SELECT 'STEP 7d - Reversal Cost Txns' AS CHK, ct.*
FROM COST_TRANSACTIONS__C ct
WHERE ct.TRANSACTION_ID__C = 'WORCPTR'
ORDER BY ct.CREATEDDATE DESC LIMIT 3;

-- 7e. Operations re-activated
SELECT 'STEP 7e - Operations Re-activated' AS CHK,
       woo.OPERATION_NUMBER__C, woo.OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C woo
WHERE woo.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woo.ISDELETED = FALSE
ORDER BY woo.OPERATION_NUMBER__C;

SELECT 'STEP 7 - Status (expect: Pick List records generated)' AS CHK, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>';


-- =============================================================================
-- STEP 8: TIME & QUANTITY BOOKING REVERSAL
-- =============================================================================
-- Reverses the 2 hours of Labor + 5 qty booked in Step 5
-- Status stays: Pick List records generated
-- =============================================================================

CALL TIME_AND_QTY_BOOKING_REVERSAL(
    '<WO_NUMBER>',              -- P_WORK_ORDER_IDENTIFIER
    10,                         -- P_OPERATION_NUMBER (OP 10)
    'Ravi Kumar',               -- P_MFG_USER_IDENTIFIER
    'Labor',                    -- P_BOOKING_TYPE
    '2026-06-30'::DATE,         -- P_TRANSACTION_DATE
    2,                          -- P_HOURS_TO_REVERSE
    5,                          -- P_QUANTITY_TO_REVERSE
    FALSE,                      -- P_SETUP_INDICATOR
    'Demo reversal - undo labor booking'  -- P_REVERSAL_REASON
);

-- VERIFY Step 8:
-- 8a. Operation hours reversed (labor_hours_booked should be 0)
SELECT 'STEP 8a - Operation After Booking Reversal' AS CHK,
       woo.OPERATION_NUMBER__C, woo.LABOR_HOURS_BOOKED__C,
       woo.MACHINE_HOURS_BOOKED__C, woo.OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C woo
WHERE woo.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woo.ISDELETED = FALSE
ORDER BY woo.OPERATION_NUMBER__C;

-- 8b. Operation Actual qty reversed (should be 0)
SELECT 'STEP 8b - Operation Actual After Reversal' AS CHK,
       woa.OPERATION_ID__C, woa.QUANTITY_COMPLETED__C
FROM WORK_ORDER_OPERATION_ACTUAL__C woa
WHERE woa.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
);

-- 8c. Reversing Cost Transaction (OPLABR with REVERSAL sub-id)
SELECT 'STEP 8c - Reversal Cost Txns' AS CHK,
       ct.TRANSACTION_ID__C, ct.TRANSACTION_SUB_ID__C,
       ct.TRANSACTION_QUANTITY__C, ct.EXTENDED_COST__C
FROM COST_TRANSACTIONS__C ct
WHERE ct.TRANSACTION_ID__C IN ('OPLAB','OPLABR')
ORDER BY ct.CREATEDDATE DESC LIMIT 5;

SELECT 'STEP 8 - Status (expect: Pick List records generated)' AS CHK, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>';


-- =============================================================================
-- STEP 9: WORK ORDER ISSUE REVERSAL
-- =============================================================================
-- Reverses all 3 component issues from Step 4
-- NOTE: Get the Issue IDs from WORK_ORDER_ISSUE__C first.
-- =============================================================================

-- First, get the Issue IDs:
SELECT 'Issue IDs for Reversal' AS CHK,
       woi.ID AS ISSUE_ID, woi.NAME, woi.COMPONENT_ITEM_ID__C,
       woi.ISSUED_QUANTITY__C, woi.IS_DELETED__C
FROM WORK_ORDER_ISSUE__C woi
WHERE woi.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woi.IS_DELETED__C = FALSE;

-- Replace <ISSUE_ID_1>, <ISSUE_ID_2>, <ISSUE_ID_3> with actual IDs from above:

CALL WORK_ORDER_ISSUE_REVERSAL(
    '<WO_NUMBER>',                          -- P_WORK_ORDER_IDENTIFIER
    '2026-06-30',                           -- P_TRANSACTION_DATE
    '[
      { "issue_id" : "<ISSUE_ID_1>" },
      { "issue_id" : "<ISSUE_ID_2>" },
      { "issue_id" : "<ISSUE_ID_3>" }
    ]'
);

-- VERIFY Step 9:
-- 9a. Issue records soft-deleted
SELECT 'STEP 9a - Issues After Reversal (all IS_DELETED = TRUE)' AS CHK,
       woi.ID, woi.NAME, woi.COMPONENT_ITEM_ID__C,
       woi.ISSUED_QUANTITY__C, woi.IS_DELETED__C
FROM WORK_ORDER_ISSUE__C woi
WHERE woi.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
);

-- 9b. Component Details soft-deleted
SELECT 'STEP 9b - Component Details (all ISDELETED = TRUE)' AS CHK,
       wocd.ID, wocd.COMPONENT_ITEM_ID__C, wocd.ISSUED_QUANTITY__C, wocd.ISDELETED
FROM WORK_ORDER_COMPONENT_DETAIL__C wocd
WHERE wocd.WORK_ORDER_ID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
);

-- 9c. Component status rolled back to Open
SELECT 'STEP 9c - Component Status (expect: Open, qty_issued=0)' AS CHK,
       woc.NAME, woc.QTY_REQUIRED__C, woc.QUANTITY_ISSUED__C,
       woc.QUANTITY_REMAINING__C, woc.COMPONENT_STATUS__C
FROM WORK_ORDER_COMPONENTS__C woc
WHERE woc.WORK_ORDERID__C = (
    SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>'
) AND woc.ISDELETED = FALSE;

-- 9d. Inventory restored
SELECT 'STEP 9d - Inventory Restored' AS CHK,
       ibl.ITEM_NO__C, ibl.QUANTITY__C, ibl.LOT_NO__C, ibl.LOCATION__C
FROM INVENTORY_ITEM_BY_LOCATION__C ibl
WHERE ibl.DIVISION__C = 'DIV000001'
  AND ibl.ITEM_NO__C IN ('ITEM000001','ITEM000002','ITEM000006')
  AND ibl.ISDELETED = FALSE;

-- 9e. Item Project on-hand restored
SELECT 'STEP 9e - Item Project On-Hand Restored' AS CHK,
       ip.ITEM__C, ip.ONHAND_QUANTITY__C
FROM ITEM_PROJECT__C ip
WHERE ip.ITEM__C IN ('ITEM000001','ITEM000002','ITEM000006')
  AND ip.PROJECT__C = 'PROJ000001';

-- 9f. Reversal Cost Transactions (WOISSR)
SELECT 'STEP 9f - Reversal Cost Txns' AS CHK,
       ct.TRANSACTION_ID__C, ct.ITEM_ID__C,
       ct.TRANSACTION_QUANTITY__C, ct.EXTENDED_COST__C
FROM COST_TRANSACTIONS__C ct
WHERE ct.TRANSACTION_ID__C IN ('WOISS','WOISSR')
ORDER BY ct.CREATEDDATE DESC LIMIT 10;

SELECT 'STEP 9 - Status (expect: Pick List records generated)' AS CHK, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = '<WO_NUMBER>';


-- =============================================================================
-- DEMO COMPLETE!
-- =============================================================================
-- Full Lifecycle Summary:
--
--   FORWARD:
--   Step 0  CREATE_WORK_ORDER             → Planned
--   Step 1  EXTRACT_WORK_ORDER_COMPONENTS → Planned          [3 components]
--   Step 2  EXTRACT_WORK_ORDER_OPERATIONS → Allocated         [3 operations]
--   Step 3  GENERATE_WORK_ORDER_PICKLIST  → Pick List records generated
--   Step 4  WORK_ORDER_ISSUE_V2           → Pick List records generated [issued]
--   Step 5  TIME_AND_QTY_BOOKING          → Pick List records generated [booked]
--   Step 6  WORK_ORDER_RECEIPT            → Receipt completed
--
--   REVERSAL (reverse order):
--   Step 7  WORK_ORDER_RECEIPT_REVERSAL       → Pick List records generated
--   Step 8  TIME_AND_QTY_BOOKING_REVERSAL     → Pick List records generated
--   Step 9  WORK_ORDER_ISSUE_REVERSAL         → Pick List records generated
--
--   Tables affected across the flow:
--     WORK_ORDER__C                    (status, quantities, cost)
--     WORK_ORDER_COMPONENTS__C         (created → issued → reversed)
--     WORK_ORDER_OPERATION__C          (created → hours booked → reversed)
--     WORK_ORDER_OPERATION_ACTUAL__C   (qty completed → reversed)
--     PICKLIST_HEADER__C               (created)
--     PICKLIST_LINE__C                 (created)
--     WORK_ORDER_COMPONENT_DETAIL__C   (created → soft-deleted)
--     WORK_ORDER_ISSUE__C              (created → soft-deleted)
--     INVENTORY_ITEM_BY_LOCATION__C    (decreased → restored)
--     ITEM_PROJECT__C                  (decreased/increased → restored)
--     COST_TRANSACTIONS__C             (WOISS, OPLAB, WORCPT + reversals)
--     GL_TRANSACTIONS__C               (debit/credit entries + reversals)
-- =============================================================================