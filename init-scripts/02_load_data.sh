#!/usr/bin/env bash
# Loads the CSVs into the telco schema with SQL*Loader after the tables exist.
set -euo pipefail

DATA_DIR=/data
WORK_DIR=/tmp/telco-load
mkdir -p "${WORK_DIR}"

echo "[telco-seed] Generating SQL*Loader control files..."

cat > "${WORK_DIR}/tariffs.ctl" <<'CTL'
OPTIONS (SKIP=1)
LOAD DATA
 CHARACTERSET UTF8
 INFILE '/data/TARIFFS.csv'
 INTO TABLE TARIFFS
 FIELDS TERMINATED BY ','
 OPTIONALLY ENCLOSED BY '"'
 TRAILING NULLCOLS
 ( TARIFF_ID, NAME, MONTHLY_FEE, DATA_LIMIT, MINUTE_LIMIT, SMS_LIMIT )
CTL

cat > "${WORK_DIR}/customers.ctl" <<'CTL'
OPTIONS (SKIP=1)
LOAD DATA
 CHARACTERSET UTF8
 INFILE '/data/CUSTOMERS.csv'
 INTO TABLE CUSTOMERS
 FIELDS TERMINATED BY ','
 OPTIONALLY ENCLOSED BY '"'
 TRAILING NULLCOLS
 ( CUSTOMER_ID,
   NAME,
   CITY,
   SIGNUP_DATE DATE "DD/MM/YYYY",
   TARIFF_ID )
CTL

cat > "${WORK_DIR}/monthly_stats.ctl" <<'CTL'
OPTIONS (SKIP=1)
LOAD DATA
 CHARACTERSET UTF8
 INFILE '/data/MONTHLY_STATS.csv'
 INTO TABLE MONTHLY_STATS
 FIELDS TERMINATED BY ','
 OPTIONALLY ENCLOSED BY '"'
 TRAILING NULLCOLS
 ( ID, CUSTOMER_ID, DATA_USAGE, MINUTE_USAGE, SMS_USAGE, PAYMENT_STATUS )
CTL

CONN="${APP_USER}/${APP_USER_PASSWORD}@localhost:1521/${ORACLE_DATABASE}"

load() {
    local name=$1
    echo "[telco-seed] Loading ${name}..."
    sqlldr userid="${CONN}" \
           control="${WORK_DIR}/${name}.ctl" \
           log="${WORK_DIR}/${name}.log" \
           bad="${WORK_DIR}/${name}.bad" \
           direct=false \
           errors=0
}

load tariffs
load customers
load monthly_stats

echo "[telco-seed] Data load complete."
