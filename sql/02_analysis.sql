-- =====================================================================
-- 02_analysis.sql - Six business questions on European payments
-- Data: ECB Data Portal, dataset PAY (half-yearly, values in millions)
-- Uses the view "payments" created in 01_create_and_load.sql
-- U2 = euro area, IT = Italy
-- =====================================================================


-- ---------------------------------------------------------------------
-- Q1. How is the payment mix changing over time in the euro area?
-- Share of each instrument in the number of transactions, per half-year.
-- Window function: SUM() OVER (PARTITION BY period) gives the period total
-- on every row, so each row can be divided by it.
-- ---------------------------------------------------------------------
SELECT
    period,
    instrument,
    ROUND(tx_count_mln, 0) AS transactions_mln,
    ROUND(100.0 * tx_count_mln / SUM(tx_count_mln) OVER (PARTITION BY period), 1) AS share_pct
FROM payments
WHERE area_code = 'U2'
  AND instrument_code IN ('CP0', 'CT0', 'DD', 'EMP0', 'CHQ')
  AND tx_count_mln IS NOT NULL
ORDER BY period, share_pct DESC;


-- ---------------------------------------------------------------------
-- Q2. How fast are card payments growing, in Italy and in the euro area?
-- Yearly totals (two half-years), then year-on-year growth with LAG().
-- Only complete years; growth is shown only if the previous year exists.
-- ---------------------------------------------------------------------
WITH yearly AS (
    SELECT
        area_name,
        year,
        SUM(tx_count_mln)     AS card_tx_mln,
        SUM(tx_value_eur_mln) AS card_value_eur_mln
    FROM payments
    WHERE instrument_code = 'CP0'
      AND area_code IN ('IT', 'U2')
    GROUP BY area_name, year
    HAVING COUNT(tx_count_mln) = 2            -- both half-years reported
),
with_prev AS (
    SELECT
        y.*,
        LAG(year)        OVER w AS prev_year,
        LAG(card_tx_mln) OVER w AS prev_card_tx_mln
    FROM yearly y
    WINDOW w AS (PARTITION BY area_name ORDER BY year)
)
SELECT
    area_name,
    year,
    ROUND(card_tx_mln, 0)                     AS card_tx_mln,
    ROUND(card_value_eur_mln / 1000, 1)       AS card_value_eur_bn,
    CASE WHEN prev_year = year - 1
         THEN ROUND(100.0 * (card_tx_mln / prev_card_tx_mln - 1), 1)
    END                                       AS yoy_growth_pct
FROM with_prev
ORDER BY area_name, year;


-- ---------------------------------------------------------------------
-- Q3. How do Italians pay compared with the euro area average?
-- Latest complete year: share of each instrument (by number) and the
-- average amount per transaction, Italy vs euro area side by side.
-- Conditional aggregation (CASE inside MAX) turns rows into columns.
-- ---------------------------------------------------------------------
WITH last_year AS (
    SELECT MAX(year) AS y
    FROM payments
    WHERE area_code = 'IT' AND instrument_code = 'CP0' AND half = 2
      AND tx_count_mln IS NOT NULL
),
yearly AS (
    SELECT
        p.area_code,
        p.instrument,
        SUM(p.tx_count_mln)     AS n,
        SUM(p.tx_value_eur_mln) AS v
    FROM payments p
    JOIN last_year l ON p.year = l.y
    WHERE p.area_code IN ('IT', 'U2')
      AND p.instrument_code IN ('CP0', 'CT0', 'DD', 'EMP0', 'CHQ')
    GROUP BY p.area_code, p.instrument
),
shares AS (
    SELECT
        area_code,
        instrument,
        100.0 * n / SUM(n) OVER (PARTITION BY area_code) AS share_pct,
        v / NULLIF(n, 0)                                 AS avg_eur_per_tx  -- both in millions
    FROM yearly
)
SELECT
    (SELECT y FROM last_year)                                       AS year,
    instrument,
    ROUND(MAX(CASE WHEN area_code = 'IT' THEN share_pct END), 1)    AS italy_share_pct,
    ROUND(MAX(CASE WHEN area_code = 'U2' THEN share_pct END), 1)    AS euro_area_share_pct,
    ROUND(MAX(CASE WHEN area_code = 'IT' THEN share_pct END)
        - MAX(CASE WHEN area_code = 'U2' THEN share_pct END), 1)    AS diff_pp,
    ROUND(MAX(CASE WHEN area_code = 'IT' THEN avg_eur_per_tx END), 0) AS italy_avg_eur,
    ROUND(MAX(CASE WHEN area_code = 'U2' THEN avg_eur_per_tx END), 0) AS euro_area_avg_eur
FROM shares
GROUP BY instrument
ORDER BY euro_area_share_pct DESC;


-- ---------------------------------------------------------------------
-- Q4. Which payment instrument has the highest fraud rate?
-- Euro area, latest complete year with fraud data.
-- Fraud rate by value = fraudulent euro / total euro.
-- Also shown as euro of fraud per 1 million euro paid (easier to read).
-- ---------------------------------------------------------------------
WITH last_year AS (
    SELECT MAX(year) AS y
    FROM payments
    WHERE area_code = 'U2' AND half = 2 AND fraud_value_eur_mln IS NOT NULL
),
yearly AS (
    SELECT
        p.instrument,
        SUM(p.tx_count_mln)        AS n,
        SUM(p.tx_value_eur_mln)    AS v,
        SUM(p.fraud_count_mln)     AS fn,
        SUM(p.fraud_value_eur_mln) AS fv
    FROM payments p
    JOIN last_year l ON p.year = l.y
    WHERE p.area_code = 'U2'
      AND p.instrument_code IN ('CP0', 'CT0', 'DD', 'EMP0', 'CHQ')
    GROUP BY p.instrument
)
SELECT
    (SELECT y FROM last_year)                 AS year,
    instrument,
    ROUND(fv, 1)                              AS fraud_value_eur_mln,
    ROUND(100.0 * fv / v, 4)                  AS fraud_rate_value_pct,
    ROUND(1000000.0 * fv / v, 0)              AS fraud_eur_per_1m_eur,
    ROUND(100.0 * fn / n, 4)                  AS fraud_rate_count_pct
FROM yearly
WHERE fv IS NOT NULL
ORDER BY fraud_rate_value_pct DESC;


-- ---------------------------------------------------------------------
-- Q5. Where does Italy rank for card fraud among EU countries?
-- Latest complete year with card fraud data; RANK() over the fraud rate
-- (1 = highest fraud rate). Aggregates (euro area, EU) excluded.
-- ---------------------------------------------------------------------
WITH last_year AS (
    SELECT MAX(year) AS y
    FROM payments
    WHERE area_code = 'IT' AND instrument_code = 'CP0' AND half = 2
      AND fraud_value_eur_mln IS NOT NULL
),
country_year AS (
    SELECT
        p.area_name,
        SUM(p.tx_value_eur_mln)    AS v,
        SUM(p.fraud_value_eur_mln) AS fv
    FROM payments p
    JOIN last_year l ON p.year = l.y
    WHERE p.instrument_code = 'CP0'
      AND NOT p.is_aggregate
    GROUP BY p.area_name
    HAVING COUNT(p.fraud_value_eur_mln) = 2   -- both half-years reported
)
SELECT
    RANK() OVER (ORDER BY fv / v DESC)        AS fraud_rank,
    COUNT(*) OVER ()                          AS countries_ranked,
    area_name,
    ROUND(fv, 1)                              AS card_fraud_eur_mln,
    ROUND(1000000.0 * fv / v, 0)              AS fraud_eur_per_1m_eur,
    CASE WHEN area_name = 'Italy' THEN '<-- Italy' END AS note
FROM country_year
ORDER BY fraud_rank;


-- ---------------------------------------------------------------------
-- Q6. How is fraud evolving in Italy, by instrument?
-- Half-year series since fraud data exist; change vs the same half of
-- the previous year with LAG(..., 2) (two half-years back), which
-- removes seasonality between first and second half.
-- ---------------------------------------------------------------------
WITH it AS (
    SELECT
        instrument,
        period,
        period_start,
        fraud_value_eur_mln,
        1000000.0 * fraud_value_eur_mln / tx_value_eur_mln AS fraud_eur_per_1m_eur
    FROM payments
    WHERE area_code = 'IT'
      AND instrument_code IN ('CP0', 'CT0', 'DD', 'EMP0', 'CHQ')
      AND fraud_value_eur_mln IS NOT NULL
)
SELECT
    instrument,
    period,
    ROUND(fraud_value_eur_mln, 1)  AS fraud_value_eur_mln,
    ROUND(fraud_eur_per_1m_eur, 0) AS fraud_eur_per_1m_eur,
    ROUND(100.0 * (fraud_value_eur_mln
          / NULLIF(LAG(fraud_value_eur_mln, 2) OVER w, 0) - 1), 1) AS change_vs_year_before_pct
FROM it
WINDOW w AS (PARTITION BY instrument ORDER BY period_start)
ORDER BY instrument, period_start;
