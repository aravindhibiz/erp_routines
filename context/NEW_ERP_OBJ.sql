CREATE OR REPLACE TABLE Sales_Order__c (
    SO_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('SO' || LPAD(SO_NUM::STRING, 6, '0')),
    salesforce_record_id VARCHAR(18),
    ISDELETED BOOLEAN,
    NAME VARCHAR(80) ,
    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),
    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),
    SYSTEMMODSTAMP TIMESTAMP_TZ(9),
    Customer__c VARCHAR(18) REFERENCES Customer__c(ID),
    Order_Total__c NUMBER(10,2),
    Customer_PO__c VARCHAR(100),
    Order_IsClosed__c BOOLEAN,
    Closed_Date__c DATE,
    Close_Short_Order__c BOOLEAN,
    Cancelled__c BOOLEAN,
    Cancelled_Date__c DATE,
    Payment_Terms__c VARCHAR(18) REFERENCES Payment_Terms__c(ID),
    Order_Date__c DATE,
    division__c VARCHAR(18) REFERENCES Division__c(ID),
    order_status__c VARCHAR(20),
    bill_to_address__c VARCHAR(255),
    ship_to_address__c VARCHAR(255),
    order_number__c NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    order_type__c VARCHAR(18),
    PRIMARY KEY (ID)
);
alter table sales_order__c rename column order_number__c to sales_order_number__c;





CREATE OR REPLACE TABLE Sales_Order_Line__c (
    SOL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('SOL' || LPAD(SOL_NUM::STRING, 6, '0')),
    ISDELETED BOOLEAN,
    salesforce_record_id VARCHAR(18),
    NAME VARCHAR(80),
    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),
    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),
    SYSTEMMODSTAMP TIMESTAMP_TZ(9),
    Quantity_Ordered__c NUMBER(16,6),
    Quantity_Issued__c NUMBER(16,6),
    Quantity_Allocated__c NUMBER(16,6),
    Product_MasterId__c VARCHAR(18) REFERENCES Product__c(ID),
    Due_Date__c DATE,
    Required_Date__c DATE,
    Project_Id__c VARCHAR(18) REFERENCES Project__c(ID),
    Site_Id__c VARCHAR(18) REFERENCES Site__c(ID),
    Product_Type__c VARCHAR(255),
    Qty_Packaged__c NUMBER(16,6),
    Qty_shipped__c NUMBER(16,6),
    status NUMBER(10,0),
    unit_price NUMBER(16,6),
    customer_request_date__c DATE,
    sales_order_header__c VARCHAR(18) REFERENCES Sales_Order__c(ID),
    Price_Book__c VARCHAR(18) REFERENCES PRICEBOOK(ID),
    Sales_UOM__c VARCHAR(18) REFERENCES UOM__c(Id),
    Inventory_ItemId__c VARCHAR(18),
    Work_Order_Number__c VARCHAR(18),
    Direct_purchase_this_time__c BOOLEAN,
    Status__c VARCHAR(30),
    PRIMARY KEY (ID)
);

ALTER TABLE Sales_Order_Line__c RENAME COLUMN sales_order_header__c TO sales_order__c;
ALTER TABLE Sales_Order_Line__c ADD COLUMN Sales_order_line_number__c NUMBER(10,0);
ALTER TABLE Sales_Order_Line__c drop COLUMN status;




CREATE OR REPLACE TABLE Bill_of_lading__c (

    BOL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('BOL' || LPAD(BOL_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    salesforce_record_id VARCHAR(18),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    Actual_Del_date DATE,

    Bill_of_Lading_number__c VARCHAR(20),

    Carrier__c VARCHAR(18) REFERENCES Carrier_Code__c(ID),

    Customer__c VARCHAR(18) REFERENCES Customer__c(ID),

    Division__c VARCHAR(18) REFERENCES Division__c(ID),

    FOB__c VARCHAR(18) REFERENCES FOB_Codes__c(ID),

    Freight_Amount__c NUMBER(12,6),

    Freight_Term__c VARCHAR(18) REFERENCES Freight_Term__c(ID),

    Gross_Weight__c NUMBER(10,2),

    Net_Weight__c NUMBER(10,2),

    Number_of_containers__c NUMBER(10,2),

    Scheduled_date DATE,

    Ship_Date DATE,

    Ship_Method VARCHAR(18) REFERENCES Shipping_Method__c(ID),

    PRIMARY KEY (ID)
);



    CREATE OR REPLACE TABLE Shipper_Header__c (

    SH_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('SH' || LPAD(SH_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Ship_To_Address_Zip__c VARCHAR(100),

    Ship_To_Customer_Phone__c VARCHAR(212),

    Ship_To_Address_Country__c VARCHAR(100),

    State__c VARCHAR(100),

    City__c VARCHAR(250),

    Street__c VARCHAR(250),

    Closed__c BOOLEAN,

    Sales_Order__c VARCHAR(18) REFERENCES Sales_Order__c(ID),

    Customer__c VARCHAR(18) REFERENCES Customer__c(ID),

    order_number__c VARCHAR(18) REFERENCES Sales_Order__c(ID),

    shipper_number__c NUMBER(16,0) NOT NULL,

    fully_shipped__c BOOLEAN NOT NULL,

    Packing_slip_no VARCHAR(20),

    Shipping_method VARCHAR(18) REFERENCES Shipping_Method__c(Id),

    PRIMARY KEY (ID)
);

ALTER TABLE Shipper_Header__c RENAME COLUMN shipper_number__c TO Shipper_header_number;
ALTER TABLE Shipper_Header__c DROP COLUMN order_number__c;






CREATE OR REPLACE TABLE Shipper_Line__c (

    SL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('SL' || LPAD(SL_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Shipper_Number__c VARCHAR(18) REFERENCES Shipper_Header__c(ID),

    Date_Shipped__c DATE,

    Unit_Price__c NUMBER(18,2),

    Qty_Shipped__c NUMBER(10,2),

    Product__c VARCHAR(18) REFERENCES Product__c(Id),

    Sales_Order_Line__c VARCHAR(18) REFERENCES Sales_Order_Line__c(ID),

    Qty_packaged__c NUMBER(12,6),

    PRIMARY KEY (ID)
);
ALTER TABLE Shipper_Line__c RENAME COLUMN Shipper_Number__c TO Shipper_Header__c;
ALTER TABLE Shipper_Line__c ADD COLUMN Shipper_Line_Number__c NUMBER(10,0);






CREATE OR REPLACE TABLE Sales_Order_Invoice__c (

    INV_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('INV' || LPAD(INV_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Customer__c VARCHAR(18) REFERENCES Customer__c(ID),

    Sales_Order__c VARCHAR(18) REFERENCES Sales_Order__c(ID),

    Invoice_type__c VARCHAR(40),

    Invoice_Date__c DATE,

    Invoice_Status__c VARCHAR(40),

    Bill_To_Address_Street__c VARCHAR(100),
    Bill_To_Address_City__c VARCHAR(100),
    Bill_To_Address_State__c VARCHAR(100),
    Bill_To_Address_Country__c VARCHAR(100),
    Bill_To_Address_Zip__c VARCHAR(50),

    Phone__c VARCHAR(12),

    Date_Approved__c DATE,

    Date_Transferred__c DATE,

    Due_Date__c DATE,

    Cash_Received__c BOOLEAN,

    Payment_Terms__c VARCHAR(18) REFERENCES Payment_Terms__c(ID),

    Invoice_Total_Amount__c NUMBER(16,2),

    Sales_Order_Invoice_Name__c VARCHAR(80),

    Approved__c BOOLEAN NOT NULL,

    Cancelled__c BOOLEAN NOT NULL,

    Prepayment_Invoice__c BOOLEAN NOT NULL,

    Transferred__c BOOLEAN NOT NULL,

    Bill_to_Name__c VARCHAR(255),

    Contact_Method__c VARCHAR(255),

    Contact_name__c VARCHAR(255),

    Discount_Amount__c NUMBER(16,2),

    Division__c VARCHAR(18) REFERENCES Division__c(ID),

    First_Shipper__c VARCHAR(18) REFERENCES Shipper_Header__c(ID),

    Invoice_Number__c NUMBER AUTOINCREMENT START 1 INCREMENT 1,

    Sales_Invoice_Batch__c VARCHAR(18),

    Sales_Year__c NUMBER(4,0),

    Invoice_Credit_Memo_Link__c VARCHAR(20),

    PRIMARY KEY (ID)
);





CREATE OR REPLACE TABLE Sales_Order_Invoice_Line__c (

    IL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('IL' || LPAD(IL_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Sales_Order__c VARCHAR(18) REFERENCES Sales_Order__c(ID),

    Product__c VARCHAR(18) REFERENCES Product__c(ID),

    Shipper_Line__c VARCHAR(18) REFERENCES Shipper_Line__c(ID),

    Unit_Price__c NUMBER(18,6),

    Discount_Percentage__c NUMBER(3,2),

    Tax_Percentage__c NUMBER(3,2),

    Freight_Charge__c NUMBER(18,2),

    Packaging__c NUMBER(18,2),

    Handling__c NUMBER(10,2),

    Line_Total__c NUMBER(10,2),

    sales_account__c VARCHAR(18),

    Project__c VARCHAR(18) REFERENCES Project__c(ID),

    Sales_Order_Line__c VARCHAR(18) REFERENCES Sales_Order_Line__c(ID),

    Sales_order_invoice__c VARCHAR(18) REFERENCES Sales_Order_Invoice__c(ID),

    Invoice_Line_Number__c VARCHAR(18) REFERENCES Sales_Order_Invoice_Line__c(ID),

    Quantity__c NUMBER(10,2),

    PRIMARY KEY (ID)
);





CREATE OR REPLACE TABLE Sales_order_invoice_batch__c (

    IB_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('IB' || LPAD(IB_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Transferred__c BOOLEAN NOT NULL,

    batch_number__c VARCHAR(30) NOT NULL,

    division_master__c VARCHAR(18) REFERENCES Division__c(ID),

    Closed__c BOOLEAN NOT NULL,

    Approved__c BOOLEAN NOT NULL,

    Date_added__c DATE,

    Date_Approved__c DATE,

    Date_Closed__c DATE,

    Date_Transferred__c DATE,

    PRIMARY KEY (ID)
);
ALTER TABLE Sales_order_invoice__c
ADD CONSTRAINT FK_SALESINV_BATCH
FOREIGN KEY (Sales_Invoice_Batch__c)
REFERENCES Sales_order_invoice_batch__c(Id);




CREATE OR REPLACE TABLE Customer_Invoice__c (

    CI_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('CI' || LPAD(CI_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Payment_Term__c VARCHAR(18) REFERENCES Payment_Terms__c(ID),

    Bill_to_Customer__c VARCHAR(18) REFERENCES Customer__c(ID),

    Amount_Paid__c NUMBER(18,2),

    Date_Invoiced__c DATETIME,

    Date_Paid__c DATETIME,

    Company__c VARCHAR(18) REFERENCES Company__c(ID),

    Void__c BOOLEAN,

    Transaction_Date__c TIMESTAMP,

    PRIMARY KEY (ID)
);


CREATE OR REPLACE TABLE Customer_Invoice_Line__c (

    CIL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('CIL' || LPAD(CIL_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Company__c VARCHAR(18) REFERENCES Company__c(ID),

    Customer_Invoice__c VARCHAR(18) REFERENCES Customer_Invoice__c(ID),

    Customer_Receipt_Line__c VARCHAR(18),

    Product__c VARCHAR(18) REFERENCES Product__c(ID),

    Amount__c NUMBER(16,2),

    Unit_Price__c NUMBER(12,6),

    Quantity__c NUMBER(12,6),

    Void__c BOOLEAN,

    Transaction_Date__c TIMESTAMP,

    PRIMARY KEY (ID)
);

-- ALTER TABLE Customer_Invoice_Line__c
-- ADD CONSTRAINT FK_CustInvLine_Product
-- FOREIGN KEY (Product__c)
-- REFERENCES Product__c(ID);

CREATE OR REPLACE TABLE Sales_Order_Demand__c (

    SOD_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('SOD' || LPAD(SOD_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN NOT NULL,

    Name VARCHAR(80),

    CreatedDate TIMESTAMP_TZ(9) NOT NULL,
    CreatedById VARCHAR(50),

    LastModifiedDate TIMESTAMP_TZ(9) NOT NULL,
    LastModifiedById VARCHAR(50),

    SystemModstamp TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    SO_LineId__c VARCHAR(18) REFERENCES Sales_Order_Line__c(Id),

    Quantity_Per__c NUMBER(16,6),
    Quantity_Issued__c NUMBER(16,6),
    Quantity_Required__c NUMBER(16,6),
    Quantity_Remaining__c NUMBER(16,6),
    Quantity_Allocated__c NUMBER(16,6),

    Project_Id__c VARCHAR(18) REFERENCES Project__c(Id),

    SO_Number__c VARCHAR(18) REFERENCES Sales_Order__c(Id),

    Division__c VARCHAR(18) REFERENCES Division__c(Id),

    Required_Date__c DATE,

    Fixed_Qty__c BOOLEAN NOT NULL,

    Unit_of_Measure__c VARCHAR(18) REFERENCES UOM__c(Id),

    Sales_Order_Line_Number__c NUMBER(11,0),

    Direct_Purchase_Qty__c NUMBER(10,6),

    Price__c NUMBER(10,6),

    Inventory_ItemId__c VARCHAR(18),

    Status__c VARCHAR(30),

    PRIMARY KEY (Id)
);




CREATE OR REPLACE TABLE Sales_order_type__c (

    SOT_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('SOT' || LPAD(SOT_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    Order_Type__c VARCHAR(10),

    Description__c VARCHAR(50),

    Comments__c VARCHAR(255),

    salesforce_record_id VARCHAR(18),

    Freight_sales_account__c VARCHAR(18),

    Handling_sales_account__c VARCHAR(18),

    Packaging_sales_account__c VARCHAR(18),

    PRIMARY KEY (ID)
);




CREATE OR REPLACE TABLE Purchase_Item__c (

    PI_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('PI' || LPAD(PI_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Item_Description__c VARCHAR(100),

    Default_Line_price__c NUMBER(16,6),

    Item_No__c VARCHAR(255),

    Indirect_Item_no__c VARCHAR(50),

    Requisition_lead_time__c NUMERIC(10,2),

    Vendor_lead_time__c NUMBER(16,2),

    Item_type__c VARCHAR(255),

    Conversion_factor__c NUMERIC(18,6),

    Isactive_status__c BOOLEAN,

    PRIMARY KEY (ID)
);




CREATE OR REPLACE TABLE Purchase_Order__c (
    PO_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

    ID VARCHAR(18) AS ('PO' || LPAD(PO_NUM::STRING, 6, '0')),
    -- CI_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    -- ID VARCHAR(18) AS ('CI' || LPAD(CI_NUM::STRING, 6, '0')),

    NAME VARCHAR(80)
        AS ('PUR' || LPAD(PO_NUM::STRING, 6, '0')),   -- ✅ changed here

    ISDELETED BOOLEAN,
    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),
    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),
    SYSTEMMODSTAMP TIMESTAMP_TZ(9),
    salesforce_record_id VARCHAR(18),

    Company__c VARCHAR(18) REFERENCES Company__c(ID),
    Payment_Term__c VARCHAR(18) REFERENCES Payment_Terms__c(ID),
    Currency__c VARCHAR(18) REFERENCES Currency__c(ID),
    Status__c VARCHAR(50),
    Order_Date__c DATE,
    Need_Date__c DATE,
    Supplier__c VARCHAR(18) REFERENCES Vendor__c(ID),
    Order_Total__c NUMBER(16,2),
    Date_Closed__c DATE,
    Actual_Place_Date__c DATE,
    Purchase_Order_Closed__c BOOLEAN,
    Purchase_Order_Number__c VARCHAR(30),
    Lines_notAt_Status8__c NUMBER(18,0),
    Division__c VARCHAR(18) REFERENCES Division__c(ID),
    Maintenance_Currency__c VARCHAR(18) REFERENCES Currency__c(ID),
    Approval_status__c VARCHAR(30),

    PRIMARY KEY (ID)
);




CREATE OR REPLACE TABLE Purchase_Order_Line__c (

    POL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('POL' || LPAD(POL_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80)  AS ('PUR_L-' || LPAD(POL_NUM::STRING, 6, '0')),   

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Purchase_Order__c VARCHAR(18) REFERENCES Purchase_Order__c(ID),

    Item__c VARCHAR(18),

    Order_Quantity__c NUMERIC(12,6),

    Required_quantity__c NUMBER(16,6),

    Accepted_quantity__c NUMBER(16,6),

    Remaining_quantity__c NUMBER(16,6),

    Status__c VARCHAR(20),

    Quantity_Received__c NUMERIC(12,6),

    Quantity_Matched__c NUMERIC(12,6),

    Date_Added__c DATE,

    Need_Date__c DATE,

    Date_Closed__c DATE,

    Unit_Price__c NUMERIC(18,6),

    Amount_Matched__c NUMERIC(16,2),

    Direct_sale_order_line__c VARCHAR(18) REFERENCES Sales_Order_Line__c(ID),

    PRIMARY KEY (ID)
);




CREATE OR REPLACE TABLE Purchase_Receipt__c (

    PR_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS ('PR' || LPAD(PR_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Company_Number__c VARCHAR(18) REFERENCES Company__c(ID),

    Vendor__c VARCHAR(18) REFERENCES Vendor__c(ID),

    Purchase_Order__c VARCHAR(18) REFERENCES Purchase_Order__c(ID),

    Purchase_Order_Line__c VARCHAR(18) REFERENCES Purchase_Order_Line__c(ID),

    Purchase_Item_Master_Id__c VARCHAR(18),

    Quantity_Received__c NUMBER(12,6),

    Receipt_Unit_Price__c NUMBER(12,6),

    Status VARCHAR(50),

    Total_Cost__c NUMBER(12,6),

    Facility__c VARCHAR(18) REFERENCES Division__c(ID),

    Date_Received DATE,

    Quantity_RTV__c NUMBER(16,6),

    Payment_made__c BOOLEAN,

    Packing_slip_no__c VARCHAR(30),

    PRIMARY KEY (ID)
);




CREATE OR REPLACE TABLE PO_Receipt_Line__c (

    PRL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

    ID VARCHAR(18) AS (
        'PRL' || LPAD(PRL_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(250),

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),
    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),
    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    SALESFORCE_RECORD_ID VARCHAR(18),

    PO_RECEIPT__C VARCHAR(18) REFERENCES Purchase_Receipt__c(ID),

    PURCHASE_ORDER__C VARCHAR(18) REFERENCES Purchase_Order__c(ID),

    PURCHASE_ORDER_LINE__C VARCHAR(18) REFERENCES Purchase_Order_Line__c(ID),

    AMOUNT_PAID__C BOOLEAN,

    PURCHASE_ITEM__C VARCHAR(18) REFERENCES Purchase_Item__c(ID),

    RECEIPT_QUANTITY__C NUMBER(16,6),

    QUANTITY_RTV__C NUMBER(16,6),

    RECEIPT_DATE__C DATE,

    UNIT_PRICE__C NUMBER(16,6),

    VENDOR__C VARCHAR(18) REFERENCES Vendor__c(ID),

    QUANTITY_ACCEPTED__C NUMBER(16,6),

    RECEIPT_DATE_NUM__C NUMBER(16,6),

    RECEIPT_NUMBER__C NUMBER(4),

    VENDOR_INVOICE_LINE__C VARCHAR(18),

    VENDOR_INVOICE__C VARCHAR(18),

    LOCATION_ID__C VARCHAR(18),

    QUANTITY_MATCHED__C NUMBER(16,6),

    MATCHED_AMOUNT__C NUMBER(16,6),

    MATCH_STATUS__C VARCHAR(30),

    PACKING_SLIP_NO__C VARCHAR(20),
    PRIMARY KEY(ID)

);




CREATE OR REPLACE TABLE Vendor_Invoice__c (

    VI_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

    ID VARCHAR(18) AS (
        'VI' || LPAD(VI_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Company__c VARCHAR(18),

    Vendor_Invoice_Number__c VARCHAR(50),

    Invoice_Total__c NUMBER(18,6),

    Invoice_Tax__c NUMBER(18,6),

    Batch_No__c NUMBER(10,0),

    PO_Number__c VARCHAR(18),

    PO_Receipt_no__c VARCHAR(18),

    Invoice_Status__c VARCHAR(255),

    Vendor__c VARCHAR(18),

    Vendor_Currency__c VARCHAR(18),

    Invoice_Date__c DATE,

    Cancel_Date__c DATE,

    Cancel_Indicator__c BOOLEAN,

    Due_Date__c DATE,

    Payment_Term__c VARCHAR(18),

    Match_date__c DATE,

    Matched_amount__c NUMBER(16,6),

    Variance_amount__c NUMBER(16,6),
PRIMARY KEY (ID)

);

ALTER TABLE PO_Receipt_Line__c
ADD CONSTRAINT FK_PO_RECEIPT_LINE_VENDOR_INV
FOREIGN KEY (VENDOR_INVOICE__C)
REFERENCES Vendor_Invoice__c(ID);


CREATE OR REPLACE TABLE Vendor_Invoice_Line__c (

    VIL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

    ID VARCHAR(18) AS (
        'VIL' || LPAD(VIL_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Home_currency_net__c NUMBER(18,6),

    Supplier__c VARCHAR(18) REFERENCES Vendor_Invoice__c(ID),

    PO_Receipt__c VARCHAR(18) REFERENCES Purchase_Receipt__c(ID),

    Is_Receipt_Line__c BOOLEAN,

    Invoice_Unit_Price__c NUMBER(18,6),

    Extended_Price__c NUMBER(18,6),

    Invoice_Quantity__c NUMBER(18,6),

    Line_Total__c NUMBER(16,2),

    VAT_Class__c VARCHAR(18) REFERENCES VAT_Class__c(ID),

    PO_Line__c VARCHAR(18) REFERENCES Purchase_Order_Line__c(ID),

    Purchase_Order__c VARCHAR(18) REFERENCES Purchase_Order__c(ID),

    Netvalue__c NUMBER(12,6),

    Receipt_Number__c VARCHAR(18) REFERENCES Purchase_Receipt__c(ID),

    Line_Unit_Number__c NUMBER(16,6),

    Purchase_Item__c VARCHAR(18),

    Purchase_Item_Master__c VARCHAR(18),

    Item_id__c VARCHAR(18),

    Matched_Quantity__c NUMBER(16,6),

    Variance_quantity__c NUMBER(16,6),

    Variance_amount__c NUMBER(16,6),

    PRIMARY KEY (ID)

);





CREATE OR REPLACE TABLE Vendor_Payment__c (

    VP_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS (
        'VP' || LPAD(VP_NUM::STRING, 6, '0')
    ),
    ISDELETED BOOLEAN,
    NAME VARCHAR(80),
    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Status__c VARCHAR(20),

    Supplier_id__c VARCHAR(18) references  Vendor__c(id),

    Payment_Amount__c NUMBER(16,2),

    Currency__c VARCHAR(18) references Currency__c,

    Transaction_Date__c TIMESTAMP_NTZ,

    Date_Paid DATE,

    Payment_Method__c VARCHAR(50),

    PRIMARY KEY (ID)

);





CREATE OR REPLACE TABLE Vendor_Payment_Line__c (

    VPL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,


    ID VARCHAR(18) AS (
        'VPL' || LPAD(VPL_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Vendor_Payment__c VARCHAR(18) references Vendor_Payment__c(ID),

    Vendor_Invoice__c VARCHAR(18) REFERENCES Vendor_Invoice__c(ID),

    Amount__c NUMBER(12,2),

    PRIMARY KEY (ID)

);



CREATE OR REPLACE TABLE Engineering_Item__c (

    ENG_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

   
    ID VARCHAR(18) AS (
        'ENG' || LPAD(ENG_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Active_Status__c BOOLEAN,

    PRIMARY KEY (ID)

);




CREATE OR REPLACE TABLE Item__c (
    ITEM_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

  
    ID VARCHAR(18) AS (
        'ITEM' || LPAD(ITEM_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Company__c VARCHAR(18)
        REFERENCES Company__c(ID),

    Source__c VARCHAR(20),

    Description__c VARCHAR(255),

    Is_Active__c BOOLEAN,

    Division__c VARCHAR(18)
        REFERENCES Division__c(ID),

    Inventory_Source__c VARCHAR(30),

    Item_Name__c VARCHAR(200),

    Serial_Controlled__c BOOLEAN,

    Direct_Purchase_Eligible__c BOOLEAN,

    Lot_Controlled__c BOOLEAN,

    Item_Type__c VARCHAR(20),

    Primary_Vendor__c VARCHAR(18)
        REFERENCES Vendor__c(ID),

    PRIMARY KEY (ID)

);

ALTER TABLE BOM__c ADD COLUMN Parent_Item__c VARCHAR(18);
ALTER TABLE BOM__c
ADD CONSTRAINT FK_BOM_PARENT_ITEM
FOREIGN KEY (Parent_Item__c) REFERENCES Item__c(ID);

ALTER TABLE BOM__c ADD COLUMN Component_Item__c VARCHAR(18);

ALTER TABLE BOM__c
ADD CONSTRAINT FK_BOM_COMPONENT_ITEM
FOREIGN KEY (Component_Item__c) REFERENCES Item__c(ID);

ALTER TABLE Routing__c
ADD CONSTRAINT FK_ROUTING_ITEM
FOREIGN KEY (Inventory_Item__c) REFERENCES Item__c(ID);

ALTER TABLE Product__c
ADD CONSTRAINT FK_PRODUCT_ITEM
FOREIGN KEY (Inventory_Item_Id__c) REFERENCES Item__c(ID);

ALTER TABLE Sales_Order_Line__c
ADD CONSTRAINT FK_SOL_ITEM
FOREIGN KEY (Inventory_ItemId__c)
REFERENCES Item__c(ID);

ALTER TABLE Sales_Order_Demand__c
ADD CONSTRAINT FK_SOD_ITEM
FOREIGN KEY (Inventory_ItemId__c)
REFERENCES Item__c(Id);

ALTER TABLE Purchase_Order_Line__c
ADD CONSTRAINT FK_POL_ITEM
FOREIGN KEY (Item__c)
REFERENCES Purchase_item__c(ID);

ALTER TABLE Purchase_Receipt__c
ADD CONSTRAINT FK_PURCHASE_RECEIPT_ITEM
FOREIGN KEY (Purchase_Item_Master_Id__c)
REFERENCES Item__c(ID);

ALTER TABLE Vendor_Invoice_Line__c
ADD CONSTRAINT FK_VENDOR_INV_LINE_ITEM
FOREIGN KEY (Item_id__c)
REFERENCES Item__c(ID);



CREATE OR REPLACE TABLE Location_Id__c (

    
    LOC_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS (
        'LOC' || LPAD(LOC_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Location_Type__c VARCHAR(40),

    Division_id__c VARCHAR(18)
        REFERENCES Division__c(ID),

    PRIMARY KEY (ID)

);
ALTER TABLE PO_Receipt_Line__c
ADD CONSTRAINT FK_PO_RECEIPT_LINE_LOCATION
FOREIGN KEY (Location_Id__c)
REFERENCES Location_Id__c(ID);

ALTER TABLE Vendor__c
ADD CONSTRAINT FK_VENDOR_LOCATION
FOREIGN KEY (Vendorlocation__c) REFERENCES Location_Id__c(Id);

ALTER TABLE Work_Center__c
ADD CONSTRAINT FK_WORKCENTER_LOCATION
FOREIGN KEY (Issue_Location_ID__c) REFERENCES Location_Id__c(Id);

ALTER TABLE PO_Receipt_Line__c
ADD CONSTRAINT FK_PO_RECEIPT_LINE_LOCATION_NO
FOREIGN KEY (Location_Id__c)
REFERENCES Location_Id__c(ID);




CREATE OR REPLACE TABLE Item_Std__c (

    STD_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

    ID VARCHAR(18) AS (
        'STD' || LPAD(STD_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Item_Id__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Standard_Total_Cost__c NUMBER(18,6),

    PRIMARY KEY (ID)

);





CREATE OR REPLACE TABLE Product_Components__c (


    PC_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

    ID VARCHAR(18) AS (
        'PC' || LPAD(PC_NUM::STRING, 6, '0')
    ),

    IsDeleted BOOLEAN,

    Name VARCHAR(80),

    CreatedDate TIMESTAMP_TZ(9),

    CreatedById VARCHAR(50),

    LastModifiedDate TIMESTAMP_TZ(9),

    LastModifiedById VARCHAR(50),

    SystemModstamp TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Product_Id__c VARCHAR(18)
        REFERENCES Product__c(ID),

    Inventory_Item_Id__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Parent_item__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Component_item__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Qty_Per__c NUMBER(16,6),

    Exclude_from_direct_purchase BOOLEAN,

    PRIMARY KEY (ID)

);







CREATE OR REPLACE TABLE Inventory_Item_By_Location__c (

    
    INVLOC_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS (
        'INVLOC' || LPAD(INVLOC_NUM::STRING, 6, '0')
    ),

    IsDeleted BOOLEAN DEFAULT FALSE ,

    Name VARCHAR(80),

    CreatedDate TIMESTAMP_TZ(9)  default current_timestamp,

    CreatedById VARCHAR(50) default current_user,

    LastModifiedDate TIMESTAMP_TZ(9) default current_timestamp,

    LastModifiedById VARCHAR(50)default current_user,
    SystemModstamp TIMESTAMP_TZ(9)default current_timestamp,

    salesforce_record_id VARCHAR(18),

    Division__c VARCHAR(18)
        REFERENCES Division__c(Id),

    Item_No__c VARCHAR(18)
        REFERENCES Item__c(Id),

    Project__c VARCHAR(18)
        REFERENCES Project__c(Id),

    Site_id__c VARCHAR(18)
        REFERENCES Site__c(Id),

    Location__c VARCHAR(18)
        REFERENCES Location_Id__c(Id),

    Quantity__c NUMBER(10,0),

    Lot_No__c VARCHAR(20),

    Serial_No__c VARCHAR(20),

    Serial_status__c VARCHAR(30),

    Lot_Expiration_Date__c TIMESTAMP_NTZ,

    PRIMARY KEY (Id)

);





	-- CREATEDDATE TIMESTAMP_TZ(9) default current_timestamp,
	-- CREATEDBYID VARCHAR(50) default current_user,
	-- LASTMODIFIEDDATE TIMESTAMP_TZ(9) default current_timestamp,
	-- LASTMODIFIEDBYID VARCHAR(50) default current_user,
	-- SYSTEMMODSTAMP TIMESTAMP_TZ(9) default current_timestamp,



CREATE OR REPLACE TABLE Inventory_Item_by_Site_Project__c (

  
    SP_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

    ID VARCHAR(18) AS (
        'SP' || LPAD(SP_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN DEFAULT FALSE ,

    NAME VARCHAR(80),
    
	CREATEDDATE TIMESTAMP_TZ(9) default current_timestamp,
	CREATEDBYID VARCHAR(50) default current_user,
	LASTMODIFIEDDATE TIMESTAMP_TZ(9) default current_timestamp,
	LASTMODIFIEDBYID VARCHAR(50) default current_user,
	SYSTEMMODSTAMP TIMESTAMP_TZ(9) default current_timestamp,
    

    salesforce_record_id VARCHAR(18),

    Site_Id__c VARCHAR(18)
        REFERENCES Site__c(ID),

    Project_Id__c VARCHAR(18)
        REFERENCES Project__c(ID),

    Inventory_Item_Id__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Quantity_Onhand__c NUMBER(16,6),

    PRIMARY KEY (ID)

);



CREATE OR REPLACE TABLE Item_Project__c (

    IP_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,


    ID VARCHAR(18) AS (
        'IP' || LPAD(IP_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN DEFAULT FALSE ,

    NAME VARCHAR(80),

 
	CREATEDDATE TIMESTAMP_TZ(9) default current_timestamp,
	CREATEDBYID VARCHAR(50) default current_user,
	LASTMODIFIEDDATE TIMESTAMP_TZ(9) default current_timestamp,
	LASTMODIFIEDBYID VARCHAR(50) default current_user,
	SYSTEMMODSTAMP TIMESTAMP_TZ(9) default current_timestamp,

    salesforce_record_id VARCHAR(18),

    Item__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Project__c VARCHAR(18)
        REFERENCES Project__c(ID),

    OnHand_Quantity__c NUMBER(18,6),

    Non_Nettable_Quantity__c NUMBER(18,6),

    Average_Total_Cost__c NUMBER(18,6),

    PRIMARY KEY (ID)

);



CREATE OR REPLACE TABLE Picklist_Header__c (

  
    PLH_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

  
    ID VARCHAR(18) AS (
        'PLH' || LPAD(PLH_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Picklist_Date__c TIMESTAMP,

    Include_Backflush_Components__c BOOLEAN,

    Status__c VARCHAR(20),

    Work_Order_Id__c VARCHAR(18),

    PRIMARY KEY (ID)

);
alter table picklist_header__c add column UNIQ_ID__C VARCHAR(30);




CREATE OR REPLACE TABLE Picklist_Line__c (

  
    PLL_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

  
    ID VARCHAR(18) AS (
        'PLL' || LPAD(PLL_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Picklist_Id__c VARCHAR(18)
        REFERENCES Picklist_Header__c(ID),

    Component_Item_Id__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Pick_Quantity__c NUMBER(12,6),

    Inventory_Location_Id__c VARCHAR(18)
        REFERENCES Inventory_Item_by_Location__c(ID),

    Lot_Required__c BOOLEAN,

    Serial_Required__c BOOLEAN,

    Work_Center_Id__c VARCHAR(18)
        REFERENCES Work_Center__c(ID),

    PRIMARY KEY (ID)

);




CREATE OR REPLACE TABLE Cost_Transactions__c (

    CT_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(25)
        AS ('CT' || LPAD(CT_NUM::STRING, 6, '0')),
    NAME VARCHAR(80)  AS ('COST_' || LPAD(CT_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN DEFAULT FALSE,

    CREATEDDATE TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP(),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP(),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP(),

    salesforce_record_id VARCHAR(18),

    Accounting_Date__c DATE,

    Division__c VARCHAR(18)
        REFERENCES Division__c(ID),

    Item_Id__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Project_Id__c VARCHAR(18)
        REFERENCES Project__c(ID),

    Location_id__c VARCHAR(18)
        REFERENCES Location_Id__c(ID),

    Transaction_id__c VARCHAR(18),

    Transaction_sub_id__c VARCHAR(18),

    Transaction_Quantity__c NUMBER(18,2),

    Unit_Cost__c NUMBER(18,2),

    Extended_Cost__c NUMBER(18,2),

    Qty_Impact__c VARCHAR(1),

    Credit_account__c VARCHAR(18),

    Debit_account__c VARCHAR(18),

    Purchase_order_id__c VARCHAR(18),

    Sales_order_id__c VARCHAR(18),

    PO_receipt_transaction_id__c VARCHAR(18),

    Shipper_line_id__c VARCHAR(18),

    PRIMARY KEY (ID)

);
 

CREATE OR REPLACE TABLE Work_Order__c (


    WO_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

    
    ID VARCHAR(18) AS (
        'WO' || LPAD(WO_NUM::STRING, 6, '0')
    ),
    NAME VARCHAR(80),

      ISDELETED BOOLEAN DEFAULT FALSE,

    CREATEDDATE TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP(),

    CREATEDBYID VARCHAR(50) default current_user,

    LASTMODIFIEDDATE TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP(),

    LASTMODIFIEDBYID VARCHAR(50) default current_user,

    SYSTEMMODSTAMP TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP(),

    salesforce_record_id VARCHAR(18),

    Work_Order_Number__c VARCHAR(20),

    Inventory_Item__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Parent_Item__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Site_Id__c VARCHAR(18)
        REFERENCES Site__c(ID),

    Project_Id__c VARCHAR(18)
        REFERENCES Project__c(ID),

    Work_order_type__c VARCHAR(30),

    Qty_Required__c NUMBER(12,2),

    Qty_Completed__c NUMBER(12,2),

    Qty_In_Progress__c NUMBER(12,2),

    Quantity_Ordered__c NUMBER(16,6),

    Quantity_Accepted__c NUMBER(16,6),

    Work_Order_Total_Cost__c NUMBER(12,2),

    Due_Date__c DATE,

    Schedule_Completion_Date__c DATE,

    Status__c VARCHAR(30),

    WO_Closed__c BOOLEAN,

    Close_Short_WO__c BOOLEAN,

    PRIMARY KEY (ID)

);

ALTER TABLE Picklist_Header__c
ADD CONSTRAINT FK_Picklist_WorkOrder
FOREIGN KEY (Work_Order_Id__c)
REFERENCES Work_Order__c(ID);

ALTER TABLE Sales_Order_Line__c
ADD CONSTRAINT FK_SOL_WORK_ORDER
FOREIGN KEY (Work_Order_Number__c)
REFERENCES Work_Order__c(ID);

Alter table Work_Order__c add column Division_id__c VARCHAR(18) references Division__c(id);



CREATE OR REPLACE TABLE Work_Center_Shop_Calendar__c (

    WCS_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS (
        'WCS' || LPAD(WCS_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    "Date" DATE,

    Machine_Hours_Loaded__c NUMBER(16,6),

    Labor_Hours_Loaded__c NUMBER(16,6),

    Capacity_per_Day_Machine__c NUMBER(16,6),

    Capacity_per_Day_Labor__c NUMBER(16,6),

    Work_Center_Id__c VARCHAR(18)
        REFERENCES Work_Center__c(ID),

    PRIMARY KEY (ID)

);




CREATE OR REPLACE TABLE Work_Order_Operation__c (
    WOO_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS (
        'WOO' || LPAD(WOO_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Operation_Number__c NUMBER(10,0),

    Labor_Hours_Booked__c NUMBER(16,6),

    Machine_Hours_Booked__c NUMBER(16,6),

    Run_Standard_Hours__c NUMBER(16,6),

    Standard_Machine_Hours__c NUMBER(16,6),

    Setup_hour__c NUMBER(16,6),

    Operation_Active__c BOOLEAN,

    Run_Time_Type__c VARCHAR(255),

    Machine_Type__c VARCHAR(255),

    Schedule_Type__c VARCHAR(255),

    WO_Operation_Schedule_Id__c VARCHAR(18),

    WO_Operation_Actual_Id__c VARCHAR(18),

    Work_Order_Id__c VARCHAR(18)
        REFERENCES Work_Order__c(ID),

    Work_Center_Id__c VARCHAR(18)
        REFERENCES Work_Center__c(ID),

    Machine_Number__c VARCHAR(18)
        REFERENCES Machine__c(ID),

    PRIMARY KEY (ID)

);





CREATE OR REPLACE TABLE Work_Order_Operation_Schedule__c (


    WOOS_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,


    ID VARCHAR(18) AS (
        'WOOS' || LPAD(WOOS_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Work_Order_No__c VARCHAR(18)
        REFERENCES Work_Order__c(ID),

    WO_Operation_Id__c VARCHAR(18)
        REFERENCES Work_Order_Operation__c(ID),

    Quantity_Scheduled__c NUMBER(16,6),

    Scheduled_Start_Date__c DATE,

    Scheduled_Completion_Date__c DATE,

    Scheduled_Machine_Hours__c NUMBER(16,6),

    Scheduled_Run_Hours__c NUMBER(16,6),

    PRIMARY KEY (ID)

);
ALTER TABLE Work_Order_Operation__c
ADD CONSTRAINT FK_WO_Operation_Schedule
FOREIGN KEY (WO_Operation_Schedule_Id__c)
REFERENCES Work_Order_Operation_Schedule__c(ID);






CREATE OR REPLACE TABLE Work_Order_Components__c (

   
    WOC_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(25) AS (
        'WOC' || LPAD(WOC_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Quantity_Allocated__c NUMBER(16,6),

    Quantity_Issued__c NUMBER(16,6),

    Quantity_Remaining__c NUMBER(16,6),

    Quantity_Per__c NUMBER(16,6),

    Qty_Required__c NUMBER(16,6),

    Component_Status__c VARCHAR(30),

    Required_Date__c DATE,

    Project_Id__c VARCHAR(18)
        REFERENCES Project__c(ID),

    Site_Id__c VARCHAR(18)
        REFERENCES Site__c(ID),

    Work_OrderId__c VARCHAR(18)
        REFERENCES Work_Order__c(ID),

    Inventory_ItemId__c VARCHAR(18)
        REFERENCES Item__c(ID),

    PRIMARY KEY (ID)

);




CREATE OR REPLACE TABLE Work_Order_Component_Detail__c (

    WOCD_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,

   
    ID VARCHAR(18) AS (
        'WOCD' || LPAD(WOCD_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN DEFAULT FALSE,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP,

    CREATEDBYID VARCHAR(50) DEFAULT CURRENT_USER,

    LASTMODIFIEDDATE TIMESTAMP_TZ(9)DEFAULT CURRENT_TIMESTAMP,

    LASTMODIFIEDBYID VARCHAR(50) DEFAULT CURRENT_USER,

    SYSTEMMODSTAMP TIMESTAMP_TZ(9) DEFAULT CURRENT_TIMESTAMP,

    salesforce_record_id VARCHAR(18),

    Work_Order_Id__c VARCHAR(18)
        REFERENCES Work_Order__c(ID),

    Component_Item_Id__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Site_Id__c VARCHAR(18)
        REFERENCES Site__c(ID),

    Location_Id__c VARCHAR(18)
        REFERENCES Inventory_Item_by_Location__c(ID),

    Project_Id__c VARCHAR(18)
        REFERENCES Project__c(ID),

    Division_Id__c VARCHAR(18)
        REFERENCES Division__c(ID),

    Issued_Quantity__c NUMBER(16,6),

    Lot_No__c VARCHAR(30),

    Serial_Number__c VARCHAR(30),

    Unit_Material_Cost__c NUMBER(16,6),

    Unit_Labor_Cost__c NUMBER(16,6),

    Unit_Overhead_Cost__c NUMBER(16,6),

    Total_Component_Cost__c NUMBER(16,2),

    Sequence_No__c NUMBER(16,0),

    Created_By__c VARCHAR(18),

    Created_Date__c TIMESTAMP,

    Last_Modified_Date__c TIMESTAMP,

    Is_Deleted__c BOOLEAN,

    PRIMARY KEY (ID)

);
alter table work_order_component_detail__c drop column Is_Deleted__c;
alter table work_order_component_detail__c add column UNIQ_ID__C VARCHAR(30);



CREATE OR REPLACE TABLE Work_Order_Issue__c (

    WOI_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS (
        'WOI' || LPAD(WOI_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Work_Order_Id__c VARCHAR(18)
        REFERENCES Work_Order__c(ID),

    Component_Item_Id__c VARCHAR(18)
        REFERENCES Engineering_Item__c(ID),

    Work_Order_Component_Detail_Id__c VARCHAR(18)
        REFERENCES Work_Order_Component_Detail__c(ID),

    Issued_Quantity__c NUMBER(16,6) NOT NULL,

    Transaction_Date__c DATE NOT NULL,

    Site_Id__c VARCHAR(18)
        REFERENCES Site__c(ID),

    Location_Id__c VARCHAR(18)
        REFERENCES Inventory_Item_by_Location__c(ID),

    Project_Id__c VARCHAR(18)
        REFERENCES Project__c(ID),

    Division_Id__c VARCHAR(18)
        REFERENCES Division__c(ID),

    Lot_No__c VARCHAR(30),

    Serial_Numbers__c VARCHAR(20),

    Allocate__c BOOLEAN NOT NULL,

    De_Allocate__c BOOLEAN NOT NULL,

    Allocated_quantity__c NUMBER(16,6),

    Created_By__c VARCHAR(18) NOT NULL,

    Created_Date__c TIMESTAMP NOT NULL,

    Last_Modified_Date__c TIMESTAMP NOT NULL,

    Is_Deleted__c BOOLEAN NOT NULL,

    PRIMARY KEY (ID)

);




CREATE OR REPLACE TABLE Work_Order_Receipt__c (


    WOR_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS (
        'WOR' || LPAD(WOR_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Work_Order_Id__c VARCHAR(18)
        REFERENCES Work_Order__c(ID),

    Inventory_Item_Id__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Site_Id__c VARCHAR(18)
        REFERENCES Site__c(ID),

    Location_Id__c VARCHAR(18)
        REFERENCES Inventory_Item_by_Location__c(ID),

    Project_Id__c VARCHAR(18)
        REFERENCES Project__c(ID),

    Division_Id__c VARCHAR(18)
        REFERENCES Division__c(ID),

    Received_Quantity__c NUMBER(16,6) NOT NULL,

    Transaction_Date__c DATE NOT NULL,

    Operation_Number__c NUMBER(10,0),

    Lot_No__c VARCHAR(30),

    Lot_Expiry__c DATE,

    Serial_Numbers__c STRING,

    Status__c VARCHAR(20),

    Created_By__c VARCHAR(18) NOT NULL,

    Created_Date__c TIMESTAMP NOT NULL,

    Last_Modified_Date__c TIMESTAMP NOT NULL,

    Is_Deleted__c BOOLEAN NOT NULL,

    PRIMARY KEY (ID)

);





CREATE OR REPLACE TABLE Work_Order_Serial__c (


    WOS_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS (
        'WOS' || LPAD(WOS_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    NAME VARCHAR(80),

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Work_Order_Id__c VARCHAR(18)
        REFERENCES Work_Order__c(ID),

    Inventory_Item_Id__c VARCHAR(18)
        REFERENCES Item__c(ID),

    Serial_Number__c VARCHAR(30) NOT NULL,

    Serial_Assigned_Date__c DATE NOT NULL,

    Quantity_Accepted__c NUMBER(16,6),

    Quantity_Scrapped__c NUMBER(16,6),

    Site_Id__c VARCHAR(18)
        REFERENCES Site__c(ID),

    Division_Id__c VARCHAR(18)
        REFERENCES Division__c(ID),

    Work_Order_Type__c VARCHAR(20),

    Created_By__c VARCHAR(18) NOT NULL,

    Created_Date__c TIMESTAMP NOT NULL,

    Last_Modified_Date__c TIMESTAMP NOT NULL,

    Is_Deleted__c BOOLEAN NOT NULL,

    PRIMARY KEY (ID)

);





CREATE OR REPLACE TABLE Work_Order_Operation_Actual__c (
    WOA_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS (
        'WOA' || LPAD(WOA_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Work_Order_Id__c VARCHAR(18)
        REFERENCES Work_Order__c(ID),

    WO_Operation_Id__c VARCHAR(18)
        REFERENCES Work_Order_Operation__c(ID),

    Quantity_Accepted__c NUMBER(16,6),

    Quantity_Moved__c NUMBER(16,6),

    Quantity_Completed__c NUMBER(16,6),

    Quantity_Available__c NUMBER(16,6),

    Actual_Start_Date__c DATE,

    Actual_Completion_Date__c DATE,

    PRIMARY KEY (ID)

);


ALTER TABLE Work_Order_Operation__c
ADD CONSTRAINT FK_WO_Operation_Actual
FOREIGN KEY (WO_Operation_Actual_Id__c)
REFERENCES Work_Order_Operation_Actual__c(ID);





CREATE OR REPLACE TABLE Ledger_mapping__c (

    LM_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    ID VARCHAR(18) AS (
        'LM' || LPAD(LM_NUM::STRING, 6, '0')
    ),

    ISDELETED BOOLEAN,

    CREATEDDATE TIMESTAMP_TZ(9),

    CREATEDBYID VARCHAR(50),

    LASTMODIFIEDDATE TIMESTAMP_TZ(9),

    LASTMODIFIEDBYID VARCHAR(50),

    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    salesforce_record_id VARCHAR(18),

    Transaction_id__c VARCHAR(18),

    Transaction_sub_id__c VARCHAR(18),

    Credit_account__c VARCHAR(18),

    Debit_account__c VARCHAR(18),

    PRIMARY KEY (ID)

);


    
    ALTER TABLE Cost_Transactions__c
    ADD CONSTRAINT FK_CostTxn_Ledger_Main
    FOREIGN KEY (Transaction_id__c)
    REFERENCES Ledger_mapping__c(ID);
    
    ALTER TABLE Cost_Transactions__c
    ADD CONSTRAINT FK_CostTxn_Ledger_Sub
    FOREIGN KEY (Transaction_sub_id__c)
    REFERENCES Ledger_mapping__c(ID);