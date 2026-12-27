-- =====================================================================
-- 01_create_and_load.sql
-- Creates the table, loads the CSV produced by get_data.py and builds
-- the analysis view. Run it from the project folder with:
--     psql -d ecb_payments -f sql/01_create_and_load.sql
-- (\copy is a psql command: it does not work inside DBeaver)
-- =====================================================================

DROP TABLE IF EXISTS payments_raw CASCADE;

CREATE TABLE payments_raw (
    area_code        VARCHAR(4)   NOT NULL,  -- IT, DE, ... U2 = euro area, B0 = EU
    area_name        VARCHAR(40)  NOT NULL,
    is_aggregate     BOOLEAN      NOT NULL,  -- TRUE for euro area / EU totals
    instrument_code  VARCHAR(6)   NOT NULL,  -- CP0, CT0, DD, EMP0, CHQ, TOTL1
    instrument       VARCHAR(40)  NOT NULL,
    psp_role         SMALLINT     NOT NULL,  -- 1 = payer's PSP, 2 = payee's PSP
    is_fraud         BOOLEAN      NOT NULL,  -- FALSE = all transactions, TRUE = fraudulent only
    unit             VARCHAR(6)   NOT NULL,  -- 'number' or 'eur'
    period           VARCHAR(7)   NOT NULL,  -- e.g. 2024-S1
    year             SMALLINT     NOT NULL,
    half             SMALLINT     NOT NULL,
    period_start     DATE         NOT NULL,
    value_mln        NUMERIC      NOT NULL,  -- millions (of transactions or of euro)
    PRIMARY KEY (area_code, instrument_code, psp_role, is_fraud, unit, period)
);

\copy payments_raw FROM 'data/ecb_payments.csv' WITH (FORMAT csv, HEADER true)

-- ---------------------------------------------------------------------
-- Analysis view: one row per area / instrument / half-year, with
-- totals and fraud side by side (conditional aggregation = pivot).
-- Reporting side, as in ECB publications: payer's PSP for cards,
-- credit transfers, e-money and cheques; payee's PSP for direct debits
-- (a direct debit is initiated by the payee).
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW payments AS
SELECT
    area_code,
    area_name,
    is_aggregate,
    instrument_code,
    instrument,
    year,
    half,
    period,
    period_start,
    SUM(value_mln) FILTER (WHERE NOT is_fraud AND unit = 'number') AS tx_count_mln,
    SUM(value_mln) FILTER (WHERE NOT is_fraud AND unit = 'eur')    AS tx_value_eur_mln,
    SUM(value_mln) FILTER (WHERE is_fraud AND unit = 'number')     AS fraud_count_mln,
    SUM(value_mln) FILTER (WHERE is_fraud AND unit = 'eur')        AS fraud_value_eur_mln
FROM payments_raw
WHERE (instrument_code = 'DD'  AND psp_role = 2)
   OR (instrument_code <> 'DD' AND psp_role = 1)
GROUP BY area_code, area_name, is_aggregate, instrument_code, instrument,
         year, half, period, period_start;

-- ---------------------------------------------------------------------
-- Data checks
-- ---------------------------------------------------------------------
-- Rows loaded and period covered
SELECT COUNT(*)            AS rows_loaded,
       MIN(period)         AS first_period,
       MAX(period)         AS last_period,
       COUNT(DISTINCT area_code) FILTER (WHERE NOT is_aggregate) AS countries
FROM payments_raw;

-- Fraud data start in 2022 (Regulation ECB/2020/59)
SELECT is_fraud, MIN(period) AS first_period, MAX(period) AS last_period, COUNT(*) AS n_rows
FROM payments_raw
GROUP BY is_fraud;

-- Which countries have card fraud data, and for how many half-years
SELECT area_name, COUNT(*) AS half_years_with_card_fraud
FROM payments
WHERE instrument_code = 'CP0' AND fraud_value_eur_mln IS NOT NULL
GROUP BY area_name
ORDER BY area_name;
