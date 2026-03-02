# End-to-End Cloud Data Warehouse Modernization (Snowflake)

## Overview

This project demonstrates the design and implementation of a modern cloud data warehouse using Snowflake.

It integrates two different business domains:

1. Transactional e-commerce data (Olist)
2. Behavioral clickstream data (Cosmetics events)

The project covers ingestion, dimensional modeling, incremental processing, SCD Type 2, session-level funnel analytics, and executive KPI modeling.

The goal was to design a production-style analytics backbone that supports both operational reporting and behavioral analytics.

---

## Architecture

The warehouse follows a layered architecture:

RAW → STAGING → MART

- RAW: Full ingestion, minimal transformation
- STAGING: Standardized data types and cleaning
- MART: Dimensional models and analytics-ready fact tables

A shared Date dimension is used across both domains.

---

## Datasets

### 1. Olist E-Commerce Dataset
- Orders
- Order Items
- Customers
- Products
- Sellers

### 2. Cosmetics Events Dataset
- 20M+ clickstream events
- Event types: view, cart, remove_from_cart, purchase
- 1.6M users
- 4.5M sessions

---

## Dimensional Modeling

### Olist Domain

**Dimensions**
- DIM_CUSTOMER (SCD Type 2)
- DIM_PRODUCT
- DIM_SELLER
- DIM_DATE

**Fact**
- FACT_ORDER_ITEMS  
  Grain: one row per order item

Features:
- Incremental monthly load
- Watermark control
- Duplicate protection
- Safety validation
- Transaction handling
- Load logging

---

### Cosmetics Domain

**Dimensions**
- DIM_USER_COSMETICS
- DIM_PRODUCT_COSMETICS
- DIM_DATE (shared)

**Facts**
- FACT_COSMETICS_EVENTS  
  Grain: one row per event (20M+ rows)

- FACT_COSMETICS_SESSION_FUNNEL  
  Grain: one row per session

- FACT_COSMETICS_MONTHLY_KPI  
  Grain: one row per month

---

## Behavioral Funnel Metrics

From session-level modeling:

- Conversion rate: ~3.4%
- Cart abandonment rate: ~87%
- Avg revenue per converted session: ~40
- Avg revenue per session: ~1.37

These metrics align with realistic ecommerce benchmarks.

---

## Key Engineering Features

- Snowflake SQL stored procedures
- Incremental batch processing
- SCD Type 2 implementation with row hashing
- Watermark-based pipeline control
- Duplicate protection using MERGE
- Load tracking and logging
- Conformed Date dimension
- Multi-domain warehouse integration

---

## Performance Considerations

- Large fact tables (20M+ rows)
- Session-level aggregation
- Clustered by date for time-based queries
- Surrogate keys for optimized joins

---

## Business Capabilities Enabled

- Conversion funnel analysis
- Cart abandonment analysis
- Revenue per session
- Monthly executive KPIs
- Transaction + behavioral cross-domain analysis

---

## Tech Stack

- Snowflake
- SQL (Stored Procedures)
- Docker
- PostgreSQL (Airflow metadata)
- VSCode
- Power BI (optional reporting layer)

---

## What This Project Demonstrates

- End-to-end warehouse design
- Production-style incremental pipelines
- Dimensional modeling best practices
- Behavioral analytics modeling
- Engineering + analytics integration

## Author
Muhammad Afzal