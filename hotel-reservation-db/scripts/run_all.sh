#!/usr/bin/env bash
# ---------------------------------------------------------------------
# Build the hotel_reservation database from scratch and run every demo
# script, saving each script's output to outputs/.
#
#   Usage:  ./scripts/run_all.sh [mysql options]
#   e.g.    ./scripts/run_all.sh -u root -p
# ---------------------------------------------------------------------
set -euo pipefail
cd "$(dirname "$0")/.."
MYSQL=(mysql --default-character-set=utf8mb4 "$@")
mkdir -p outputs

echo "== Building database =="
for f in sql/01_schema.sql sql/02_functions_procedures.sql sql/03_triggers.sql \
         sql/04_views.sql sql/05_seed.sql; do
  echo "   $f"
  "${MYSQL[@]}" < "$f"
done

echo "== Running demo scripts (output -> outputs/) =="
"${MYSQL[@]}" --table < sql/07_advanced_queries.sql > outputs/07_advanced_queries.txt
"${MYSQL[@]}" --table < sql/08_optimisation.sql     > outputs/08_optimisation.txt
"${MYSQL[@]}" --table --force --unbuffered -vvv < sql/09_constraint_tests.sql \
                                   > outputs/09_constraint_tests.txt 2>&1 || true
# CRUD last: it changes data
"${MYSQL[@]}" --table < sql/06_crud_operations.sql  > outputs/06_crud_operations.txt

echo "Done. Re-run this script at any time to reset the data."
