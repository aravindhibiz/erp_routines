CREATE OR REPLACE PROCEDURE SNOWFLAKE_LEARNING_DB.SANJAY.CREATE_WORK_ORDER("P_WORK_ORDER_NAME" VARCHAR, "P_DIVISION_NAME" VARCHAR, "P_PARENT_ITEM_NAME" VARCHAR, "P_QTY_REQUIRED" NUMBER(12,2), "P_DUE_DATE" DATE, "P_PROJECT_NAME" VARCHAR, "P_WORK_ORDER_TYPE" VARCHAR DEFAULT null, "P_SITE_NAME" VARCHAR DEFAULT null)
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS OWNER
AS '
DECLARE
    V_DIVISION_ID        VARCHAR;
    V_DIVISION_ACTIVE    BOOLEAN;
    V_PARENT_ITEM_ID     VARCHAR;
    V_PARENT_DIVISION    VARCHAR;
    V_PARENT_ITEM_ACTIVE BOOLEAN;
    V_PROJECT_ID         VARCHAR;
    V_PROJECT_DIVISION   VARCHAR;
    V_SITE_ID            VARCHAR;
    V_SITE_DIVISION      VARCHAR;
    V_WO_NUM             NUMBER;
    V_WO_ID              VARCHAR;
BEGIN

    ------------------------------------------------------------
    -- DEFAULT WORK ORDER TYPE
    ------------------------------------------------------------
    IF (P_WORK_ORDER_TYPE IS NULL OR TRIM(P_WORK_ORDER_TYPE) = '''') THEN
        P_WORK_ORDER_TYPE := ''Standard'';
    END IF;

    IF (P_WORK_ORDER_TYPE NOT IN
        (''Standard'',''Rework'',''Refurbish'',''Disassembly'',''Labor-Only'')) THEN
        RETURN OBJECT_CONSTRUCT(''success'',FALSE,
                                ''message'',''Invalid Work Order Type.'');
    END IF;

        IF (P_QTY_REQUIRED IS NULL OR P_QTY_REQUIRED <= 0) THEN
                RETURN OBJECT_CONSTRUCT(''success'',FALSE,
                                                                ''message'',''Quantity required must be greater than 0.'');
        END IF;

        IF (P_DUE_DATE IS NULL) THEN
                RETURN OBJECT_CONSTRUCT(''success'',FALSE,
                                                                ''message'',''Due Date is required.'');
        END IF;

    ------------------------------------------------------------
    -- VALIDATE DIVISION
    ------------------------------------------------------------
        SELECT Id, Is_Active__c
        INTO :V_DIVISION_ID, :V_DIVISION_ACTIVE
    FROM Division__c
    WHERE Name = :P_DIVISION_NAME
      AND IsDeleted = FALSE
    LIMIT 1;

    IF (V_DIVISION_ID IS NULL) THEN
        RETURN OBJECT_CONSTRUCT(''success'',FALSE,
                                ''message'',''Division not found.'');
    END IF;

        IF (COALESCE(V_DIVISION_ACTIVE, FALSE) = FALSE) THEN
                RETURN OBJECT_CONSTRUCT(''success'',FALSE,
                                                                ''message'',''Division is inactive.'');
        END IF;

    ------------------------------------------------------------
    -- VALIDATE PARENT ITEM
    ------------------------------------------------------------
        SELECT Id, Division__c, Is_Active__c
        INTO :V_PARENT_ITEM_ID, :V_PARENT_DIVISION, :V_PARENT_ITEM_ACTIVE
    FROM Item__c
    WHERE Name = :P_PARENT_ITEM_NAME
      AND IsDeleted = FALSE
    LIMIT 1;

    IF (V_PARENT_ITEM_ID IS NULL OR V_PARENT_DIVISION != V_DIVISION_ID) THEN
        RETURN OBJECT_CONSTRUCT(''success'',FALSE,
                                ''message'',''Invalid Parent Item or division mismatch.'');
    END IF;

    IF (COALESCE(V_PARENT_ITEM_ACTIVE, FALSE) = FALSE) THEN
        RETURN OBJECT_CONSTRUCT(''success'',FALSE,
                                ''message'',''Parent Item is inactive.'');
    END IF;

    ------------------------------------------------------------
    -- VALIDATE PROJECT
    ------------------------------------------------------------
    SELECT Id, Division__c
    INTO :V_PROJECT_ID, :V_PROJECT_DIVISION
    FROM Project__c
    WHERE Name = :P_PROJECT_NAME
      AND IsDeleted = FALSE
    LIMIT 1;

    IF (V_PROJECT_ID IS NULL OR V_PROJECT_DIVISION != V_DIVISION_ID) THEN
        RETURN OBJECT_CONSTRUCT(''success'',FALSE,
                                ''message'',''Invalid Project or division mismatch.'');
    END IF;

    ------------------------------------------------------------
    -- OPTIONAL SITE
    ------------------------------------------------------------
        IF (P_SITE_NAME IS NOT NULL AND TRIM(P_SITE_NAME) <> '''') THEN
        SELECT Id, Division__c
        INTO :V_SITE_ID, :V_SITE_DIVISION
        FROM Site__c
        WHERE Name = :P_SITE_NAME
          AND IsDeleted = FALSE
        LIMIT 1;

        IF (V_SITE_ID IS NULL OR V_SITE_DIVISION != V_DIVISION_ID) THEN
            RETURN OBJECT_CONSTRUCT(''success'',FALSE,
                                    ''message'',''Invalid Site or division mismatch.'');
        END IF;
    END IF;

    ------------------------------------------------------------
    -- INSERT WORK ORDER
    ------------------------------------------------------------
    INSERT INTO Work_Order__c (
        Name,
        IsDeleted,
        Inventory_Item__c,
        Parent_Item__c,
        Site_Id__c,
        Project_Id__c,
        Work_Order_Type__c,
        Qty_Required__c,
        Qty_Completed__c,
        Qty_In_Progress__c,
        Quantity_Ordered__c,
        Quantity_Accepted__c,
        Work_Order_Total_Cost__c,
        Due_Date__c,
        Status__c,
        WO_Closed__c,
        Close_Short_WO__c,
        Division_Id__c
    )
    VALUES (
        :P_WORK_ORDER_NAME,
        FALSE,
        :V_PARENT_ITEM_ID,
        :V_PARENT_ITEM_ID,
        :V_SITE_ID,
        :V_PROJECT_ID,
        :P_WORK_ORDER_TYPE,
        :P_QTY_REQUIRED,
        0,
        0,
        :P_QTY_REQUIRED,
        0,
        0,
        :P_DUE_DATE,
        ''Planned'',
        FALSE,
        FALSE,
        :V_DIVISION_ID
    );

    ------------------------------------------------------------
    -- FETCH LAST INSERTED NUMBER
    ------------------------------------------------------------
        SELECT WO_NUM, Id
    INTO :V_WO_NUM, :V_WO_ID
    FROM Work_Order__c
        WHERE Division_Id__c = :V_DIVISION_ID
            AND Name = :P_WORK_ORDER_NAME
            AND Parent_Item__c = :V_PARENT_ITEM_ID
            AND Project_Id__c = :V_PROJECT_ID
            AND CreatedById = CURRENT_USER
        ORDER BY WO_NUM DESC
        LIMIT 1;

    ------------------------------------------------------------
    -- UPDATE FORMATTED WO NUMBER
    ------------------------------------------------------------
    UPDATE Work_Order__c
    SET Work_Order_Number__c =
        ''WO-'' || LPAD(:V_WO_NUM::STRING, 6, ''0'')
    WHERE Id = :V_WO_ID;

    ------------------------------------------------------------
    -- SUCCESS RESPONSE
    ------------------------------------------------------------
    RETURN OBJECT_CONSTRUCT(
        ''success'', TRUE,
        ''work_order_id'', :V_WO_ID,
        ''work_order_number'',
            ''WO-'' || LPAD(:V_WO_NUM::STRING, 6, ''0''),
        ''status'',''Planned'',
        ''message'',''Work Order created successfully.''
    );

EXCEPTION
    WHEN OTHER THEN
        RETURN OBJECT_CONSTRUCT(
            ''success'',FALSE,
            ''message'',SQLERRM
        );
END;
';