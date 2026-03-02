-- ============================================================================
-- WORK ORDER FLOW — COMPLETE TESTING GUIDE (UPDATED)
-- ============================================================================
-- Target WO: WO-3001 (Hydraulic Pump, Status = 'Planned', ITEM000003, DIV000001)
-- Target WO: WO-3002 (Gearbox, Status = 'Firm', ITEM000004, DIV000001)
--
-- Flow:
--   1. Extract WO Components
--   2. Extract WO Operations
--   3. Generate WO Picklist
--   4. Work Order Issue
--   5. Time & Qty Booking
--   6. Work Order Receipt
--
-- Common Helper Procedures (used internally by all WO procedures):
--   • GET_WORK_ORDER_DETAILS(P_WO_INPUT)       — Accepts WO Name or WO Number
--   • GET_LOCATION_DETAILS(P_DIVISION_ID, P_LOCATION_NAME) — Accepts Division ID + Location Name
--
-- NOTE: Use WO-3001 for full flow (starts at 'Planned').
--       All procedures accept the WO Number (e.g., 'WO-3001') as the identifier.
-- ============================================================================


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  STEP 0: IDENTIFY YOUR WORK ORDER & REFERENCE DATA                     ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

-- All test WOs and their current status
SELECT ID, NAME, WORK_ORDER_NUMBER__C, STATUS__C, WO_CLOSED__C,
       WORK_ORDER_TYPE__C, INVENTORY_ITEM__C, PARENT_ITEM__C,
       QTY_REQUIRED__C, QTY_COMPLETED__C, QUANTITY_ACCEPTED__C,
       SITE_ID__C, PROJECT_ID__C, DIVISION_ID__C, DUE_DATE__C
FROM WORK_ORDER__C
WHERE ISDELETED = FALSE
  AND WORK_ORDER_NUMBER__C IN ('WO-3001','WO-3002','WO-3003','WO-3004','WO-3005','WO-3006','WO-3007','WO-3008')
ORDER BY WORK_ORDER_NUMBER__C;

-- Available Locations (used for Issue & Receipt)
SELECT ID, NAME, LOCATION_TYPE__C, DIVISION_ID__C
FROM LOCATION_ID__C
WHERE ISDELETED = FALSE
ORDER BY DIVISION_ID__C, NAME;

-- Active Manufacturing Users (used for Time & Qty Booking)
SELECT ID, NAME, USER_STATUS__C
FROM MANUFACTURING_USER__C
WHERE USER_STATUS__C = 'Active' AND ISDELETED = FALSE;

-- Inventory snapshot for DIV000001
SELECT ID, NAME, ITEM_NO__C, QUANTITY__C, LOT_NO__C, SERIAL_NO__C, LOCATION__C, DIVISION__C
FROM INVENTORY_ITEM_BY_LOCATION__C
WHERE DIVISION__C = 'DIV000001' AND ISDELETED = FALSE AND QUANTITY__C > 0
ORDER BY ITEM_NO__C, LOCATION__C;

-- Test the common helper procedures
CALL GET_WORK_ORDER_DETAILS('WO-3001');
CALL GET_LOCATION_DETAILS('DIV000001', 'DIV000001 - Finished Goods Warehouse');


-- ============================================================================
-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  STEP 1: EXTRACT WORK ORDER COMPONENTS                                 ║
-- ║  Procedure: EXTRACT_WORK_ORDER_COMPONENTS(P_WORK_ORDER_IDENTIFIER,     ║
-- ║             P_COMPONENT_ITEM_IDS DEFAULT NULL)                         ║
-- ║  Prereq: WO Status must be 'Planned' or 'Firm'                        ║
-- ║  Effect: Creates rows in WORK_ORDER_COMPONENTS__C from BOM             ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

-- ── BEFORE ──
SELECT 'BEFORE - WO Status' AS CHK, ID, WORK_ORDER_NUMBER__C, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'BEFORE - WO Components' AS CHK, COUNT(*) AS CNT
FROM WORK_ORDER_COMPONENTS__C
WHERE WORK_ORDERID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE;

-- ── CALL ──
CALL EXTRACT_WORK_ORDER_COMPONENTS('WO-3001');

-- Optional: Extract only specific component items
-- CALL EXTRACT_WORK_ORDER_COMPONENTS('WO-3001', 'ITEM000001,ITEM000002');

-- ── AFTER ──
SELECT 'AFTER - WO Status' AS CHK, ID, WORK_ORDER_NUMBER__C, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'AFTER - WO Components' AS CHK,
       NAME, INVENTORY_ITEMID__C, QTY_REQUIRED__C, QUANTITY_ISSUED__C,
       QUANTITY_REMAINING__C, QUANTITY_PER__C, COMPONENT_STATUS__C
FROM WORK_ORDER_COMPONENTS__C
WHERE WORK_ORDERID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY NAME;


-- ============================================================================
-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  STEP 2: EXTRACT WORK ORDER OPERATIONS                                 ║
-- ║  Procedure: EXTRACT_WORK_ORDER_OPERATIONS(P_WORK_ORDER_IDENTIFIER)     ║
-- ║  Prereq: WO Status must be 'Planned' or 'Firm'                        ║
-- ║  Effect: Creates rows in WORK_ORDER_OPERATION__C from Routing          ║
-- ║          Changes WO Status → 'Allocated'                               ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

-- ── BEFORE ──
SELECT 'BEFORE - WO Status' AS CHK, ID, WORK_ORDER_NUMBER__C, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'BEFORE - WO Operations' AS CHK, COUNT(*) AS CNT
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE;

-- ── CALL ──
CALL EXTRACT_WORK_ORDER_OPERATIONS('WO-3001');

-- ── AFTER ──
SELECT 'AFTER - WO Status (expect: Allocated)' AS CHK, ID, WORK_ORDER_NUMBER__C, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'AFTER - WO Operations' AS CHK,
       NAME, OPERATION_NUMBER__C, WORK_CENTER_ID__C, SETUP_HOUR__C,
       RUN_STANDARD_HOURS__C, STANDARD_MACHINE_HOURS__C,
       LABOR_HOURS_BOOKED__C, MACHINE_HOURS_BOOKED__C, OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY OPERATION_NUMBER__C;


-- ============================================================================
-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  STEP 3: GENERATE WORK ORDER PICKLIST                                  ║
-- ║  Procedure: GENERATE_WORK_ORDER_PICKLIST(P_WORK_ORDER_IDENTIFIER,      ║
-- ║             P_INCLUDE_BACKFLUSH_COMPONENTS DEFAULT FALSE)              ║
-- ║  Prereq: WO must have components; status 'Allocated' or above          ║
-- ║  Effect: Creates PICKLIST_HEADER__C + PICKLIST_LINE__C rows            ║
-- ║          Changes WO Status → 'Pick List records generated'             ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

-- ── BEFORE ──
SELECT 'BEFORE - WO Status' AS CHK, ID, WORK_ORDER_NUMBER__C, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'BEFORE - Picklist Headers' AS CHK, COUNT(*) AS CNT
FROM PICKLIST_HEADER__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE;

SELECT 'BEFORE - Picklist Lines' AS CHK, COUNT(*) AS CNT
FROM PICKLIST_LINE__C
WHERE PICKLIST_ID__C IN (
    SELECT ID FROM PICKLIST_HEADER__C
    WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
) AND ISDELETED = FALSE;

SELECT 'BEFORE - Inventory (DIV000001)' AS CHK,
       ID, NAME, ITEM_NO__C, QUANTITY__C, LOT_NO__C, LOCATION__C
FROM INVENTORY_ITEM_BY_LOCATION__C
WHERE DIVISION__C = 'DIV000001' AND ISDELETED = FALSE AND QUANTITY__C > 0
ORDER BY ITEM_NO__C;

-- ── CALL ──
CALL GENERATE_WORK_ORDER_PICKLIST('WO-3001');

-- Optional: Include backflush components
-- CALL GENERATE_WORK_ORDER_PICKLIST('WO-3001', TRUE);

-- ── AFTER ──
SELECT 'AFTER - WO Status (expect: Pick List records generated)' AS CHK,
       ID, WORK_ORDER_NUMBER__C, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'AFTER - Picklist Header' AS CHK, *
FROM PICKLIST_HEADER__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE;

SELECT 'AFTER - Picklist Lines' AS CHK,
       pl.NAME, pl.COMPONENT_ITEM_ID__C, pl.PICK_QUANTITY__C,
       pl.INVENTORY_LOCATION_ID__C, pl.LOT_NO__C, pl.SERIAL_NO__C, pl.SHORTAGE__C
FROM PICKLIST_LINE__C pl
WHERE pl.PICKLIST_ID__C IN (
    SELECT ID FROM PICKLIST_HEADER__C
    WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
) AND pl.ISDELETED = FALSE
ORDER BY pl.NAME;

SELECT 'AFTER - Component Status' AS CHK,
       NAME, INVENTORY_ITEMID__C, QTY_REQUIRED__C, QUANTITY_ISSUED__C,
       QUANTITY_REMAINING__C, COMPONENT_STATUS__C
FROM WORK_ORDER_COMPONENTS__C
WHERE WORK_ORDERID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY NAME;


-- ============================================================================
-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  STEP 4: WORK ORDER ISSUE (Material Issue)                             ║
-- ║  Procedure: WORK_ORDER_ISSUE(                                          ║
-- ║    P_WORK_ORDER_IDENTIFIER, P_WO_COMPONENT_IDENTIFIER,                ║
-- ║    P_ISSUE_QUANTITY, P_TRANSACTION_DATE,                               ║
-- ║    P_SITE_ID, P_LOCATION_ID,                                          ║
-- ║    P_LOT_NO, P_SERIAL_NUMBERS,                                        ║
-- ║    P_UNIT_MATERIAL_COST, P_UNIT_LABOR_COST, P_UNIT_OVERHEAD_COST,     ║
-- ║    P_ALLOW_OVER_ISSUE, P_ALLOW_ISSUE_WITHOUT_PICKLIST)                ║
-- ║  Prereq: WO Status >= 'Pick List records generated'                    ║
-- ║  Effect: Creates WORK_ORDER_COMPONENT_DETAIL__C                        ║
-- ║          Creates WORK_ORDER_ISSUE__C                                   ║
-- ║          Creates COST_TRANSACTIONS__C + GL_TRANSACTION__C              ║
-- ║          Decrements INVENTORY_ITEM_BY_LOCATION__C                      ║
-- ║          Updates component issued qty & status                         ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

-- ⚠ LOOKUP: Get the WO Component ID to issue against
SELECT ID AS COMPONENT_ID, NAME, INVENTORY_ITEMID__C, QTY_REQUIRED__C, QUANTITY_ISSUED__C, COMPONENT_STATUS__C
FROM WORK_ORDER_COMPONENTS__C
WHERE WORK_ORDERID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY NAME;

-- ⚠ LOOKUP: Get inventory location ID for the component item
SELECT ID AS INV_LOCATION_ID, NAME, ITEM_NO__C, QUANTITY__C, LOT_NO__C, SERIAL_NO__C, LOCATION__C
FROM INVENTORY_ITEM_BY_LOCATION__C
WHERE DIVISION__C = 'DIV000001' AND QUANTITY__C > 0 AND ISDELETED = FALSE
ORDER BY ITEM_NO__C;

-- ── BEFORE ──
SELECT 'BEFORE - WO Status' AS CHK, ID, WORK_ORDER_NUMBER__C, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'BEFORE - Component Detail Count' AS CHK, COUNT(*) AS CNT
FROM WORK_ORDER_COMPONENT_DETAIL__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE);

SELECT 'BEFORE - WO Issue Count' AS CHK, COUNT(*) AS CNT
FROM WORK_ORDER_ISSUE__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE);

SELECT 'BEFORE - Cost Transactions' AS CHK, COUNT(*) AS CNT
FROM COST_TRANSACTIONS__C WHERE ISDELETED = FALSE;

SELECT 'BEFORE - GL Transactions' AS CHK, COUNT(*) AS CNT
FROM GL_TRANSACTION__C WHERE ISDELETED = FALSE;

SELECT 'BEFORE - Inventory Levels' AS CHK,
       ID, NAME, ITEM_NO__C, QUANTITY__C, LOT_NO__C, LOCATION__C
FROM INVENTORY_ITEM_BY_LOCATION__C
WHERE DIVISION__C = 'DIV000001' AND ISDELETED = FALSE
ORDER BY ITEM_NO__C;

-- ── CALL ──
-- ⚠ REPLACE <COMPONENT_ID> and <LOCATION_ID> with actual IDs from lookups above
CALL WORK_ORDER_ISSUE(
    'WO-3001',                    -- P_WORK_ORDER_IDENTIFIER (WO Number)
    '<COMPONENT_ID>',             -- P_WO_COMPONENT_IDENTIFIER (from WORK_ORDER_COMPONENTS__C.ID)
    5,                            -- P_ISSUE_QUANTITY
    CURRENT_DATE(),               -- P_TRANSACTION_DATE
    'SITE000001',                 -- P_SITE_ID
    '<LOCATION_ID>',              -- P_LOCATION_ID (INVENTORY_ITEM_BY_LOCATION__C.ID for that item)
    '<LOT_NO>',                   -- P_LOT_NO (e.g., 'LOT-STR-01' or NULL)
    NULL,                         -- P_SERIAL_NUMBERS (comma-separated or NULL)
    48.00,                        -- P_UNIT_MATERIAL_COST
    0.00,                         -- P_UNIT_LABOR_COST
    0.00,                         -- P_UNIT_OVERHEAD_COST
    FALSE,                        -- P_ALLOW_OVER_ISSUE
    FALSE                         -- P_ALLOW_ISSUE_WITHOUT_PICKLIST
);

-- ── AFTER ──
SELECT 'AFTER - WO Status' AS CHK, ID, WORK_ORDER_NUMBER__C, STATUS__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'AFTER - Component Issued Qty' AS CHK,
       NAME, INVENTORY_ITEMID__C, QTY_REQUIRED__C, QUANTITY_ISSUED__C,
       QUANTITY_REMAINING__C, COMPONENT_STATUS__C
FROM WORK_ORDER_COMPONENTS__C
WHERE WORK_ORDERID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY NAME;

SELECT 'AFTER - Component Details' AS CHK,
       NAME, COMPONENT_ITEM_ID__C, ISSUED_QUANTITY__C, LOT_NO__C, SERIAL_NUMBER__C,
       UNIT_MATERIAL_COST__C, TOTAL_COMPONENT_COST__C
FROM WORK_ORDER_COMPONENT_DETAIL__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE;

SELECT 'AFTER - WO Issue Records' AS CHK,
       NAME, COMPONENT_ITEM_ID__C, ISSUED_QUANTITY__C, LOT_NO__C, SERIAL_NUMBERS__C
FROM WORK_ORDER_ISSUE__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE;

SELECT 'AFTER - Cost Transactions (latest)' AS CHK,
       NAME, ITEM_ID__C, TRANSACTION_QUANTITY__C, UNIT_COST__C, EXTENDED_COST__C,
       DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C, TRANSACTION_ID__C
FROM COST_TRANSACTIONS__C WHERE ISDELETED = FALSE
ORDER BY CREATEDDATE DESC LIMIT 10;

SELECT 'AFTER - Inventory Levels (compare with BEFORE)' AS CHK,
       ID, NAME, ITEM_NO__C, QUANTITY__C, LOT_NO__C, LOCATION__C
FROM INVENTORY_ITEM_BY_LOCATION__C
WHERE DIVISION__C = 'DIV000001' AND ISDELETED = FALSE
ORDER BY ITEM_NO__C;


-- ============================================================================
-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  STEP 5: TIME & QUANTITY BOOKING                                       ║
-- ║  Procedure: TIME_AND_QTY_BOOKING(                                      ║
-- ║    P_WORK_ORDER_IDENTIFIER, P_OPERATION_NUMBER,                        ║
-- ║    P_MFG_USER_ID, P_BOOKING_TYPE,                                      ║
-- ║    P_TRANSACTION_DATE, P_TIME_ENTRY_METHOD,                            ║
-- ║    P_HOURS, P_TIME_IN, P_TIME_OUT, P_TIMER_DURATION,                  ║
-- ║    P_QUANTITY, P_SETUP_INDICATOR)                                      ║
-- ║  Prereq: WO Status IN ('Pick List records generated',                  ║
-- ║          'Partial Receipt', 'Receipt completed')                       ║
-- ║  Effect: Creates COST_TRANSACTIONS__C for labor/machine                ║
-- ║          Updates WORK_ORDER_OPERATION__C (hours booked)                ║
-- ║          Creates/Updates WORK_ORDER_OPERATION_ACTUAL__C                ║
-- ║          Creates GL_TRANSACTION__C entries                             ║
-- ║          May deactivate operation if qty completed >= qty required      ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

-- ⚠ LOOKUP: Get operation numbers from Step 2
SELECT ID, NAME, OPERATION_NUMBER__C, OPERATION_ACTIVE__C,
       LABOR_HOURS_BOOKED__C, MACHINE_HOURS_BOOKED__C, WORK_CENTER_ID__C
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY OPERATION_NUMBER__C;

-- ── BEFORE ──
SELECT 'BEFORE - WO Operation Hours' AS CHK,
       NAME, OPERATION_NUMBER__C, LABOR_HOURS_BOOKED__C, MACHINE_HOURS_BOOKED__C, OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY OPERATION_NUMBER__C;

SELECT 'BEFORE - Operation Actuals' AS CHK, COUNT(*) AS CNT
FROM WORK_ORDER_OPERATION_ACTUAL__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE;

SELECT 'BEFORE - Cost Transactions' AS CHK, COUNT(*) AS CNT
FROM COST_TRANSACTIONS__C WHERE ISDELETED = FALSE;

SELECT 'BEFORE - GL Transactions' AS CHK, COUNT(*) AS CNT
FROM GL_TRANSACTION__C WHERE ISDELETED = FALSE;

-- ── CALL (Labor Booking — Hours method) ──
-- ⚠ Replace <OP_NUMBER> with actual operation number (e.g., 10, 20, 30)
CALL TIME_AND_QTY_BOOKING(
    'WO-3001',                    -- P_WORK_ORDER_IDENTIFIER
    10,                           -- P_OPERATION_NUMBER (from WO operations lookup above)
    'USR000001',                  -- P_MFG_USER_ID (must be Active)
    'Labor',                      -- P_BOOKING_TYPE ('Labor' or 'Machine')
    CURRENT_DATE(),               -- P_TRANSACTION_DATE
    'Hours',                      -- P_TIME_ENTRY_METHOD ('Hours', 'TimeInOut', 'Timer')
    8,                            -- P_HOURS
    NULL,                         -- P_TIME_IN  (for 'TimeInOut')
    NULL,                         -- P_TIME_OUT (for 'TimeInOut')
    NULL,                         -- P_TIMER_DURATION (for 'Timer')
    10,                           -- P_QUANTITY (units completed)
    FALSE                         -- P_SETUP_INDICATOR
);

-- ── Alternative: Machine Booking with TimeInOut ──
-- CALL TIME_AND_QTY_BOOKING(
--     'WO-3001', 10, 'USR000001', 'Machine', CURRENT_DATE(),
--     'TimeInOut', NULL,
--     '2026-04-01 08:00:00'::TIMESTAMP_NTZ,
--     '2026-04-01 12:00:00'::TIMESTAMP_NTZ,
--     NULL, 5, FALSE
-- );

-- ── Alternative: Timer method ──
-- CALL TIME_AND_QTY_BOOKING(
--     'WO-3001', 10, 'USR000001', 'Labor', CURRENT_DATE(),
--     'Timer', NULL, NULL, NULL,
--     120,    -- P_TIMER_DURATION (minutes → resolved as hours)
--     5, FALSE
-- );

-- ── AFTER ──
SELECT 'AFTER - WO Operation Hours (should increase)' AS CHK,
       NAME, OPERATION_NUMBER__C, LABOR_HOURS_BOOKED__C, MACHINE_HOURS_BOOKED__C, OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY OPERATION_NUMBER__C;

SELECT 'AFTER - Operation Actuals' AS CHK, *
FROM WORK_ORDER_OPERATION_ACTUAL__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE;

SELECT 'AFTER - Cost Transactions (latest)' AS CHK,
       NAME, ITEM_ID__C, TRANSACTION_QUANTITY__C, UNIT_COST__C, EXTENDED_COST__C,
       DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C, TRANSACTION_ID__C
FROM COST_TRANSACTIONS__C WHERE ISDELETED = FALSE
ORDER BY CREATEDDATE DESC LIMIT 10;

SELECT 'AFTER - GL Transactions (latest)' AS CHK, *
FROM GL_TRANSACTION__C WHERE ISDELETED = FALSE
ORDER BY CREATEDDATE DESC LIMIT 10;


-- ============================================================================
-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  STEP 6: WORK ORDER RECEIPT                                            ║
-- ║  Procedure: WORK_ORDER_RECEIPT(                                        ║
-- ║    P_WORK_ORDER_IDENTIFIER,    -- WO Number (e.g., 'WO-3001')         ║
-- ║    P_LOCATION_IDENTIFIER,      -- Location NAME (not ID!)             ║
-- ║    P_TRANSACTION_DATE,         -- TIMESTAMP_NTZ                        ║
-- ║    P_QTY_TO_ACCEPT,            -- Quantity to receive                  ║
-- ║    P_LOT_NO DEFAULT NULL,                                              ║
-- ║    P_LOT_EXPIRATION_DATE DEFAULT NULL,                                 ║
-- ║    P_SERIAL_NO DEFAULT NULL,                                           ║
-- ║    P_OVER_RECEIPT_ALLOWED DEFAULT FALSE)                               ║
-- ║                                                                        ║
-- ║  Internally calls:                                                     ║
-- ║    • GET_WORK_ORDER_DETAILS(P_WORK_ORDER_IDENTIFIER)                   ║
-- ║    • GET_LOCATION_DETAILS(division_id, P_LOCATION_IDENTIFIER)          ║
-- ║                                                                        ║
-- ║  Prereq: WO Status IN ('Pick List records generated',                  ║
-- ║          'Partial Receipt', 'Receipt completed')                       ║
-- ║          WO must NOT be closed                                         ║
-- ║          At least one active operation must exist                       ║
-- ║                                                                        ║
-- ║  Effect: Upserts INVENTORY_ITEM_BY_LOCATION__C (adds finished goods)   ║
-- ║          Updates/Inserts ITEM_PROJECT__C (on-hand qty)                 ║
-- ║          Creates COST_TRANSACTIONS__C (WORCPT)                        ║
-- ║          Creates GL_TRANSACTIONS__C (debit Inventory / credit WIP)    ║
-- ║          Updates WORK_ORDER__C quantities & status                     ║
-- ║          May deactivate operations if Receipt completed                ║
-- ║          Status → 'Partial Receipt' or 'Receipt completed'            ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

-- ⚠ LOOKUP: Available location NAMES for the WO's division
-- NOTE: P_LOCATION_IDENTIFIER is the Location NAME (not the ID!)
--       The procedure internally calls GET_LOCATION_DETAILS to resolve the ID
SELECT ID, NAME, LOCATION_TYPE__C, DIVISION_ID__C
FROM LOCATION_ID__C
WHERE DIVISION_ID__C = 'DIV000001' AND ISDELETED = FALSE
ORDER BY NAME;
-- Typical locations for DIV000001:
--   'DIV000001 - Raw Material Warehouse'
--   'DIV000001 - Production Floor'
--   'DIV000001 - Finished Goods Warehouse'    ← use this for receipt
--   'DIV000001 - Scrap Yard'

-- ── BEFORE ──
SELECT 'BEFORE - WO Status & Quantities' AS CHK,
       ID, WORK_ORDER_NUMBER__C, STATUS__C,
       QTY_REQUIRED__C, QTY_COMPLETED__C, QUANTITY_ACCEPTED__C,
       QTY_IN_PROGRESS__C, WORK_ORDER_TOTAL_COST__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'BEFORE - WO Operations Active Status' AS CHK,
       NAME, OPERATION_NUMBER__C, OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY OPERATION_NUMBER__C;

SELECT 'BEFORE - Finished Good Inventory (ITEM000003)' AS CHK,
       ID, NAME, ITEM_NO__C, QUANTITY__C, LOT_NO__C, SERIAL_NO__C, LOCATION__C
FROM INVENTORY_ITEM_BY_LOCATION__C
WHERE ITEM_NO__C = 'ITEM000003' AND ISDELETED = FALSE;

SELECT 'BEFORE - Item Project (ITEM000003)' AS CHK, *
FROM ITEM_PROJECT__C
WHERE ITEM__C = 'ITEM000003' AND ISDELETED = FALSE;

SELECT 'BEFORE - Cost Transactions' AS CHK, COUNT(*) AS CNT
FROM COST_TRANSACTIONS__C WHERE ISDELETED = FALSE;

SELECT 'BEFORE - GL Transactions' AS CHK, COUNT(*) AS CNT
FROM GL_TRANSACTIONS__C WHERE ISDELETED = FALSE;

-- ── CALL (Partial Receipt — receive 10 of 30 required) ──
CALL WORK_ORDER_RECEIPT(
    'WO-3001',                                        -- P_WORK_ORDER_IDENTIFIER
    'DIV000001 - Finished Goods Warehouse',            -- P_LOCATION_IDENTIFIER (Location NAME!)
    CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,                -- P_TRANSACTION_DATE
    10,                                                -- P_QTY_TO_ACCEPT
    'LOT-HP-001',                                      -- P_LOT_NO (NULL if not lot-controlled)
    NULL,                                              -- P_LOT_EXPIRATION_DATE
    NULL,                                              -- P_SERIAL_NO (NULL if not serial-controlled)
    FALSE                                              -- P_OVER_RECEIPT_ALLOWED
);

-- ── CALL (Second Receipt — receive another 20 to complete) ──
-- CALL WORK_ORDER_RECEIPT(
--     'WO-3001',
--     'DIV000001 - Finished Goods Warehouse',
--     CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
--     20,
--     'LOT-HP-002',
--     NULL, NULL, FALSE
-- );

-- ── CALL (Over-Receipt example — when you receive more than ordered) ──
-- CALL WORK_ORDER_RECEIPT(
--     'WO-3001',
--     'DIV000001 - Finished Goods Warehouse',
--     CURRENT_TIMESTAMP()::TIMESTAMP_NTZ,
--     35,                         -- More than the 30 required
--     'LOT-HP-003',
--     NULL, NULL,
--     TRUE                        -- P_OVER_RECEIPT_ALLOWED = TRUE
-- );

-- ── AFTER ──
SELECT 'AFTER - WO Status & Quantities (expect: Partial Receipt or Receipt completed)' AS CHK,
       ID, WORK_ORDER_NUMBER__C, STATUS__C,
       QTY_REQUIRED__C, QTY_COMPLETED__C, QUANTITY_ACCEPTED__C,
       QTY_IN_PROGRESS__C, WORK_ORDER_TOTAL_COST__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'AFTER - WO Operations Active Status' AS CHK,
       NAME, OPERATION_NUMBER__C, OPERATION_ACTIVE__C
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE)
  AND ISDELETED = FALSE
ORDER BY OPERATION_NUMBER__C;

SELECT 'AFTER - Finished Good Inventory (ITEM000003 — qty should increase)' AS CHK,
       ID, NAME, ITEM_NO__C, QUANTITY__C, LOT_NO__C, SERIAL_NO__C, LOCATION__C
FROM INVENTORY_ITEM_BY_LOCATION__C
WHERE ITEM_NO__C = 'ITEM000003' AND ISDELETED = FALSE;

SELECT 'AFTER - Item Project (ITEM000003 — on-hand should increase)' AS CHK, *
FROM ITEM_PROJECT__C
WHERE ITEM__C = 'ITEM000003' AND ISDELETED = FALSE;

SELECT 'AFTER - Cost Transactions (WORCPT entries)' AS CHK,
       NAME, ITEM_ID__C, TRANSACTION_QUANTITY__C, UNIT_COST__C, EXTENDED_COST__C,
       DEBIT_ACCOUNT__C, CREDIT_ACCOUNT__C, TRANSACTION_ID__C
FROM COST_TRANSACTIONS__C WHERE ISDELETED = FALSE
ORDER BY CREATEDDATE DESC LIMIT 10;

SELECT 'AFTER - GL Transactions (Debit Inventory / Credit WIP)' AS CHK, *
FROM GL_TRANSACTIONS__C WHERE ISDELETED = FALSE
ORDER BY CREATEDDATE DESC LIMIT 10;


-- ============================================================================
-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  FULL AUDIT — CHECK ALL TABLES AFFECTED BY THE FLOW                    ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

-- All procedures in the database
SHOW PROCEDURES IN SCHEMA SNOWFLAKE_LEARNING_DB.PUBLIC;

-- Full WO lifecycle summary for WO-3001
SELECT 'WORK_ORDER' AS TBL, STATUS__C, QTY_REQUIRED__C, QTY_COMPLETED__C, QUANTITY_ACCEPTED__C, WORK_ORDER_TOTAL_COST__C
FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001' AND ISDELETED = FALSE;

SELECT 'COMPONENTS' AS TBL, COUNT(*) AS ROWS_
FROM WORK_ORDER_COMPONENTS__C
WHERE WORK_ORDERID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001') AND ISDELETED = FALSE;

SELECT 'OPERATIONS' AS TBL, COUNT(*) AS ROWS_
FROM WORK_ORDER_OPERATION__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001') AND ISDELETED = FALSE;

SELECT 'PICKLIST_HEADERS' AS TBL, COUNT(*) AS ROWS_
FROM PICKLIST_HEADER__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001') AND ISDELETED = FALSE;

SELECT 'PICKLIST_LINES' AS TBL, COUNT(*) AS ROWS_
FROM PICKLIST_LINE__C
WHERE PICKLIST_ID__C IN (
    SELECT ID FROM PICKLIST_HEADER__C
    WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001')
) AND ISDELETED = FALSE;

SELECT 'COMPONENT_DETAILS' AS TBL, COUNT(*) AS ROWS_
FROM WORK_ORDER_COMPONENT_DETAIL__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001') AND ISDELETED = FALSE;

SELECT 'WO_ISSUES' AS TBL, COUNT(*) AS ROWS_
FROM WORK_ORDER_ISSUE__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001') AND ISDELETED = FALSE;

SELECT 'OPERATION_ACTUALS' AS TBL, COUNT(*) AS ROWS_
FROM WORK_ORDER_OPERATION_ACTUAL__C
WHERE WORK_ORDER_ID__C = (SELECT ID FROM WORK_ORDER__C WHERE WORK_ORDER_NUMBER__C = 'WO-3001') AND ISDELETED = FALSE;

SELECT 'COST_TRANSACTIONS' AS TBL, COUNT(*) AS ROWS_
FROM COST_TRANSACTIONS__C WHERE ISDELETED = FALSE;

SELECT 'GL_TRANSACTIONS' AS TBL, COUNT(*) AS ROWS_
FROM GL_TRANSACTIONS__C WHERE ISDELETED = FALSE;

SELECT 'ITEM_PROJECT' AS TBL, ITEM__C, PROJECT__C, ONHAND_QUANTITY__C
FROM ITEM_PROJECT__C WHERE ITEM__C = 'ITEM000003' AND ISDELETED = FALSE;

SELECT 'FG_INVENTORY' AS TBL, ITEM_NO__C, SUM(QUANTITY__C) AS TOTAL_QTY
FROM INVENTORY_ITEM_BY_LOCATION__C
WHERE ITEM_NO__C = 'ITEM000003' AND ISDELETED = FALSE
GROUP BY ITEM_NO__C;


-- ============================================================================
-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  PROCEDURE SIGNATURES — QUICK REFERENCE                                ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
--
-- ┌─────────────────────────────────────────────────────────────────────────┐
-- │ COMMON HELPERS (called internally by WO procedures)                    │
-- ├─────────────────────────────────────────────────────────────────────────┤
-- │ GET_WORK_ORDER_DETAILS(P_WO_INPUT VARCHAR)                             │
-- │   → Accepts WO Name or WO Number (case-insensitive)                   │
-- │   → Returns JSON with: status, data.work_order_id, data.status,       │
-- │     data.quantity, data.due_date, data.parent_item, data.site_id,     │
-- │     data.project_id__c, data.division_id, data.inventory_item,        │
-- │     data.wo_closed, data.quantity_required, data.quantity_accepted__c, │
-- │     data.wo_total_cost                                                 │
-- │                                                                        │
-- │ GET_LOCATION_DETAILS(P_DIVISION_ID VARCHAR, P_LOCATION_NAME VARCHAR)   │
-- │   → Accepts Division ID + Location Name (matched case-insensitive)    │
-- │   → Looks up LOCATION_ID__C where NAME matches & DIVISION_ID__C match │
-- │   → Returns JSON with: status, data.location_id, data.location_type,  │
-- │     data.inventory_items[] (array of inv records at that location)     │
-- └─────────────────────────────────────────────────────────────────────────┘
--
-- ┌─────────────────────────────────────────────────────────────────────────┐
-- │ WO FLOW PROCEDURES                                                     │
-- ├─────────────────────────────────────────────────────────────────────────┤
-- │ 1. EXTRACT_WORK_ORDER_COMPONENTS(WO_ID, COMPONENT_IDS=NULL)            │
-- │ 2. EXTRACT_WORK_ORDER_OPERATIONS(WO_ID)                                │
-- │ 3. GENERATE_WORK_ORDER_PICKLIST(WO_ID, INCLUDE_BACKFLUSH=FALSE)        │
-- │ 4. WORK_ORDER_ISSUE(WO_ID, COMP_ID, QTY, DATE, SITE, LOC,             │
-- │       LOT, SERIALS, MAT_COST, LAB_COST, OH_COST, OVER, NO_PICK)       │
-- │ 5. TIME_AND_QTY_BOOKING(WO_ID, OP#, USER, TYPE, DATE, METHOD,         │
-- │       HOURS, TIME_IN, TIME_OUT, TIMER, QTY, SETUP)                     │
-- │ 6. WORK_ORDER_RECEIPT(WO_ID, LOCATION_NAME, DATE, QTY,                 │
-- │       LOT=NULL, EXPIRY=NULL, SERIAL=NULL, OVER_RECEIPT=FALSE)          │
-- └─────────────────────────────────────────────────────────────────────────┘
--
-- STATUS FLOW:
--   Planned → (Extract Comp + Ops) → Allocated
--   Allocated → (Generate Picklist) → Pick List records generated
--   Pick List records generated → (Issue + Booking + Receipt) → Partial Receipt
--   Partial Receipt → (More Receipts) → Receipt completed
--   Receipt completed → Closed
-- ============================================================================