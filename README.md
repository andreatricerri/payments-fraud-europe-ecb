# Payments and Fraud in Europe – ECB data (Python, PostgreSQL, Tableau)

**Question:** how do Europeans pay, how does Italy compare with the euro area, and where is payment fraud growing?

**Short answer:** cards now account for **58% of euro area transactions**, and card payments in Italy grow almost twice as fast as in the euro area (+13.8% vs +8.5% in 2025). Italy's card fraud rate is below average (16th of 20 countries). But fraud is moving from cards to credit transfers: in Italy, **credit transfer fraud rose from €24M to €121M per half-year** between 2022 and 2025, while card fraud fell.

[**Interactive dashboard on Tableau Public**](https://public.tableau.com/app/profile/andrea.tricerri/viz/PaymentsandFraudinEuropeECB/EUPaymentsandFraud)

![Dashboard](dashboard.png)

## Data

[ECB Data Portal – dataset PAY](https://data.ecb.europa.eu/data/datasets/PAY/data-information) (payment transactions, half-yearly, 2022-S1 to 2025-S2): number and value of card payments, credit transfers, direct debits, e-money payments and cheques, total and fraudulent, for 25 EU countries plus the euro area and the EU. Official data, collected under Regulation ECB/2020/59. Values are in millions (of transactions or of euro).

`get_data.py` downloads the data from the ECB API with the Python standard library and saves a clean CSV (5,976 rows). The data files are not in this repository: run the script to recreate them.

## Tools

Python (API download and cleaning), PostgreSQL, Tableau Public.

## How to run

```bash
python3 get_data.py                                 # ECB API -> data/ecb_payments.csv
createdb ecb_payments
psql -d ecb_payments -f sql/01_create_and_load.sql   # table, analysis view, data checks
psql -d ecb_payments -f sql/02_analysis.sql          # the 6 business questions
mkdir -p data/tableau
psql -d ecb_payments -f sql/03_tableau_export.sql    # CSVs for the dashboard
```

| File | What it does |
| --- | --- |
| `get_data.py` | Downloads dataset PAY from the ECB API, filters and reshapes it into a tidy CSV |
| `sql/01_create_and_load.sql` | Creates the table, loads the CSV, builds a view with totals and fraud side by side (conditional aggregation) |
| `sql/02_analysis.sql` | Six business questions (CTEs, window functions, LAG, RANK, FILTER, pivot with CASE) |
| `sql/03_tableau_export.sql` | Four views exported as CSV for Tableau |

## Key findings

| # | Question | Result (latest full year: 2025) |
| --- | --- | --- |
| 1 | How is the payment mix changing in the euro area? | Cards went from **52% to 58%** of transactions (2022-S1 → 2025-S2); direct debits fell from 18% to 14%, cheques from 0.9% to 0.4% |
| 2 | How fast are card payments growing? | Italy **+13.8%** in 2025 (9.6 billion card payments), euro area +8.5%. Italy has grown faster every year since 2023 |
| 3 | How do Italians pay compared with the euro area? | Much more **e-money (17% vs 6%)**, e.g. prepaid cards, and fewer credit transfers (15% vs 22%) and direct debits (9% vs 14%). Average card payment: €44 in Italy vs €38 |
| 4 | Which instrument has the highest fraud rate? | **Cards: €299 of fraud per €1M paid**, then e-money (€250). Credit transfers have a low rate (€11 per €1M) but the **largest amount: €2.3B** in the euro area |
| 5 | Where does Italy rank for card fraud? | **16th of 20** countries with complete data (€188 per €1M). France is first (€483), Portugal last (€57) |
| 6 | How is fraud evolving in Italy? | Card fraud fell from €47M (2023-S2) to €39M (2025-S2). **Credit transfer fraud grew five-fold**, from €24M to €121M per half-year |

## Recommendation

For an Italian bank or payment provider, the priority is no longer only card fraud, which is below the EU average and falling: it is credit transfer fraud (for example scams that push customers to send a transfer themselves), which grew five-fold in three years. The Verification of Payee checks required in the EU from October 2025 are a direct response to this.

## Limitations

- Fraud statistics exist only from 2022 (Regulation ECB/2020/59), so trends cover four years.
- Some countries do not publish all series (for example Germany has no card fraud data here); rankings use only countries with both half-years reported.
- Rates are by value (euro of fraud per euro paid); by number the ranking can change.
- Direct debit fraud in Italy is very small and volatile, so its percentage changes are not meaningful.

## Author

Andrea Tricerri · [LinkedIn](https://www.linkedin.com/in/andreatricerri) · [Tableau Public](https://public.tableau.com/app/profile/andrea.tricerri) · [GitHub](https://github.com/andreatricerri)
