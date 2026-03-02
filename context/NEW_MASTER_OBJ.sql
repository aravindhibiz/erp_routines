CREATE OR REPLACE TABLE Currency__c (
    CURR_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('CURR' || LPAD(CURR_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(50),
    CreatedDate TIMESTAMP_TZ(9),
    CreatedById VARCHAR(50),
    LastModifiedDate TIMESTAMP_TZ(9),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    currency_code__c VARCHAR(5),
    description__c VARCHAR(255),

    PRIMARY KEY (Id)
);

ALTER TABLE Currency__c ADD COLUMN salesforce_record_id VARCHAR(18);


CREATE OR REPLACE TABLE UOM__c (
    UOM_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('UOM' || LPAD(UOM_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(80),
    CreatedDate TIMESTAMP_TZ(9),
    CreatedById VARCHAR(50),
    LastModifiedDate TIMESTAMP_TZ(9),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    code__c VARCHAR(5),
    description__c VARCHAR(255),
    type__c VARCHAR(50),

    PRIMARY KEY (Id)
);

ALTER TABLE UOM__c ADD COLUMN salesforce_record_id VARCHAR(18);


CREATE OR REPLACE TABLE FOB_Codes__c (
    FOB_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('FOB' || LPAD(FOB_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(50),
    CreatedDate TIMESTAMP_TZ(9),
    CreatedById VARCHAR(50),
    LastModifiedDate TIMESTAMP_TZ(9),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    fob_code__c VARCHAR(20),
    Description__c VARCHAR(255),
    owner_transfer_point__c VARCHAR(50),
    freight_responsibility__c VARCHAR(50),
    isactive__c BOOLEAN,

    PRIMARY KEY (Id)
);

ALTER TABLE FOB_Codes__c ADD COLUMN salesforce_record_id VARCHAR(18);

CREATE OR REPLACE TABLE Freight_Term__c (
    FRT_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('FRT' || LPAD(FRT_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(50),
    CreatedDate TIMESTAMP_TZ(9),
    CreatedById VARCHAR(50),
    LastModifiedDate TIMESTAMP_TZ(9),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    freight_code__c VARCHAR(20),
    Description__c VARCHAR(255),
    payment_type__c VARCHAR(50),
    fob_associated__c VARCHAR(18) REFERENCES FOB_Codes__c(Id),
    Is_Active__c BOOLEAN,

    PRIMARY KEY (Id)
);

ALTER TABLE Freight_Term__c ADD COLUMN salesforce_record_id VARCHAR(18);

CREATE OR REPLACE TABLE Shipping_Method__c (
    SHIP_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('SHIP' || LPAD(SHIP_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(50),
    CreatedDate TIMESTAMP_TZ(9),
    CreatedById VARCHAR(50),
    LastModifiedDate TIMESTAMP_TZ(9),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    ship_code__c VARCHAR(20),
    Description__c VARCHAR(255),
    transport_mode__c VARCHAR(100),
    transit_time__c NUMBER(3),

    PRIMARY KEY (Id)
);

ALTER TABLE Shipping_Method__c ADD COLUMN salesforce_record_id VARCHAR(18);





CREATE OR REPLACE TABLE Carrier_Code__c (
    CAR_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('CAR' || LPAD(CAR_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(50),
    CreatedDate TIMESTAMP_TZ(9),
    CreatedById VARCHAR(50),
    LastModifiedDate TIMESTAMP_TZ(9),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    Description__c VARCHAR(255),
    carrier_type__c VARCHAR(50),
    carrier_std_code__c VARCHAR(50),
    Tracking_url__c VARCHAR(255),

    PRIMARY KEY (Id)
);

ALTER TABLE Carrier_Code__c ADD COLUMN salesforce_record_id VARCHAR(18);

CREATE OR REPLACE TABLE User__c (
    USR_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('USR' || LPAD(USR_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(80),
    CreatedDate TIMESTAMP_TZ(9),
    CreatedById VARCHAR(50),
    LastModifiedDate TIMESTAMP_TZ(9),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    FirstName VARCHAR(40),
    LastName VARCHAR(40),
    Email VARCHAR(128),
    IsActive BOOLEAN,
    UserType VARCHAR(40),
    TimeZoneSidKey VARCHAR(40),
    LocaleSidKey VARCHAR(40),
    LanguageLocaleKey VARCHAR(40),

    PRIMARY KEY (Id)
);

ALTER TABLE User__c ADD COLUMN salesforce_record_id VARCHAR(18);

ALTER TABLE "ORDER"
ADD CONSTRAINT FK_ORDER_USER_AUTH
FOREIGN KEY (COMPANYAUTHORIZEDBY) REFERENCES User__c(ID);

ALTER TABLE "CASE"
ADD CONSTRAINT FK_CASE_OWNER
FOREIGN KEY (OWNER) REFERENCES User__c(ID);

ALTER TABLE CASE_COMMENTS
ADD CONSTRAINT FK_CASECOMMENTS_USER
FOREIGN KEY (USER) REFERENCES User__c(ID);

CREATE OR REPLACE TABLE Company__c (
    COMP_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('COMP' || LPAD(COMP_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(80),
    CreatedById VARCHAR(50),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    Description__c VARCHAR(255),
    Is_Active__c BOOLEAN,

    CreatedDate DATETIME,
    LastModifiedDate DATETIME,

    Currency__c VARCHAR(18) REFERENCES Currency__c(Id),

    PRIMARY KEY (Id)
);

ALTER TABLE Company__c ADD COLUMN salesforce_record_id VARCHAR(18);

ALTER TABLE Company__c ADD COLUMN Company_Code__c VARCHAR(20);


CREATE OR REPLACE TABLE Division__c (
    DIV_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('DIV' || LPAD(DIV_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(80),
    CreatedById VARCHAR(50),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    Description__c VARCHAR(255),

    Company_Id__c VARCHAR(18) REFERENCES Company__c(Id),

    Cost_Method__c VARCHAR(255),
    CreatedDate TIMESTAMP,
    LastModifiedDate TIMESTAMP,
    Is_Active__c BOOLEAN,

    PRIMARY KEY (Id)
);

ALTER TABLE Division__c ADD COLUMN salesforce_record_id VARCHAR(18);

ALTER TABLE Division__c ADD COLUMN Division_Code__c VARCHAR(20);

ALTER TABLE PRODUCT2
ADD CONSTRAINT FK_PRODUCT2_SALES_DIVISION
FOREIGN KEY (Sales_Division)
REFERENCES Division__c(Id);

ALTER TABLE PRODUCT2
ADD CONSTRAINT FK_PRODUCT2_INVENTORY_DIVISION
FOREIGN KEY (Inventory_Division)
REFERENCES Division__c(Id);

CREATE OR REPLACE TABLE Site__c (
    SITE_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('SITE' || LPAD(SITE_NUM::STRING, 6, '0')),

    IsDeleted BOOLEAN,
    Name VARCHAR(80),
    CreatedDate TIMESTAMP_TZ(9),
    CreatedById VARCHAR(50),
    LastModifiedDate TIMESTAMP_TZ(9),
    LastModifiedById VARCHAR(50),
    SystemModstamp TIMESTAMP_TZ(9),

    Division__c VARCHAR(18) REFERENCES Division__c(Id),

    Site_no__c VARCHAR(5),
    Description__c VARCHAR(50),

    Related_site__c VARCHAR(18) REFERENCES Site__c(Id),

    Location_account__c VARCHAR(18) REFERENCES ACCOUNT(Id),

    PRIMARY KEY (Id)
);

ALTER TABLE Site__c ADD COLUMN salesforce_record_id VARCHAR(18);

ALTER TABLE Site__c ADD COLUMN Site_Code__c VARCHAR(20);

CREATE OR REPLACE TABLE Project__c (
    PROJ_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('PROJ' || LPAD(PROJ_NUM::STRING, 6, '0')),

    Name VARCHAR(80),
    Description__c VARCHAR(255),

    Division__c VARCHAR(18) REFERENCES Division__c(Id),

    CreatedDate TIMESTAMP,
    LastModifiedDate TIMESTAMP,
    IsDeleted BOOLEAN,

    PRIMARY KEY (Id)
);

ALTER TABLE Project__c ADD COLUMN salesforce_record_id VARCHAR(18);

ALTER TABLE Project__c ADD COLUMN Project_Code__c VARCHAR(20);

CREATE OR REPLACE TABLE Vendor__c (
    VEND_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('VEND' || LPAD(VEND_NUM::STRING, 6, '0')),

    Name VARCHAR(50),
    Vendor_No__c VARCHAR(50),

    company__c VARCHAR(18) REFERENCES Company__c(Id),
    divid__c VARCHAR(18) REFERENCES Division__c(Id),

    status__c VARCHAR(50),

    custcur__c VARCHAR(18) REFERENCES Currency__c(Id),
    currency_code__c VARCHAR(20),

    Vendor_lead_time__c NUMBER(16,6),
    vendor_shipment__c NUMBER(16,6),

    Direct_material__c BOOLEAN,
    Indirect_material__c BOOLEAN,
    hold_for_payment__c BOOLEAN,

    Default_Shipping_Method__c VARCHAR(18) REFERENCES Shipping_Method__c(Id),
    Default_FOB_Code__c VARCHAR(18) REFERENCES FOB_Codes__c(Id),
    Default_Carrier_Code__c VARCHAR(18) REFERENCES Carrier_Code__c(Id),
    Default_Freight_Term__c VARCHAR(18) REFERENCES Freight_Term__c(Id),

    tax_exempt__c BOOLEAN,
    service_indicator__c BOOLEAN,
    inactive__c BOOLEAN,

    Default_Company__c VARCHAR(18) REFERENCES Company__c(Id),

    PRIMARY KEY (Id)
);
ALTER TABLE Vendor__c ADD COLUMN salesforce_record_id VARCHAR(18);
    ALTER TABLE Vendor__c ADD COLUMN Payment_terms VARCHAR(18);
    -- ALTER TABLE Vendor__c
    -- ADD CONSTRAINT FK_VENDOR_PAYMENT_TERMS
    -- FOREIGN KEY (Payment_terms) REFERENCES Payment_Terms__c(Id);
    
    ALTER TABLE Vendor__c ADD COLUMN vat_class__c VARCHAR(18);
        -- ALTER TABLE Vendor__c
        -- ADD CONSTRAINT FK_VENDOR_VAT_CLASS
        -- FOREIGN KEY (vat_class__c) REFERENCES VAT_Class__c(Id);
    ALTER TABLE Vendor__c RENAME COLUMN Payment_Terms TO Payment_Terms__c;
    ALTER TABLE Vendor__c RENAME COLUMN vendor_shipment__c  TO vendor_shipment_lead_time__c;
    ALTER TABLE Vendor__c RENAME COLUMN  Direct_material__c TO Direct_material_indicator__c;
    ALTER TABLE Vendor__c RENAME COLUMN Indirect_material__c  TO Indirect_material_indicator__c;
    ALTER TABLE Vendor__c ADD COLUMN Vendorlocation__c VARCHAR(18);	
    -- ALTER TABLE Vendor__c
    -- ADD CONSTRAINT FK_VENDOR_LOCATION
    -- FOREIGN KEY (Vendorlocation__c) REFERENCES Location_Id__c(Id);
    ALTER TABLE Vendor__c drop COLUMN inactive__c ;
  ALTER TABLE Vendor__c add COLUMN Is_Active__c boolean;
alter table Vendor__c drop column Default_Company__c;
    
CREATE OR REPLACE TABLE Address__c (
    ADDR_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('ADDR' || LPAD(ADDR_NUM::STRING, 6, '0')),

    Name VARCHAR(80),

    own__c VARCHAR(50),

    company_id__c VARCHAR(18) REFERENCES Company__c(Id),
    divid__c VARCHAR(18) REFERENCES Division__c(Id),
    vendid__c VARCHAR(18) REFERENCES Vendor__c(Id),

    dflt__c BOOLEAN,

    addr1__c VARCHAR(100),
    addr2__c VARCHAR(100),
    addr3__c VARCHAR(100),

    email__c VARCHAR(20),
    city__c VARCHAR(100),
    country__c VARCHAR(100),
    iscountry__c VARCHAR(20),
    phone__c VARCHAR(20),
    stateprov__c VARCHAR(20),
    street__c VARCHAR(255),

    verified__c BOOLEAN,

    addr_type__c VARCHAR(50),

    website__c VARCHAR(100),
    zipcode__c VARCHAR(20),

    PRIMARY KEY (Id)
);

    ALTER TABLE Address__c ADD COLUMN salesforce_record_id VARCHAR(18);
    -- ALTER TABLE Address__c ADD COLUMN addr_type__c VARCHAR(30);
    ALTER TABLE Address__c ADD COLUMN custid__c VARCHAR(18);

    
    alter table vendor__c add column vendor_address__c varchar(18) references Address__c(Id);
    alter table company__c add column Address_c varchar(18) references Address__c(Id);
    alter table division__c add column Address__c varchar(18) references Address__c(Id);

    
CREATE OR REPLACE TABLE Customer__c (
    CUST_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('CUST' || LPAD(CUST_NUM::STRING, 6, '0')),

    Name VARCHAR(80),
    custno__c VARCHAR(50),

    company__c VARCHAR(18) REFERENCES Company__c(Id),
    divid__c VARCHAR(18) REFERENCES Division__c(Id),

    status__c VARCHAR(50),

    custcur__c VARCHAR(18) REFERENCES Currency__c(Id),
    currency_code__c VARCHAR(20),

    credit_hold__c BOOLEAN,
    credit_limit__c NUMBER(18,2),

    tax_exempt__c BOOLEAN,

    Default_Shipping_Method__c VARCHAR(18) REFERENCES Shipping_Method__c(Id),
    Default_FOB_Code__c VARCHAR(18) REFERENCES FOB_Codes__c(Id),

    CreatedDate TIMESTAMP_TZ(9),
    LastModifiedDate TIMESTAMP_TZ(9),

    PRIMARY KEY (Id)
);

ALTER TABLE Address__c
    ADD CONSTRAINT FK_ADDRESS_CUSTOMER
    FOREIGN KEY (custid__c) REFERENCES Customer__c(Id);
    
    ALTER TABLE Customer__c ADD COLUMN Customer_Address__c VARCHAR(18) REFERENCES Address__c(Id);
    ALTER TABLE Customer__c ADD COLUMN salesforce_record_id VARCHAR(18);
    ALTER TABLE Customer__c ADD COLUMN Payment_Terms__c VARCHAR(18);
    ALTER TABLE Customer__c ADD COLUMN vat_class__c VARCHAR(18);
    ALTER TABLE Customer__c ADD COLUMN  Customer_Lead_Time__c NUMBER(16,6);
    ALTER TABLE Customer__c ADD COLUMN Customer_Inactive__c BOOLEAN;
    -- ALTER TABLE Customer__c ADD COLUMN Customer_Address__c VARCHAR(18) REFERENCES Address__c(Id);
    ALTER TABLE Customer__c ADD COLUMN IsDeleted BOOLEAN;
    

    
    ALTER TABLE Customer__c DROP COLUMN currency_code__c;
    ALTER TABLE "ORDER" ADD CONSTRAINT FK_ORDER_CUSTOMER_AUTH FOREIGN KEY (CUSTOMERAUTHORIZEDBY) REFERENCES Customer__c(ID);
    
    ALTER TABLE Customer__c DROP COLUMN Customer_Inactive__c;
      ALTER TABLE Customer__c add COLUMN Is_Active__c boolean;


CREATE OR REPLACE TABLE Work_Center__c (
    WC_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('WC' || LPAD(WC_NUM::STRING, 6, '0')),

    ISDELETED BOOLEAN,

    CREATEDDATE TIMESTAMP_TZ(9),
    CREATEDBYID VARCHAR(50),
    LASTMODIFIEDDATE TIMESTAMP_TZ(9),
    LASTMODIFIEDBYID VARCHAR(50),
    SYSTEMMODSTAMP TIMESTAMP_TZ(9),

    Work_center_no__c VARCHAR(10),
    description__c VARCHAR(255),

    Division__c VARCHAR(18) REFERENCES Division__c(Id),

    Center_Status__c VARCHAR(50),

    Labor_Capacity__c NUMBER(16,6),
    Machine_Production__c NUMBER(16,6),
    Labor_Day_Length_hrs__c NUMBER(16,6),
    Machine_Day_Length_hrs__c NUMBER(16,6),

    Schedule_Factor__c NUMBER(16,6),
    Queue_Days__c NUMBER(16,6),

    Name VARCHAR(80),

    PRIMARY KEY (Id)
);

ALTER TABLE Work_Center__c ADD COLUMN salesforce_record_id VARCHAR(18);
    ALTER TABLE Work_Center__c ADD COLUMN Issue_Location_ID__c VARCHAR(18);
    -- ALTER TABLE Work_Center__c
    -- ADD CONSTRAINT FK_WORKCENTER_LOCATION
    -- FOREIGN KEY (Issue_Location_ID__c) REFERENCES Location_Id__c(Id);
  

CREATE OR REPLACE TABLE Labor_Master__c (
    LAB_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('LAB' || LPAD(LAB_NUM::STRING, 6, '0')),

    Labor_Grade_Number__c VARCHAR(10),
    Description__c VARCHAR(255),

    Division__c VARCHAR(18) REFERENCES Division__c(Id),

    Labor_Status__c VARCHAR(50),

    Labor_Hourly_Rate__c NUMBER(16,6),
    Rate_Factor__c NUMBER(16,6),
    Add_amount_per_hour NUMBER(16,6),

    labor_type__c VARCHAR(50),
    default_pay_type__c VARCHAR(50),

    effective_start_date__c DATETIME,

    PRIMARY KEY (Id)
);
ALTER TABLE Labor_Master__c ADD COLUMN salesforce_record_id VARCHAR(18);
    ALTER TABLE Labor_Master__c RENAME TO Labor__c;



CREATE OR REPLACE TABLE Machine_Master__c (
    MAC_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('MAC' || LPAD(MAC_NUM::STRING, 6, '0')),

    Machine_ VARCHAR(10),
    Descriptio VARCHAR(255),

    Work_Cen VARCHAR(18) REFERENCES Work_Center__c(Id),

    Division__c VARCHAR(18) REFERENCES Division__c(Id),

    Maching_Status__c ARRAY,

    Hourly_Rate__c NUMERIC(16,6),
    Available_hrs_per_day__c NUMBER(16,6),
    Efficiency_factor__c NUMBER(16,6),

    PRIMARY KEY (Id)
);
ALTER TABLE Machine_Master__c ADD COLUMN salesforce_record_id VARCHAR(18);
    ALTER  TABLE Machine_Master__c RENAME COLUMN Machine_ TO Machine_no__c;
    ALTER  TABLE Machine_Master__c RENAME COLUMN Descriptio  TO Description__c;
    ALTER  TABLE Machine_Master__c RENAME COLUMN  Work_Cen TO Work_Center_id__c;
    ALTER TABLE Machine_Master__c RENAME TO Machine__c;
    




CREATE OR REPLACE TABLE Manufacturing_User__c (
    MU_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('MU' || LPAD(MU_NUM::STRING, 6, '0')),

    Name VARCHAR(50),
    user_no__c VARCHAR(50),
    user_mail__c VARCHAR(20),
    user_status__c VARCHAR(50),

    company__c VARCHAR(18) REFERENCES Company__c(Id),
    division__c VARCHAR(18) REFERENCES Division__c(Id),

    PRIMARY KEY (Id)
);

    ALTER TABLE Manufacturing_User__c ADD COLUMN salesforce_record_id VARCHAR(18);

CREATE OR REPLACE TABLE BOM__c (
    BOM_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('BOM' || LPAD(BOM_NUM::STRING, 6, '0')),

    Name VARCHAR(50),

    Division__c VARCHAR(18) REFERENCES Division__c(Id),

    status__c VARCHAR(50),

    from_date__c TIMESTAMP_TZ(9),
    to_date__c TIMESTAMP_TZ(9),

    revision__c VARCHAR(50),

    Quantity_per__c NUMBER(16,6),
    is_quantity_fixed__c BOOLEAN,

    uom__c VARCHAR(18) REFERENCES UOM__c(Id),
    parent_uom__c VARCHAR(18) REFERENCES UOM__c(Id),

    scrap__c NUMBER(4,2),

    IsDeleted BOOLEAN,
    CreatedDate TIMESTAMP_TZ(9),
    LastModifiedDate TIMESTAMP_TZ(9),

    PRIMARY KEY (Id)
);

    ALTER TABLE BOM__c ADD COLUMN salesforce_record_id VARCHAR(18);

    
     ALTER TABLE BOM__c ADD COLUMN Yield__c NUMERIC(5,2);
     ALTER TABLE BOM__c ADD COLUMN Setup_quantity__c NUMERIC(8,2);

CREATE OR REPLACE TABLE Routing_Master__c (
    RM_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('RM' || LPAD(RM_NUM::STRING, 6, '0')),

    Division__c VARCHAR(18) REFERENCES Division__c(Id),

    revision__c VARCHAR(50),

    Responsible_Planner__c VARCHAR(18) REFERENCES Manufacturing_User__c(Id),
    Responsible_Engineer__c VARCHAR(18) REFERENCES Manufacturing_User__c(Id),

    Site_Id__c VARCHAR(18) REFERENCES Site__c(Id),

    PRIMARY KEY (Id)
);

 ALTER TABLE Routing_Master__c ADD COLUMN salesforce_record_id VARCHAR(18);





    ALTER TABLE Routing_Master__c
    ADD CONSTRAINT fk_routing_master_engineer
    FOREIGN KEY (Responsible_Engineer__c)
    REFERENCES Manufacturing_User__c(Id);
    
    ALTER TABLE Routing_Master__c RENAME TO Routing__c;
    
     ALTER TABLE Routing__c ADD COLUMN Inventory_Item__c VARCHAR(18);
    ALTER  TABLE Routing__c ADD COLUMN Effective_From__c DATE;
    ALTER  TABLE Routing__c ADD COLUMN Effective_To__c DATE;
    ALTER  TABLE Routing__c ADD COLUMN Is_Active__c BOOLEAN;

CREATE OR REPLACE TABLE Routing_Operation__c (
    RO_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('RO' || LPAD(RO_NUM::STRING, 6, '0')),

    Routing_MasterId__c VARCHAR(18) REFERENCES Routing__c(Id),

    Operation_Number__c NUMBER(10,0),

    Operation_Type__c VARCHAR(50),

    Work_CenterId__c VARCHAR(18) REFERENCES Work_Center__c(Id),

    runtime__c NUMBER(16,6),
    setuptime__c NUMBER(16,6),
    Move_Hours__c NUMBER(16,6),
    queuetime__c NUMBER(16,6),

    Labor_Grade__c VARCHAR(18),

    Machine_Number__c VARCHAR(18) REFERENCES Machine__c(Id),

    Machine_Type__c VARCHAR(100),

    Allow_scrap__c BOOLEAN,

    scrap_factor__c NUMBER(16,6),

    is_outside_op__c BOOLEAN,

    SubContract_Lead_Time__c NUMBER(16,6),

    Standard_Run_Hours__c NUMBER(16,6),
    Standard_Machine_Hours__c NUMBER(16,6),
    Run_Hours_Divide_By__c NUMBER(16,6),

    Schedule_Type__c VARCHAR(255),

    PRIMARY KEY (Id)
);
ALTER TABLE Routing_Operation__c ADD COLUMN salesforce_record_id VARCHAR(18);
    ALTER TABLE Routing_Operation__c DROP COLUMN Machine_Number__c;
    ALTER TABLE Routing_Operation__c DROP COLUMN Routing_MasterId__c;
    ALTER TABLE Routing_Operation__c DROP COLUMN Labor_Grade__c;
    ALTER TABLE Routing_Operation__c ADD COLUMN Machine_Number__c VARCHAR(18) REFERENCES Machine__c(Id);
    ALTER TABLE Routing_Operation__c ADD COLUMN Routing_MasterId__c VARCHAR(18) REFERENCES Routing__c(Id);
    ALTER TABLE Routing_Operation__c ADD COLUMN Labor_Grade__c VARCHAR(18) REFERENCES Labor__c ;
    
CREATE OR REPLACE TABLE VAT_Class__c (
    VAT_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('VAT' || LPAD(VAT_NUM::STRING, 6, '0')),

    Name VARCHAR(80),

    Division__c VARCHAR(18) REFERENCES Division__c(Id),

    VAT_Percent__c NUMBER(7,4),

    PRIMARY KEY (Id)
);
ALTER TABLE VAT_Class__c ADD COLUMN salesforce_record_id VARCHAR(18);

    
    ALTER TABLE Vendor__c
    ADD CONSTRAINT FK_VENDOR_VAT_CLASS
    FOREIGN KEY (vat_class__c) REFERENCES VAT_Class__c(Id);
    ALTER TABLE Customer__c
    ADD CONSTRAINT FK_CUSTOMER_VAT
    FOREIGN KEY (vat_class__c) REFERENCES VAT_Class__c(Id);

CREATE OR REPLACE TABLE Payment_Terms__c (
    PT_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('PT' || LPAD(PT_NUM::STRING, 6, '0')),

    Name VARCHAR(80),

    Due_in_Days__c NUMBER(10, 0),

    Discount_Percentage__c NUMBER(7,4),

    CreatedDate TIMESTAMP,
    LastModifiedDate TIMESTAMP,
    IsDeleted BOOLEAN,

    Finance_Charge_Base_Date_Method__c VARCHAR(255),

    Financial_Charge_Percentage__c NUMBER(5,2),

    Finance_Charge_Days_from_Base_Date__c NUMBER(10,0),

    Due_Date_Prox_Day__c VARCHAR(50),

    Due_Date_Calculation_method__c VARCHAR(50),

    Code__c VARCHAR(50),

    Description__c VARCHAR(50),

    Discount_Days_from_Base_Date__c NUMBER(10,0),

    Payables_Discount_Base_Date_Method__c VARCHAR(50),

    PRIMARY KEY (Id)
);
ALTER TABLE Payment_Terms__c ADD COLUMN salesforce_record_id VARCHAR(18);
    
    ALTER TABLE Vendor__c
    ADD CONSTRAINT FK_VENDOR_PAYMENT_TERMS
    FOREIGN KEY (Payment_terms__c) REFERENCES Payment_Terms__c(Id);
    
    ALTER TABLE Customer__c
    ADD CONSTRAINT FK_CUSTOMER_PAYMENT_TERMS
    FOREIGN KEY (Payment_Terms__c) REFERENCES Payment_Terms__c(Id);

CREATE OR REPLACE TABLE Contract__c (
    CON_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('CON' || LPAD(CON_NUM::STRING, 6, '0')),

    AccountId VARCHAR(18) REFERENCES Account(Id),

    Status VARCHAR(100),

    ContractTerm NUMBER(2),

    StartDate DATE,

    BillingCity VARCHAR(40),
    BillingCountry VARCHAR(80),
    BillingPostalCode VARCHAR(20),
    BillingState VARCHAR(80),
    BillingStreet VARCHAR(255),

    ShippingCity VARCHAR(40),
    ShippingCountry VARCHAR(80),
    ShippingPostalCode VARCHAR(20),
    ShippingState VARCHAR(80),
    ShippingStreet VARCHAR(255),

    SpecialTerms VARCHAR(1000),

    Description VARCHAR(1000),

    CustomerSignedId VARCHAR(18) REFERENCES Contact(Id),

    CompanySignedId VARCHAR(18) REFERENCES User__c(Id),

    PRIMARY KEY (Id)
);
 ALTER TABLE Contract__c ADD COLUMN salesforce_record_id VARCHAR(18);
    ALTER TABLE QUOTE ADD CONSTRAINT FK_QUOTE_CONTRACT FOREIGN KEY (CONTRACT) REFERENCES Contract__c(ID);
    ALTER TABLE "ORDER" ADD CONSTRAINT FK_ORDER_CONTRACT FOREIGN KEY (Contract) REFERENCES Contract__c(Id);



    
CREATE OR REPLACE TABLE Product_Master__c (
    PRD_NUM NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    Id VARCHAR(18) AS ('PROD' || LPAD(PRD_NUM::STRING, 6, '0')),
    Name VARCHAR(80),
    Product_Type__c VARCHAR(255),

    Product_Issue_Lead_Time__c NUMBER(18,0),
    Product_Pack_Lead_Time__c NUMBER(18,0),
    Product_Lead_Time__c NUMBER(18,0),

    PRIMARY KEY (Id)
);


ALTER TABLE Product_Master__c ADD COLUMN salesforce_record_id VARCHAR(18);
  
    ALTER TABLE Product_Master__c RENAME TO Product__c;
    ALTER TABLE Product__c ADD COLUMN Inventory_Item_Id__c VARCHAR(18);
 


