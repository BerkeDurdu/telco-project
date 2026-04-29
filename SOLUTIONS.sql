-- TELCO PROJECT - SOLUTIONS.sql
-- 11 SQL queries answering the questions in README.md.

ALTER SESSION SET NLS_DATE_FORMAT = 'DD/MM/YYYY';


-- 1. Tariff-based customer queries

-- 1.1 - Customers on the 'Kobiye Destek' tariff.
-- Joining CUSTOMERS to TARIFFS on TARIFF_ID and then filtering by the tariff
-- name. I went with the name on purpose instead of a hard-coded numeric ID
-- so this still works if someone re-numbers the tariff catalog later. Only
-- the customer-identifying columns are returned, ordered by CUSTOMER_ID so
-- the output is stable and easy to spot-check against the CSV.
SELECT  c.CUSTOMER_ID,
        c.NAME       AS CUSTOMER_NAME,
        c.CITY,
        c.SIGNUP_DATE,
        t.NAME       AS TARIFF_NAME
FROM    CUSTOMERS c
JOIN    TARIFFS   t ON c.TARIFF_ID = t.TARIFF_ID
WHERE   t.NAME = 'Kobiye Destek'
ORDER BY c.CUSTOMER_ID;


-- 1.2 - Newest customer on the 'Kobiye Destek' tariff.
-- Same join as 1.1, but I want the most recent sign-up only. Sorting by
-- SIGNUP_DATE DESC and grabbing the first row WITH TIES. The TIES part
-- matters: if two people signed up on the exact same day, both should come
-- back instead of Oracle picking one of them at random.
SELECT  c.CUSTOMER_ID,
        c.NAME       AS CUSTOMER_NAME,
        c.CITY,
        c.SIGNUP_DATE,
        t.NAME       AS TARIFF_NAME
FROM    CUSTOMERS c
JOIN    TARIFFS   t ON c.TARIFF_ID = t.TARIFF_ID
WHERE   t.NAME = 'Kobiye Destek'
ORDER BY c.SIGNUP_DATE DESC
FETCH FIRST 1 ROW WITH TIES;


-- 2. Tariff distribution

-- 2.1 - Customer count and percentage per tariff.
-- LEFT JOIN from TARIFFS to CUSTOMERS so that even a tariff with zero
-- customers still appears in the result with a 0, instead of dropping out
-- entirely. The percentage column is built with an analytic SUM in the same
-- pass, which avoids writing a separate subquery just for the grand total.
-- Sort is by customer count descending so the most popular tariff is on top.
SELECT  t.TARIFF_ID,
        t.NAME                                               AS TARIFF_NAME,
        COUNT(c.CUSTOMER_ID)                                 AS CUSTOMER_COUNT,
        ROUND(
            COUNT(c.CUSTOMER_ID) * 100 /
            NULLIF(SUM(COUNT(c.CUSTOMER_ID)) OVER (), 0),
        2)                                                   AS PERCENTAGE
FROM    TARIFFS   t
LEFT JOIN CUSTOMERS c ON c.TARIFF_ID = t.TARIFF_ID
GROUP BY t.TARIFF_ID, t.NAME
ORDER BY CUSTOMER_COUNT DESC;


-- 3. Customer signup analysis

-- 3.1 - Earliest customers to sign up.
-- The README hint warns that the smallest CUSTOMER_ID is not necessarily
-- the earliest signup, so I'm filtering on SIGNUP_DATE = MIN(SIGNUP_DATE)
-- rather than trusting the surrogate key. The scalar subquery brings back
-- every customer that joined on the first day, ties included. Output is
-- ordered by CUSTOMER_ID for a deterministic listing.
SELECT  c.CUSTOMER_ID,
        c.NAME       AS CUSTOMER_NAME,
        c.CITY,
        c.SIGNUP_DATE,
        t.NAME       AS TARIFF_NAME
FROM    CUSTOMERS c
JOIN    TARIFFS   t ON c.TARIFF_ID = t.TARIFF_ID
WHERE   c.SIGNUP_DATE = (SELECT MIN(SIGNUP_DATE) FROM CUSTOMERS)
ORDER BY c.CUSTOMER_ID;


-- 3.2 - City distribution of those earliest customers.
-- Same population as 3.1, this time grouped by city. Reusing the exact
-- subquery on purpose, so the totals here add up to the row count of 3.1
-- and the two queries can't drift apart. Sort is count descending with
-- city alphabetical as the tiebreaker.
SELECT  c.CITY,
        COUNT(*) AS CUSTOMER_COUNT
FROM    CUSTOMERS c
WHERE   c.SIGNUP_DATE = (SELECT MIN(SIGNUP_DATE) FROM CUSTOMERS)
GROUP BY c.CITY
ORDER BY CUSTOMER_COUNT DESC, c.CITY ASC;


-- 4. Missing monthly records

-- 4.1 - Customers with no monthly record.
-- Anti-join: LEFT JOIN onto MONTHLY_STATS and then keep only the rows where
-- the right-hand side came back NULL. Those are exactly the customers that
-- never got a monthly row inserted. The FK index on
-- MONTHLY_STATS.CUSTOMER_ID keeps this fast even on the full table.
SELECT  c.CUSTOMER_ID,
        c.NAME      AS CUSTOMER_NAME,
        c.CITY,
        c.SIGNUP_DATE
FROM    CUSTOMERS     c
LEFT JOIN MONTHLY_STATS m ON m.CUSTOMER_ID = c.CUSTOMER_ID
WHERE   m.CUSTOMER_ID IS NULL
ORDER BY c.CUSTOMER_ID;


-- 4.2 - City distribution of customers with missing records.
-- Same anti-join as 4.1, just rolled up by city this time. The point is to
-- see whether the missing-record problem is concentrated in a handful of
-- cities or spread out everywhere. Worst city first so the data-quality
-- team knows where to start.
SELECT  c.CITY,
        COUNT(*) AS MISSING_CUSTOMER_COUNT
FROM    CUSTOMERS     c
LEFT JOIN MONTHLY_STATS m ON m.CUSTOMER_ID = c.CUSTOMER_ID
WHERE   m.CUSTOMER_ID IS NULL
GROUP BY c.CITY
ORDER BY MISSING_CUSTOMER_COUNT DESC, c.CITY ASC;


-- 5. Usage analysis

-- 5.1 - Customers who used at least 75% of their data limit.
-- Joining all three tables so each customer's data limit sits next to their
-- actual usage. Tariffs with DATA_LIMIT = 0 (the Kurumsal SMS package falls
-- into this category) are filtered out, because dividing by zero errors and
-- 'percentage of allowance' isn't a meaningful question when there is no
-- allowance. Ordered by usage percent so the heaviest users come up first.
SELECT  c.CUSTOMER_ID,
        c.NAME                                        AS CUSTOMER_NAME,
        c.CITY,
        t.NAME                                        AS TARIFF_NAME,
        t.DATA_LIMIT,
        m.DATA_USAGE,
        ROUND(m.DATA_USAGE * 100 / t.DATA_LIMIT, 2)   AS USAGE_PERCENT
FROM    CUSTOMERS     c
JOIN    TARIFFS       t ON t.TARIFF_ID  = c.TARIFF_ID
JOIN    MONTHLY_STATS m ON m.CUSTOMER_ID = c.CUSTOMER_ID
WHERE   t.DATA_LIMIT > 0
  AND   m.DATA_USAGE >= t.DATA_LIMIT * 0.75
ORDER BY USAGE_PERCENT DESC, c.CUSTOMER_ID;


-- 5.2 - Customers who fully exhausted all three limits.
-- Same join as 5.1, but the WHERE clause now requires all three usage
-- dimensions to be at or over the limit at the same time: data, minutes and
-- SMS. Each one also gets a 'limit > 0' check so a tariff that doesn't
-- include that particular allowance isn't accidentally flagged as
-- exhausted. An empty result is entirely possible and would just mean no
-- one in the dataset actually maxed out everything.
SELECT  c.CUSTOMER_ID,
        c.NAME                          AS CUSTOMER_NAME,
        c.CITY,
        t.NAME                          AS TARIFF_NAME,
        m.DATA_USAGE,    t.DATA_LIMIT,
        m.MINUTE_USAGE,  t.MINUTE_LIMIT,
        m.SMS_USAGE,     t.SMS_LIMIT
FROM    CUSTOMERS     c
JOIN    TARIFFS       t ON t.TARIFF_ID  = c.TARIFF_ID
JOIN    MONTHLY_STATS m ON m.CUSTOMER_ID = c.CUSTOMER_ID
WHERE   t.DATA_LIMIT   > 0 AND m.DATA_USAGE   >= t.DATA_LIMIT
  AND   t.MINUTE_LIMIT > 0 AND m.MINUTE_USAGE >= t.MINUTE_LIMIT
  AND   t.SMS_LIMIT    > 0 AND m.SMS_USAGE    >= t.SMS_LIMIT
ORDER BY c.CUSTOMER_ID;


-- 6. Payment analysis

-- 6.1 - Customers with unpaid fees.
-- PAYMENT_STATUS in MONTHLY_STATS can be PAID, LATE or UNPAID. The question
-- literally says 'unpaid', so I'm filtering on UNPAID only and treating LATE
-- as its own separate state rather than lumping the two together. Tariff and
-- monthly fee are joined back in so the amount owed sits right next to
-- each customer in the output.
SELECT  c.CUSTOMER_ID,
        c.NAME                AS CUSTOMER_NAME,
        c.CITY,
        t.NAME                AS TARIFF_NAME,
        t.MONTHLY_FEE         AS UNPAID_AMOUNT,
        m.PAYMENT_STATUS
FROM    MONTHLY_STATS m
JOIN    CUSTOMERS     c ON c.CUSTOMER_ID = m.CUSTOMER_ID
JOIN    TARIFFS       t ON t.TARIFF_ID   = c.TARIFF_ID
WHERE   m.PAYMENT_STATUS = 'UNPAID'
ORDER BY c.CUSTOMER_ID;


-- 6.2 - Payment status distribution per tariff.
-- Group by tariff and payment status, then count what's in each bucket. The
-- ordering puts tariff name first and payment status second, so each tariff's
-- PAID / LATE / UNPAID rows end up sitting next to each other in the output.
-- The result reads like a small matrix you can scan visually to compare
-- payment behaviour across tariffs.
SELECT  t.TARIFF_ID,
        t.NAME                AS TARIFF_NAME,
        m.PAYMENT_STATUS,
        COUNT(*)              AS CUSTOMER_COUNT
FROM    MONTHLY_STATS m
JOIN    CUSTOMERS     c ON c.CUSTOMER_ID = m.CUSTOMER_ID
JOIN    TARIFFS       t ON t.TARIFF_ID   = c.TARIFF_ID
GROUP BY t.TARIFF_ID, t.NAME, m.PAYMENT_STATUS
ORDER BY t.NAME, m.PAYMENT_STATUS;
