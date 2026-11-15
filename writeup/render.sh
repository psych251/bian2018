#!/usr/bin/env bash
# Anonymize each phase's private Qualtrics export, then render the report.
#   ./render.sh
# Phase 1 reads private/qualtrics_export.csv; Phase 2 reads private/replication-phase2_export.csv.
# Each phase writes only its own public data folder and its own id-mapping file, so the two
# never overwrite each other. A phase with no private export is skipped (its existing public
# data is used as is).
set -euo pipefail
cd "$(dirname "$0")"

if [ -f ../private/qualtrics_export.csv ]; then
  Rscript anonymize.R replication
else
  echo "No private/qualtrics_export.csv; using the existing public Phase 1 data."
fi
if [ -f ../private/replication-phase2_export.csv ]; then
  Rscript anonymize.R replication-phase2
else
  echo "No private/replication-phase2_export.csv; skipping Phase 2."
fi

quarto render replication-report.qmd
