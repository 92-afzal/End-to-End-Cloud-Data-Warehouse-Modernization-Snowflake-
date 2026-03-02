use database modern_dwh;
create schema if not exists control;

CREATE OR REPLACE TABLE CONTROL.LOAD_TRACKER (
    pipeline_name STRING,
    last_loaded_timestamp TIMESTAMP
);

INSERT INTO CONTROL.LOAD_TRACKER
VALUES ('olist_orders', '1900-01-01');

SELECT *
FROM STAGING.OLIST_ORDERS
WHERE order_purchase_ts > (
    SELECT LAST_LOADED_TIMESTAMP
    FROM CONTROL.LOAD_TRACKER
    WHERE PIPELINE_NAME = 'olist_orders_pipeline'
)
AND order_purchase_ts < '2017-02-01';

DESC TABLE CONTROL.LOAD_TRACKER;

SELECT COUNT(*)
FROM STAGING.OLIST_ORDERS
WHERE order_purchase_ts > (
    SELECT LAST_LOADED_TIMESTAMP
    FROM CONTROL.LOAD_TRACKER
    WHERE PIPELINE_NAME = 'olist_orders_pipeline'
)
AND order_purchase_ts < '2017-02-01';

SELECT *
FROM CONTROL.LOAD_TRACKER;

SELECT 
    MIN(order_purchase_ts) AS min_date,
    MAX(order_purchase_ts) AS max_date
FROM STAGING.OLIST_ORDERS;

SELECT COUNT(*)
FROM STAGING.OLIST_ORDERS
WHERE order_purchase_ts > (
    SELECT LAST_LOADED_TIMESTAMP
    FROM CONTROL.LOAD_TRACKER
    WHERE PIPELINE_NAME = 'olist_orders'
)
AND order_purchase_ts < '2017-02-01';


------------------------------------------------------------------------------------ very import 
ALTER TABLE CONTROL.LOAD_TRACKER
ADD CONSTRAINT unique_pipeline UNIQUE (PIPELINE_NAME);

SELECT LAST_LOADED_TIMESTAMP
FROM CONTROL.LOAD_TRACKER
WHERE PIPELINE_NAME = 'olist_orders';

SELECT COUNT(*)
FROM STAGING.OLIST_ORDERS
WHERE order_purchase_ts > (
    SELECT LAST_LOADED_TIMESTAMP
    FROM CONTROL.LOAD_TRACKER
    WHERE PIPELINE_NAME = 'olist_orders'
)
AND order_purchase_ts < '2017-02-01';

CREATE OR REPLACE TEMP TABLE NEW_INT_ORDER_ITEMS AS
SELECT
    oi.order_id,
    oi.order_item_id,
    o.customer_id,
    oi.product_id,
    oi.seller_id,
    o.order_purchase_ts AS purchase_ts,
    CAST(oi.price AS NUMBER(10,2)) AS item_price,
    CAST(oi.freight_value AS NUMBER(10,2)) AS freight_value,
    CAST(oi.price + oi.freight_value AS NUMBER(12,2)) AS total_item_value
FROM STAGING.OLIST_ORDER_ITEMS oi
JOIN STAGING.OLIST_ORDERS o
    ON oi.order_id = o.order_id
WHERE o.order_purchase_ts > (
    SELECT LAST_LOADED_TIMESTAMP
    FROM CONTROL.LOAD_TRACKER
    WHERE PIPELINE_NAME = 'olist_orders'
)
AND o.order_purchase_ts < '2017-02-01';

SELECT COUNT(*) FROM NEW_INT_ORDER_ITEMS;

CREATE OR REPLACE TEMP TABLE NEW_CUSTOMERS AS
SELECT DISTINCT
    c.customer_id,
    c.customer_unique_id,
    c.customer_city,
    c.customer_state
FROM STAGING.OLIST_CUSTOMERS c
JOIN NEW_INT_ORDER_ITEMS i
    ON c.customer_id = i.customer_id;

SELECT COUNT(*) FROM NEW_CUSTOMERS;

SELECT COUNT(*) FROM MART.DIM_CUSTOMER;

MERGE INTO MART.DIM_CUSTOMER target
USING NEW_CUSTOMERS source
ON target.customer_id = source.customer_id
AND target.is_current = TRUE

WHEN MATCHED AND (
    target.customer_city <> source.customer_city
    OR target.customer_state <> source.customer_state
)
THEN UPDATE SET
    effective_end_date = CURRENT_DATE(),
    is_current = FALSE

WHEN NOT MATCHED
THEN INSERT (
    customer_key,
    customer_id,
    customer_unique_id,
    customer_city,
    customer_state,
    effective_start_date,
    effective_end_date,
    is_current
)
VALUES (
    (SELECT COALESCE(MAX(customer_key),0)+1 FROM MART.DIM_CUSTOMER),
    source.customer_id,
    source.customer_unique_id,
    source.customer_city,
    source.customer_state,
    CURRENT_DATE(),
    NULL,
    TRUE
);

SELECT
  (SELECT COUNT(*) FROM MART.DIM_CUSTOMER)     AS dim_customer_cnt,
  (SELECT COUNT(*) FROM MART.FACT_ORDER_ITEMS) AS fact_order_items_cnt;

TRUNCATE TABLE MART.FACT_ORDER_ITEMS;
TRUNCATE TABLE MART.DIM_CUSTOMER;

UPDATE CONTROL.LOAD_TRACKER
SET LAST_LOADED_TIMESTAMP = '1900-01-01'::TIMESTAMP_NTZ
WHERE PIPELINE_NAME = 'olist_orders_pipeline';

SELECT * FROM CONTROL.LOAD_TRACKER;

-- orders in Jan 2017
CREATE OR REPLACE TEMP TABLE NEW_ORDERS_JAN AS
SELECT *
FROM STAGING.OLIST_ORDERS
WHERE DATE(order_purchase_ts) >= '2017-01-01'
  AND DATE(order_purchase_ts) <= '2017-01-31';

  -- orders in Jan 2017
CREATE OR REPLACE TEMP TABLE NEW_ORDERS_JAN AS
SELECT *
FROM STAGING.OLIST_ORDERS
WHERE DATE(order_purchase_ts) >= '2017-01-01'
  AND DATE(order_purchase_ts) <= '2017-01-31';

CREATE OR REPLACE TEMP TABLE NEW_ORDER_ITEMS_JAN AS
SELECT i.*
FROM STAGING.OLIST_ORDER_ITEMS i
JOIN NEW_ORDERS_JAN o
  ON i.order_id = o.order_id;

CREATE OR REPLACE TEMP TABLE NEW_CUSTOMERS_JAN AS
SELECT DISTINCT c.*
FROM STAGING.OLIST_CUSTOMERS c
JOIN NEW_ORDERS_JAN o
  ON c.customer_id = o.customer_id;

SELECT COUNT(*) FROM NEW_ORDERS_JAN;
SELECT COUNT(*) FROM NEW_CUSTOMERS_JAN;
SELECT COUNT(*) FROM NEW_ORDER_ITEMS_JAN;

UPDATE MART.DIM_CUSTOMER t
SET
  effective_end_date = CURRENT_DATE(),
  is_current = FALSE
FROM NEW_CUSTOMERS_JAN s
WHERE t.customer_id = s.customer_id
  AND t.is_current = TRUE
  AND (
    t.customer_city <> s.customer_city
    OR t.customer_state <> s.customer_state
  );

INSERT INTO MART.DIM_CUSTOMER (
  customer_key,
  customer_id,
  customer_unique_id,
  customer_city,
  customer_state,
  effective_start_date,
  effective_end_date,
  is_current
)
SELECT
  (SELECT COALESCE(MAX(customer_key), 0) FROM MART.DIM_CUSTOMER)
  + ROW_NUMBER() OVER (ORDER BY s.customer_id) AS customer_key,
  s.customer_id,
  s.customer_unique_id,
  s.customer_city,
  s.customer_state,
  CURRENT_DATE(),
  NULL,
  TRUE
FROM NEW_CUSTOMERS_JAN s
LEFT JOIN MART.DIM_CUSTOMER t
  ON t.customer_id = s.customer_id
  AND t.is_current = TRUE
WHERE
  t.customer_id IS NULL  -- brand new
  OR (
    t.customer_city <> s.customer_city
    OR t.customer_state <> s.customer_state
  ); -- changed

SELECT COUNT(*) FROM MART.DIM_CUSTOMER;
SELECT COUNT(*) FROM MART.DIM_CUSTOMER WHERE is_current = TRUE;

INSERT INTO MART.FACT_ORDER_ITEMS (
  order_id,
  order_item_id,
  customer_key,
  product_key,
  seller_key,
  date_key_id,
  item_price,
  freight_value,
  total_item_value
)
SELECT
  i.order_id,
  i.order_item_id,
  dc.customer_key,
  dp.product_key,
  ds.seller_key,
  dd.date_key_id,
  TRY_TO_NUMBER(i.price),
  TRY_TO_NUMBER(i.freight_value),
  TRY_TO_NUMBER(i.price) + TRY_TO_NUMBER(i.freight_value)
FROM NEW_ORDER_ITEMS_JAN i
JOIN STAGING.OLIST_ORDERS o
  ON i.order_id = o.order_id
JOIN MART.DIM_CUSTOMER dc
  ON dc.customer_id = o.customer_id
  AND dc.is_current = TRUE
JOIN MART.DIM_PRODUCT dp
  ON dp.product_id = i.product_id
JOIN MART.DIM_SELLER ds
  ON ds.seller_id = i.seller_id
JOIN MART.DIM_DATE dd
  ON dd.date_key = DATE(o.order_purchase_ts);

desc table new_order_items_jan;

UPDATE CONTROL.LOAD_TRACKER
SET LAST_LOADED_TIMESTAMP = (
  SELECT MAX(order_purchase_ts) FROM NEW_ORDERS_JAN
)
WHERE PIPELINE_NAME = 'olist_orders';

SELECT *
FROM CONTROL.LOAD_TRACKER
WHERE PIPELINE_NAME = 'olist_orders';

CREATE OR REPLACE TEMP TABLE NEW_ORDERS_FEB AS
SELECT *
FROM STAGING.OLIST_ORDERS
WHERE order_purchase_ts > (
    SELECT LAST_LOADED_TIMESTAMP
    FROM CONTROL.LOAD_TRACKER
    WHERE PIPELINE_NAME = 'olist_orders'
)
AND order_purchase_ts < '2017-03-01';

SELECT COUNT(*) FROM NEW_ORDERS_FEB;

SELECT MIN(order_purchase_ts), MAX(order_purchase_ts)
FROM NEW_ORDERS_FEB;

------------------------------------------------------------------------------------

-- Load logging table (one row per run)
CREATE TABLE IF NOT EXISTS CONTROL.LOAD_LOG (
  RUN_ID               STRING,
  PIPELINE_NAME        STRING,
  BATCH_START          DATE,
  BATCH_END_EXCL       DATE,

  STATUS               STRING,  -- STARTED / SUCCESS / FAILED
  STARTED_AT           TIMESTAMP_NTZ,
  ENDED_AT             TIMESTAMP_NTZ,

  WATERMARK_BEFORE     TIMESTAMP_NTZ,
  WATERMARK_AFTER      TIMESTAMP_NTZ,

  ROWS_ORDERS          NUMBER,
  ROWS_ORDER_ITEMS     NUMBER,
  ROWS_CUSTOMERS       NUMBER,
  ROWS_CUSTOMER_EXPIRED NUMBER,
  ROWS_CUSTOMER_INSERTED NUMBER,
  ROWS_FACT_INSERTED   NUMBER,

  ERROR_MESSAGE        STRING,
  ERROR_STATE          STRING
);


-- ==========================================================
-- STORED PROCEDURE: PARAMETERIZED MONTHLY LOAD
-- ==========================================================
-- Convention:
--   p_batch_start = first day of month
--   p_batch_end_excl = first day of next month (exclusive)
-- Example:
--   CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-02-01'::DATE, '2017-03-01'::DATE);
-- SHOW PROCEDURES LIKE 'SP_OLIST_MONTHLY_LOAD' IN SCHEMA CONTROL;
-- DROP PROCEDURE CONTROL.SP_OLIST_MONTHLY_LOAD(DATE, DATE, STRING);

-- Examples (yours may differ; use the SHOW output)
-- DROP PROCEDURE IF EXISTS CONTROL.SP_OLIST_MONTHLY_LOAD(DATE, DATE);
-- DROP PROCEDURE IF EXISTS CONTROL.SP_OLIST_MONTHLY_LOAD(DATE, DATE, STRING);
-- DROP PROCEDURE IF EXISTS CONTROL.SP_OLIST_MONTHLY_LOAD(DATE, DATE, STRING, BOOLEAN);

CREATE OR REPLACE PROCEDURE CONTROL.SP_OLIST_MONTHLY_LOAD(
    p_batch_start     DATE,
    p_batch_end_excl  DATE,
    p_pipeline_name   STRING DEFAULT 'olist_orders',
    p_force_reload    BOOLEAN DEFAULT FALSE   -- if TRUE, ignore “already loaded” checks
)
RETURNS VARIANT
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
DECLARE
  v_run_id                 STRING DEFAULT UUID_STRING();
  v_started_at             TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP();
  v_ended_at               TIMESTAMP_NTZ;

  v_watermark_before       TIMESTAMP_NTZ;
  v_watermark_after        TIMESTAMP_NTZ;

  v_rows_orders            NUMBER DEFAULT 0;
  v_rows_items             NUMBER DEFAULT 0;
  v_rows_customers         NUMBER DEFAULT 0;
  v_rows_dim_expired       NUMBER DEFAULT 0;
  v_rows_dim_inserted      NUMBER DEFAULT 0;
  v_rows_fact_inserted     NUMBER DEFAULT 0;

  v_preexisting_facts      NUMBER DEFAULT 0;

  e_invalid_window EXCEPTION (-20001, 'Invalid batch window');
  e_safety_check   EXCEPTION (-20002, 'Safety check failed: orders>0 but fact_inserted=0');
  e_dupe_run       EXCEPTION (-20003, 'Duplicate protection: facts already exist for this batch window');

BEGIN
  -- Validate inputs
  IF (p_batch_start IS NULL OR p_batch_end_excl IS NULL OR p_batch_end_excl <= p_batch_start) THEN
    RAISE e_invalid_window;
  END IF;

  -- Ensure tracker row exists
  MERGE INTO CONTROL.LOAD_TRACKER t
  USING (SELECT :p_pipeline_name AS PIPELINE_NAME) s
    ON t.PIPELINE_NAME = s.PIPELINE_NAME
  WHEN NOT MATCHED THEN
    INSERT (PIPELINE_NAME, LAST_LOADED_TIMESTAMP)
    VALUES (s.PIPELINE_NAME, '1900-01-01 00:00:00'::TIMESTAMP_NTZ);

  SELECT LAST_LOADED_TIMESTAMP
    INTO :v_watermark_before
  FROM CONTROL.LOAD_TRACKER
  WHERE PIPELINE_NAME = :p_pipeline_name;

  -- Log STARTED
  INSERT INTO CONTROL.LOAD_LOG (
    RUN_ID, PIPELINE_NAME, BATCH_START, BATCH_END_EXCL,
    STATUS, STARTED_AT, WATERMARK_BEFORE
  )
  VALUES (
    :v_run_id, :p_pipeline_name, :p_batch_start, :p_batch_end_excl,
    'STARTED', :v_started_at, :v_watermark_before
  );

  BEGIN TRANSACTION;

  -- STEP 1: NEW_ORDERS (watermark + batch window)
  CREATE OR REPLACE TEMP TABLE NEW_ORDERS AS
  SELECT *
  FROM STAGING.OLIST_ORDERS
  WHERE order_purchase_ts > :v_watermark_before
    AND order_purchase_ts >= :p_batch_start::TIMESTAMP_NTZ
    AND order_purchase_ts <  :p_batch_end_excl::TIMESTAMP_NTZ;

  SELECT COUNT(*) INTO :v_rows_orders FROM NEW_ORDERS;

  -- STEP 2: NEW_ORDER_ITEMS
  CREATE OR REPLACE TEMP TABLE NEW_ORDER_ITEMS AS
  SELECT i.*
  FROM STAGING.OLIST_ORDER_ITEMS i
  JOIN NEW_ORDERS o ON i.order_id = o.order_id;

  SELECT COUNT(*) INTO :v_rows_items FROM NEW_ORDER_ITEMS;

  -- STEP 3: NEW_CUSTOMERS
  CREATE OR REPLACE TEMP TABLE NEW_CUSTOMERS AS
  SELECT DISTINCT c.*
  FROM STAGING.OLIST_CUSTOMERS c
  JOIN NEW_ORDERS o ON c.customer_id = o.customer_id;

  SELECT COUNT(*) INTO :v_rows_customers FROM NEW_CUSTOMERS;

  -- DUPLICATE PROTECTION (batch-level)
  SELECT COUNT(*)
    INTO :v_preexisting_facts
  FROM MART.FACT_ORDER_ITEMS f
  JOIN NEW_ORDERS o ON f.order_id = o.order_id;

  IF (p_force_reload = FALSE AND v_preexisting_facts > 0) THEN
    RAISE e_dupe_run;
  END IF;

  -- STEP 4: SCD2 EXPIRE changed customers (hash compare)
  UPDATE MART.DIM_CUSTOMER t
  SET
    effective_end_date = CURRENT_DATE(),
    is_current = FALSE
  FROM (
    SELECT
      customer_id,
      MD5(
        COALESCE(customer_unique_id,'') || '|' ||
        COALESCE(customer_city,'')      || '|' ||
        COALESCE(customer_state,'')
      ) AS src_hash
    FROM NEW_CUSTOMERS
  ) s
  WHERE t.customer_id = s.customer_id
    AND t.is_current = TRUE
    AND COALESCE(t.row_hash,'') <> s.src_hash;

  v_rows_dim_expired := SQLROWCOUNT;

  -- STEP 5: Insert new + changed customers (new current row)
  INSERT INTO MART.DIM_CUSTOMER (
    customer_key,
    customer_id,
    customer_unique_id,
    customer_city,
    customer_state,
    row_hash,
    effective_start_date,
    effective_end_date,
    is_current
  )
  SELECT
    (SELECT COALESCE(MAX(customer_key), 0) FROM MART.DIM_CUSTOMER)
      + ROW_NUMBER() OVER (ORDER BY s.customer_id) AS customer_key,
    s.customer_id,
    s.customer_unique_id,
    s.customer_city,
    s.customer_state,
    s.src_hash,
    CURRENT_DATE(),
    NULL,
    TRUE
  FROM (
    SELECT
      c.*,
      MD5(
        COALESCE(c.customer_unique_id,'') || '|' ||
        COALESCE(c.customer_city,'')      || '|' ||
        COALESCE(c.customer_state,'')
      ) AS src_hash
    FROM NEW_CUSTOMERS c
  ) s
  LEFT JOIN MART.DIM_CUSTOMER t
    ON t.customer_id = s.customer_id
    AND t.is_current = TRUE
  WHERE t.customer_id IS NULL OR COALESCE(t.row_hash,'') <> s.src_hash;

  v_rows_dim_inserted := SQLROWCOUNT;

  -- STEP 6: Facts (MERGE to prevent duplicates)
  MERGE INTO MART.FACT_ORDER_ITEMS t
  USING (
    SELECT
      i.order_id,
      i.order_item_id,
      dc.customer_key,
      dp.product_key,
      ds.seller_key,
      dd.date_key_id,
      TRY_TO_NUMBER(i.price) AS item_price,
      TRY_TO_NUMBER(i.freight_value) AS freight_value,
      TRY_TO_NUMBER(i.price) + TRY_TO_NUMBER(i.freight_value) AS total_item_value,
      DATE_TRUNC('MONTH', :p_batch_start) AS batch_month
    FROM NEW_ORDER_ITEMS i
    JOIN NEW_ORDERS o ON i.order_id = o.order_id
    JOIN MART.DIM_CUSTOMER dc ON dc.customer_id = o.customer_id AND dc.is_current = TRUE
    JOIN MART.DIM_PRODUCT  dp ON dp.product_id = i.product_id
    JOIN MART.DIM_SELLER   ds ON ds.seller_id = i.seller_id
    JOIN MART.DIM_DATE     dd ON dd.date_key = DATE(o.order_purchase_ts)
  ) s
  ON t.order_id = s.order_id
 AND t.order_item_id = s.order_item_id
  WHEN NOT MATCHED THEN INSERT (
    order_id, order_item_id, customer_key, product_key, seller_key, date_key_id,
    item_price, freight_value, total_item_value, batch_month
  )
  VALUES (
    s.order_id, s.order_item_id, s.customer_key, s.product_key, s.seller_key, s.date_key_id,
    s.item_price, s.freight_value, s.total_item_value, s.batch_month
  );

  v_rows_fact_inserted := SQLROWCOUNT;

  -- SAFETY CHECK
  IF (v_rows_orders > 0 AND v_rows_fact_inserted = 0) THEN
    RAISE e_safety_check;
  END IF;

  -- STEP 7: Update watermark
  SELECT MAX(order_purchase_ts) INTO :v_watermark_after FROM NEW_ORDERS;

  IF (v_watermark_after IS NULL) THEN
    v_watermark_after := v_watermark_before;
  ELSE
    UPDATE CONTROL.LOAD_TRACKER
    SET LAST_LOADED_TIMESTAMP = :v_watermark_after
    WHERE PIPELINE_NAME = :p_pipeline_name;
  END IF;

  COMMIT;

  v_ended_at := CURRENT_TIMESTAMP();

  UPDATE CONTROL.LOAD_LOG
  SET
    STATUS = 'SUCCESS',
    ENDED_AT = :v_ended_at,
    WATERMARK_AFTER = :v_watermark_after,
    ROWS_ORDERS = :v_rows_orders,
    ROWS_ORDER_ITEMS = :v_rows_items,
    ROWS_CUSTOMERS = :v_rows_customers,
    ROWS_CUSTOMER_EXPIRED = :v_rows_dim_expired,
    ROWS_CUSTOMER_INSERTED = :v_rows_dim_inserted,
    ROWS_FACT_INSERTED = :v_rows_fact_inserted
  WHERE RUN_ID = :v_run_id;

  RETURN OBJECT_CONSTRUCT(
    'status','SUCCESS',
    'run_id', :v_run_id,
    'rows_orders', :v_rows_orders,
    'rows_items', :v_rows_items,
    'rows_customers', :v_rows_customers,
    'rows_fact_inserted', :v_rows_fact_inserted,
    'watermark_before', :v_watermark_before,
    'watermark_after', :v_watermark_after
  );

EXCEPTION
  WHEN OTHER THEN
    ROLLBACK;

    v_ended_at := CURRENT_TIMESTAMP();

    UPDATE CONTROL.LOAD_LOG
    SET
      STATUS = 'FAILED',
      ENDED_AT = :v_ended_at,
      ERROR_MESSAGE = 'FAILED (see query history for exact error)',
      WATERMARK_AFTER = :v_watermark_before,
      ROWS_ORDERS = COALESCE(:v_rows_orders, 0),
      ROWS_ORDER_ITEMS = COALESCE(:v_rows_items, 0),
      ROWS_CUSTOMERS = COALESCE(:v_rows_customers, 0),
      ROWS_CUSTOMER_EXPIRED = COALESCE(:v_rows_dim_expired, 0),
      ROWS_CUSTOMER_INSERTED = COALESCE(:v_rows_dim_inserted, 0),
      ROWS_FACT_INSERTED = COALESCE(:v_rows_fact_inserted, 0)
    WHERE RUN_ID = :v_run_id;

    RAISE;
END;
$$;


-- ==========================================================
-- OPTIONAL: MANUAL RUN EXAMPLE (FEB 2017)
-- ==========================================================
-- CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-02-01'::DATE, '2017-03-01'::DATE);


-- ==========================================================
-- SNOWFLAKE TASK (monthly)
-- ==========================================================
-- Runs on the 1st day of every month at 02:00 UTC and loads the *previous* month.
-- Adjust WAREHOUSE and timezone/schedule as you like.

CREATE OR REPLACE TASK CONTROL.TASK_OLIST_MONTHLY_LOAD
  WAREHOUSE = MODERN_DWH_WH
  SCHEDULE  = 'USING CRON 0 2 1 * * UTC'
AS
  CALL CONTROL.SP_OLIST_MONTHLY_LOAD(
    DATE_TRUNC('MONTH', DATEADD('MONTH', -1, CURRENT_DATE()))::DATE,
    DATE_TRUNC('MONTH', CURRENT_DATE())::DATE,
    'olist_orders'
  );

-- Enable task
ALTER TASK CONTROL.TASK_OLIST_MONTHLY_LOAD RESUME;

----------------------------------------------------------------------------------------------
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-01-01','2017-02-01');
-- CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-01-01'::DATE, '2017-02-01'::DATE);
-- CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-02-01'::DATE, '2017-03-01'::DATE);
-- CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-03-01'::DATE, '2017-04-01'::DATE);
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-02-01','2017-03-01');

SELECT LAST_LOADED_TIMESTAMP
FROM CONTROL.LOAD_TRACKER
WHERE PIPELINE_NAME='olist_orders';

select count(*) from mart.fact_order_items;

truncate table mart.fact_order_items;

---------------------------------------------------- truncate involved tables and call procedure
TRUNCATE TABLE MART.FACT_ORDER_ITEMS;
TRUNCATE TABLE MART.DIM_CUSTOMER;
TRUNCATE TABLE MART.DIM_PRODUCT;
TRUNCATE TABLE MART.DIM_SELLER;

-- reset watermark
UPDATE CONTROL.LOAD_TRACKER
SET LAST_LOADED_TIMESTAMP = '1900-01-01 00:00:00'
WHERE PIPELINE_NAME = 'olist_orders';

SELECT * 
FROM CONTROL.LOAD_TRACKER
WHERE PIPELINE_NAME='olist_orders';

TRUNCATE TABLE CONTROL.LOAD_LOG;

CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-01-01','2017-02-01');

SELECT 'DIM_CUSTOMER', COUNT(*) FROM MART.DIM_CUSTOMER
UNION ALL
SELECT 'DIM_PRODUCT', COUNT(*) FROM MART.DIM_PRODUCT
UNION ALL
SELECT 'DIM_SELLER', COUNT(*) FROM MART.DIM_SELLER
UNION ALL
SELECT 'DIM_DATE', COUNT(*) FROM MART.DIM_DATE;

SELECT COUNT(*)
FROM NEW_ORDER_ITEMS i
JOIN STAGING.OLIST_ORDERS o
  ON i.order_id = o.order_id
JOIN MART.DIM_PRODUCT dp
  ON dp.product_id = i.product_id;

INSERT INTO MART.DIM_PRODUCT (product_key, product_id)
SELECT
  ROW_NUMBER() OVER (ORDER BY product_id),
  product_id
FROM STAGING.OLIST_PRODUCTS;

INSERT INTO MART.DIM_SELLER (seller_key, seller_id)
SELECT
  ROW_NUMBER() OVER (ORDER BY seller_id),
  seller_id
FROM STAGING.OLIST_SELLERS;

ALTER TABLE MART.DIM_CUSTOMER
ADD COLUMN IF NOT EXISTS row_hash STRING;

ALTER TABLE MART.FACT_ORDER_ITEMS
ADD COLUMN IF NOT EXISTS batch_month DATE;

-- reset facts + dims you are rebuilding
TRUNCATE TABLE MART.FACT_ORDER_ITEMS;
TRUNCATE TABLE MART.DIM_CUSTOMER;

-- reset watermark
UPDATE CONTROL.LOAD_TRACKER
SET LAST_LOADED_TIMESTAMP = '1900-01-01'::TIMESTAMP_NTZ
WHERE PIPELINE_NAME = 'olist_orders';

-- optional: clear logs
-- TRUNCATE TABLE CONTROL.LOAD_LOG;

CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-01-01','2017-02-01');

SELECT COUNT(*) AS existing_fact_rows_for_jan_orders
FROM MART.FACT_ORDER_ITEMS f
JOIN (
  SELECT order_id
  FROM STAGING.OLIST_ORDERS
  WHERE order_purchase_ts >= '2017-01-01'::TIMESTAMP_NTZ
    AND order_purchase_ts <  '2017-02-01'::TIMESTAMP_NTZ
) o ON f.order_id = o.order_id;

---------------------------------------------------------------------------------------
-- 1) Clear the tables you are rebuilding
TRUNCATE TABLE MART.FACT_ORDER_ITEMS;
TRUNCATE TABLE MART.DIM_CUSTOMER;

-- (optional) if you also want clean logs
-- TRUNCATE TABLE CONTROL.LOAD_LOG;

-- 2) Reset the watermark
UPDATE CONTROL.LOAD_TRACKER
SET LAST_LOADED_TIMESTAMP = '1900-01-01'::TIMESTAMP_NTZ
WHERE PIPELINE_NAME = 'olist_orders';

-- 3) Run January
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-01-01','2017-02-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-02-01','2017-03-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-03-01','2017-04-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-04-01','2017-05-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-05-01','2017-06-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-06-01','2017-07-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-07-01','2017-08-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-08-01','2017-09-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-09-01','2017-10-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-10-01','2017-11-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-11-01','2017-12-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2017-12-01','2018-01-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2018-01-01','2018-02-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2018-02-01','2018-03-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2018-03-01','2018-04-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2018-04-01','2018-05-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2018-05-01','2018-06-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2018-06-01','2018-07-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2018-07-01','2018-08-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2018-08-01','2018-09-01');
CALL CONTROL.SP_OLIST_MONTHLY_LOAD('2018-09-01','2018-10-01');

select count(*) from mart.fact_order_items;

SELECT COUNT(DISTINCT product_id)
FROM STAGING.COSMETICS_EVENTS;

SELECT COUNT(DISTINCT product_id)
FROM STAGING.OLIST_PRODUCTS;


SELECT event_type, COUNT(*)
FROM STAGING.COSMETICS_EVENTS
GROUP BY event_type;

SELECT
  COUNT(*) AS total_rows,
  COUNT(DISTINCT user_id) AS distinct_users,
  COUNT(DISTINCT user_session) AS distinct_sessions
FROM STAGING.COSMETICS_EVENTS;

desc table staging.cosmetics_events;

-- cosmetic dimensions
CREATE OR REPLACE TABLE MART.DIM_USER_COSMETICS (
  user_key NUMBER,
  user_id  NUMBER
);

INSERT INTO MART.DIM_USER_COSMETICS
SELECT
  ROW_NUMBER() OVER (ORDER BY user_id) AS user_key,
  user_id
FROM (
  SELECT DISTINCT user_id
  FROM STAGING.COSMETICS_EVENTS
);

CREATE OR REPLACE TABLE MART.DIM_PRODUCT_COSMETICS (
  product_key NUMBER,
  product_id  NUMBER,
  category_id NUMBER,
  category_code STRING,
  brand STRING
);

INSERT INTO MART.DIM_PRODUCT_COSMETICS
SELECT
  ROW_NUMBER() OVER (ORDER BY product_id) AS product_key,
  product_id,
  MAX(category_id),
  MAX(category_code),
  MAX(brand)
FROM STAGING.COSMETICS_EVENTS
GROUP BY product_id;

CREATE OR REPLACE TABLE MART.FACT_COSMETICS_EVENTS (
  user_key NUMBER,
  product_key NUMBER,
  date_key_id NUMBER,
  event_timestamp TIMESTAMP_NTZ,
  event_type STRING,
  price NUMBER(10,2),
  user_session STRING
);

INSERT INTO MART.FACT_COSMETICS_EVENTS
SELECT
  du.user_key,
  dp.product_key,
  dd.date_key_id,
  e.event_time,
  e.event_type,
  e.price,
  e.user_session
FROM STAGING.COSMETICS_EVENTS e
JOIN MART.DIM_USER_COSMETICS du
  ON du.user_id = e.user_id
JOIN MART.DIM_PRODUCT_COSMETICS dp
  ON dp.product_id = e.product_id
JOIN MART.DIM_DATE dd
  ON dd.date_key = DATE(e.event_time);

  SELECT COUNT(*)
FROM STAGING.COSMETICS_EVENTS e
JOIN MART.DIM_USER_COSMETICS du
  ON du.user_id = e.user_id;
  
SELECT COUNT(*)
FROM STAGING.COSMETICS_EVENTS e
JOIN MART.DIM_PRODUCT_COSMETICS dp
  ON dp.product_id = e.product_id;

SELECT COUNT(*)
FROM STAGING.COSMETICS_EVENTS e
JOIN MART.DIM_DATE dd
  ON dd.date_key = DATE(e.event_time);

SELECT MIN(event_time), MAX(event_time)
FROM STAGING.COSMETICS_EVENTS;

SELECT MIN(date_key), MAX(date_key)
FROM MART.DIM_DATE;

DESC TABLE MART.DIM_DATE;

INSERT INTO MART.DIM_DATE (
  DATE_KEY_ID,
  DATE_KEY,
  YEAR,
  MONTH,
  DAY,
  DAY_OF_WEEK
)
SELECT
  (SELECT MAX(DATE_KEY_ID) FROM MART.DIM_DATE)
    + ROW_NUMBER() OVER (ORDER BY full_date),
  full_date,
  YEAR(full_date),
  MONTH(full_date),
  DAY(full_date),
  DAYOFWEEK(full_date)
FROM (
  SELECT DATEADD(day, SEQ4(), '2018-09-04') AS full_date
  FROM TABLE(GENERATOR(ROWCOUNT => 2000))
) d
WHERE full_date <= '2022-12-31';

SELECT MIN(DATE_KEY), MAX(DATE_KEY)
FROM MART.DIM_DATE;

INSERT INTO MART.FACT_COSMETICS_EVENTS
SELECT
  du.user_key,
  dp.product_key,
  dd.date_key_id,
  e.event_time,
  e.event_type,
  e.price,
  e.user_session
FROM STAGING.COSMETICS_EVENTS e
JOIN MART.DIM_USER_COSMETICS du
  ON du.user_id = e.user_id
JOIN MART.DIM_PRODUCT_COSMETICS dp
  ON dp.product_id = e.product_id
JOIN MART.DIM_DATE dd
  ON dd.date_key = DATE(e.event_time);


  CREATE OR REPLACE TABLE MART.FACT_COSMETICS_SESSION_FUNNEL (
  user_key NUMBER,
  user_session STRING,
  date_key_id NUMBER,
  views_count NUMBER,
  cart_count NUMBER,
  remove_count NUMBER,
  purchase_count NUMBER,
  session_revenue NUMBER(12,2),
  converted_flag NUMBER(1)
);

INSERT INTO MART.FACT_COSMETICS_SESSION_FUNNEL
SELECT
  du.user_key,
  e.user_session,
  dd.date_key_id,
  SUM(CASE WHEN e.event_type = 'view' THEN 1 ELSE 0 END) AS views_count,
  SUM(CASE WHEN e.event_type = 'cart' THEN 1 ELSE 0 END) AS cart_count,
  SUM(CASE WHEN e.event_type = 'remove_from_cart' THEN 1 ELSE 0 END) AS remove_count,
  SUM(CASE WHEN e.event_type = 'purchase' THEN 1 ELSE 0 END) AS purchase_count,
  SUM(CASE WHEN e.event_type = 'purchase' THEN e.price ELSE 0 END) AS session_revenue,
  CASE
    WHEN SUM(CASE WHEN e.event_type = 'purchase' THEN 1 ELSE 0 END) > 0
    THEN 1 ELSE 0
  END AS converted_flag
FROM STAGING.COSMETICS_EVENTS e
JOIN MART.DIM_USER_COSMETICS du
  ON du.user_id = e.user_id
JOIN MART.DIM_DATE dd
  ON dd.date_key = DATE(e.event_time)
GROUP BY
  du.user_key,
  e.user_session,
  dd.date_key_id;

  -- overall conversion rate
  SELECT
  SUM(converted_flag) / COUNT(*) AS conversion_rate
FROM MART.FACT_COSMETICS_SESSION_FUNNEL;

-- Average Revenue Per Session
SELECT
  AVG(session_revenue)
FROM MART.FACT_COSMETICS_SESSION_FUNNEL;

-- Cart Abandonment Rate
SELECT
  SUM(CASE WHEN cart_count > 0 AND purchase_count = 0 THEN 1 ELSE 0 END)
  / COUNT(*) AS cart_abandonment_rate
FROM MART.FACT_COSMETICS_SESSION_FUNNEL;

--  revenue per converted session
SELECT
  AVG(session_revenue)
FROM MART.FACT_COSMETICS_SESSION_FUNNEL
WHERE converted_flag = 1;

-- Abandoned carts / sessions that had carts
SELECT
  SUM(CASE WHEN cart_count > 0 AND purchase_count = 0 THEN 1 ELSE 0 END)
  /
  NULLIF(SUM(CASE WHEN cart_count > 0 THEN 1 ELSE 0 END), 0)
  AS cart_abandonment_rate
FROM MART.FACT_COSMETICS_SESSION_FUNNEL;

CREATE OR REPLACE TABLE MART.FACT_COSMETICS_MONTHLY_KPI AS
SELECT
  DATE_TRUNC('MONTH', dd.date_key) AS month_start,
  COUNT(*) AS total_sessions,
  COUNT(DISTINCT f.user_key) AS total_users,
  SUM(f.views_count) AS total_views,
  SUM(f.cart_count) AS total_carts,
  SUM(f.purchase_count) AS total_purchases,
  SUM(f.session_revenue) AS total_revenue,
  SUM(f.converted_flag) / COUNT(*) AS conversion_rate,
  SUM(CASE WHEN cart_count > 0 AND purchase_count = 0 THEN 1 ELSE 0 END)
    /
  NULLIF(SUM(CASE WHEN cart_count > 0 THEN 1 ELSE 0 END), 0)
    AS cart_abandonment_rate,
  SUM(f.session_revenue) / NULLIF(SUM(f.purchase_count), 0)
    AS avg_order_value,
  AVG(f.session_revenue) AS avg_revenue_per_session
FROM MART.FACT_COSMETICS_SESSION_FUNNEL f
JOIN MART.DIM_DATE dd
  ON f.date_key_id = dd.date_key_id
GROUP BY 1
ORDER BY 1;

