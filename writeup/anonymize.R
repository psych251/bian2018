# Anonymize the Qualtrics export before it goes anywhere public.
#
# Input  (private, gitignored):  private/qualtrics_export.csv   the raw Qualtrics download, untouched
#                                (Phase 2: private/replication-phase2_export.csv)
# Output (public, committed):    data/<id>/<id>_raw.csv         what replication-report.qmd reads
# Output (private, gitignored):  private/identifiers.csv        ResponseId -> Prolific ID, for payment only
#                                (Phase 2: private/replication-phase2_identifiers.csv)
#
# Run from the writeup/ folder:  Rscript anonymize.R            (Phase 1)
#                                Rscript anonymize.R replication-phase2
#
# The output keeps Qualtrics' layout (question-text row and ImportId row under the header) so
# read_phase() in the report reads it the same way. Two things change: identifying columns are
# dropped, and a same_referral column is added (computed here, because the report can no longer
# see the referral names). Phase 2 has four referral names and relations; all are dropped.

library(tidyverse)

args <- commandArgs(trailingOnly = TRUE)
experiment_id <- if (length(args) >= 1) args[1] else "replication"

# Each phase has its own input, output and id-mapping files, so running one phase can never
# overwrite another's. Phase 1 ("replication") keeps its original file names.
phase1_id <- "replication"
in_path  <- file.path("..", "private", if (experiment_id == phase1_id) "qualtrics_export.csv"
                                       else paste0(experiment_id, "_export.csv"))
out_dir  <- file.path("..", "data", experiment_id)
out_path <- file.path(out_dir, paste0(experiment_id, "_raw.csv"))
id_path  <- file.path("..", "private", if (experiment_id == phase1_id) "identifiers.csv"
                                       else paste0(experiment_id, "_identifiers.csv"))

if (!file.exists(in_path)) stop("Put the raw Qualtrics export at ", normalizePath(in_path, mustWork = FALSE))

raw <- read_csv(in_path, col_types = cols(.default = "c"), show_col_types = FALSE)
# Responses that started before this date are earlier pilot/test runs and are dropped. Must
# happen here, before the StartDate column is removed below.
first_start_date <- if (experiment_id == phase1_id) "2026-10-26" else "2026-11-16"   # Phase 2 launch: week of Nov 16

# Rows 1-2 are Qualtrics' question text and ImportId; keep them. Drop "Survey Preview" test
# responses (anything not collected as a real response, Status == "IP Address").
raw <- raw[seq_len(nrow(raw)) <= 2 |
             (raw$Status == "IP Address" & substr(raw$StartDate, 1, 10) >= first_start_date), ]

# Repeat participants: anyone whose Prolific ID appears more than once took the study twice,
# which is not allowed under the IRB protocol. ALL of their responses (first and second) are
# dropped. Has to happen here, before PROLIFIC_PID is removed below.
n_before <- nrow(raw) - 2
repeat_ids <- raw[-(1:2), ] |> count(PROLIFIC_PID) |> filter(n > 1) |> pull(PROLIFIC_PID)
raw <- raw[c(TRUE, TRUE, !(raw$PROLIFIC_PID[-(1:2)] %in% repeat_ids)), ]
message("Dropped ", n_before - (nrow(raw) - 2), " responses from ", length(repeat_ids),
        " Prolific IDs that took the study more than once (both attempts removed).")

is_data <- seq_len(nrow(raw)) > 2

# Referral-name comparison first, while the names are still here. Phase 1 has two referral
# names (ref_name_1, ref_name_2); Phase 2 has four. same_referral is TRUE if ANY two of the
# names a person gave are the same (ignoring case and extra spaces). Blank names never match.
norm <- function(x) str_squish(str_to_lower(x))
name_cols <- grep("^ref_name_[0-9]+$", names(raw), value = TRUE)
any_repeat <- function(...) { v <- c(...); v <- v[!is.na(v)]; anyDuplicated(v) > 0 }
raw$same_referral <- ""
raw$same_referral[is_data] <- as.character(
  pmap_lgl(lapply(raw[is_data, name_cols], norm), any_repeat))

# Payment link: real responses only, never published.
raw[is_data & raw$Status == "IP Address", ] |>
  select(ResponseId, PROLIFIC_PID) |>
  write_csv(id_path)

# Everything that identifies a person, or could: Prolific/Qualtrics ids, names of the people
# referred, free text (which can contain anything), timestamps, and IP/location fields.
identifying <- c("PID", "PROLIFIC_PID", "STUDY_ID", "SESSION_ID",
                 name_cols, grep("^ref_relation_[0-9]+$", names(raw), value = TRUE), "feedback",
                 "StartDate", "EndDate", "RecordedDate",
                 "IPAddress", "RecipientLastName", "RecipientFirstName", "RecipientEmail",
                 "ExternalReference", "LocationLatitude", "LocationLongitude")

dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
raw |>
  select(-any_of(identifying)) |>
  write_csv(out_path)

message("Wrote ", out_path, " (", sum(is_data), " responses). Dropped: ",
        paste(intersect(identifying, names(raw)), collapse = ", "))
message("Wrote ", id_path, " (private). Check the output for anything identifying before committing.")
