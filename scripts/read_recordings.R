source("scripts/00_config.R")
source("R/filing_burden.R")

args <- commandArgs(trailingOnly = TRUE)
if (!length(args) %in% 1:2 || !dir.exists(args[1])) {
  stop("Usage: Rscript scripts/read_recordings.R FOLDER [wave.csv]")
}
reference <- read_filing_screens()
replay <- length(args) == 1L
index <- if (replay) reference else read_csv_text(args[2])
assert_key(index, "state_code")
if (!setequal(index$state_code, reference$state_code) ||
      !all(c("recorded_on", "recording") %in% names(index)) ||
      any(!grepl("^[A-Za-z0-9_]+[.](mov|mp4)$", index$recording))) {
  stop("Expected one dated recording per study state")
}

read_screen <- function(i) {
  row <- index[i, ]
  path <- file.path(args[1], row$recording)
  # Drive omits the extension on one QuickTime file.
  if (!file.exists(path)) path <- tools::file_path_sans_ext(path)
  if (!file.exists(path)) stop("Missing recording for ", row$state_code)
  sha <- hash_file(path)
  if (replay && sha != row$sha256) stop("Changed recording for ", row$state_code)
  times <- if (replay) unique(unlist(row[endsWith(names(row), "_s")])) else character()
  lines <- system2("swift", c(
    "-suppress-warnings", "scripts/filing_labels.swift", shQuote(path), times[nzchar(times)]
  ), stdout = TRUE)
  if (!is.null(attr(lines, "status")) || !length(lines)) stop("OCR failed for ", row$state_code)
  hits <- readr::read_tsv(I(paste0(paste(lines, collapse = "\n"), "\n")),
    col_names = c("second", "field", "label"), col_types = "ccc"
  )
  # The character counter can change as the applicant types. Compare its denominator.
  for (field in c("text", "counter", "pdf", "challenge", "otp", "upi")) {
    values <- hits[hits$field == field, ]
    if (replay) values <- values[values$second == row[[paste0(field, "_s")]], ]
    label <- sub("choracters", "characters", values$label, fixed = TRUE)
    label <- sub("pdf *upto", "PDF upto", label)
    label <- sub(" mb$", " MB", label)
    if (field %in% c("otp", "challenge")) {
      label <- sub("otp", "OTP", stringr::str_to_sentence(label))
    }
    if (field %in% c("text", "counter", "pdf") &&
          length(unique(sub("^[0-9]+/", "", label))) > 1L) {
      stop("Conflicting ", field, " readings for ", row$state_code, ". Review the recording.")
    }
    row[[paste0(field, "_s")]] <- if (length(label)) values$second[1] else ""
    if (field != "upi") row[[paste0(field, "_label")]] <- if (length(label)) label[1] else ""
  }
  row$sha256 <- sha
  row[names(reference)]
}

screens <- purrr::map_dfr(seq_len(nrow(index)), read_screen)
if (replay && !identical(as.data.frame(screens), as.data.frame(reference))) {
  stop("Recording labels differ from the reviewed readings. Check the frames before updating.")
}
burden <- filing_burden(read_csv_text("data/release/assignments.csv"), screens)
out <- file.path("data", "private", "filing")
write_csv_text(screens, file.path(out, "filing_screens.csv"))
write_csv_text(burden, file.path(out, "filing_burden.csv"))
message("Review the readings and table in ", out)
