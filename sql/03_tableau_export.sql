-- =====================================================================
-- 03_tableau_export.sql - Builds three views for the dashboard and
-- exports them as CSV files into data/tableau/.
-- Run it from the project folder with:
--     mkdir -p data/tableau
--     psql -d ecb_payments -f sql/03_tableau_export.sql
-- The column "instrument" has the same name in all three files, so one
-- Tableau filter can drive every chart. Values are whole numbers so Tableau
-- reads them as numbers in any language setting.
-- =====================================================================

-- 1) Map and ranking: fraud rate by country, instrument and year (complete years only)
DROP VIEW IF EXISTS tableau_fraud_map;
CREATE VIEW tableau_fraud_map AS
SELECT
    area_name                                           AS country,
    area_code                                           AS country_code,
    instrument,
    year,
    ROUND(SUM(tx_value_eur_mln))                        AS tx_value_eur_mln,
    ROUND(SUM(fraud_value_eur_mln) * 1000)              AS fraud_value_eur_thousand,
    ROUND(1000000.0 * SUM(fraud_value_eur_mln)
          / NULLIF(SUM(tx_value_eur_mln), 0))           AS fraud_eur_per_1m_eur
FROM payments
WHERE NOT is_aggregate
  AND instrument_code IN ('CP0', 'CT0', 'DD', 'EMP0', 'CHQ')
GROUP BY area_name, area_code, instrument, year
HAVING COUNT(fraud_value_eur_mln) = 2
   AND COUNT(tx_value_eur_mln) = 2;

-- 2) Line: payment mix over time (share of number of transactions),
--    euro area and Italy, every half-year
DROP VIEW IF EXISTS tableau_mix;
CREATE VIEW tableau_mix AS
SELECT
    area_name                                           AS area,
    period,
    period_start,
    instrument,
    ROUND(tx_count_mln)                                 AS tx_count_mln,
    ROUND(100.0 * tx_count_mln
          / SUM(tx_count_mln) OVER (PARTITION BY area_code, period)) AS share_pct
FROM payments
WHERE area_code IN ('U2', 'IT')
  AND instrument_code IN ('CP0', 'CT0', 'DD', 'EMP0', 'CHQ')
  AND tx_count_mln IS NOT NULL;

-- 3) Italy fraud by instrument, every half-year (fraud in thousand euro)
DROP VIEW IF EXISTS tableau_it_fraud;
CREATE VIEW tableau_it_fraud AS
SELECT
    period,
    period_start,
    instrument,
    ROUND(fraud_value_eur_mln * 1000)                   AS fraud_value_eur_thousand,
    ROUND(1000000.0 * fraud_value_eur_mln
          / NULLIF(tx_value_eur_mln, 0))                AS fraud_eur_per_1m_eur
FROM payments
WHERE area_code = 'IT'
  AND instrument_code IN ('CP0', 'CT0', 'DD', 'EMP0')
  AND fraud_value_eur_mln IS NOT NULL;

-- 4) Italy vs euro area, every complete year
--    (share of transactions, average amount, fraud per 1M euro)
DROP VIEW IF EXISTS tableau_it_vs_ea;
CREATE VIEW tableau_it_vs_ea AS
WITH yearly AS (
    SELECT
        area_name, area_code, instrument, year,
        SUM(tx_count_mln)        AS n,
        SUM(tx_value_eur_mln)    AS v,
        SUM(fraud_value_eur_mln) AS fv,
        COUNT(tx_count_mln)      AS halves
    FROM payments
    WHERE area_code IN ('U2', 'IT')
      AND instrument_code IN ('CP0', 'CT0', 'DD', 'EMP0', 'CHQ')
    GROUP BY area_name, area_code, instrument, year
)
SELECT
    area_name                                            AS area,
    instrument,
    year,
    ROUND(100.0 * n / SUM(n) OVER (PARTITION BY area_code, year)) AS share_pct,
    ROUND(v / NULLIF(n, 0))                              AS avg_eur_per_tx,
    ROUND(1000000.0 * fv / NULLIF(v, 0))                 AS fraud_eur_per_1m_eur
FROM yearly
WHERE halves = 2;

\copy (SELECT * FROM tableau_fraud_map ORDER BY country, instrument, year) TO 'data/tableau/fraud_map.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM tableau_mix ORDER BY area, period_start, instrument) TO 'data/tableau/payment_mix.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM tableau_it_fraud ORDER BY instrument, period_start) TO 'data/tableau/italy_fraud.csv' WITH (FORMAT csv, HEADER true)
\copy (SELECT * FROM tableau_it_vs_ea ORDER BY year, instrument, area) TO 'data/tableau/italy_vs_euro_area.csv' WITH (FORMAT csv, HEADER true)
