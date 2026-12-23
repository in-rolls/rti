read_filing_screens <- function(root = project_root) {
  read_csv_text(file.path(root, "data", "reference", "filing_screens.csv"))
}

filing_burden <- function(assignments, screens = read_filing_screens()) {
  states <- dplyr::distinct(assignments, state_code, state)
  assert_key(states, "state_code")
  assert_key(screens, "state_code")
  assert_key(screens, "sha256")
  if (!setequal(states$state_code, screens$state_code)) {
    stop("Screen coverage differs from issued states")
  }

  x <- screens
  if (
    any(!grepl("^[a-f0-9]{64}$", x$sha256)) ||
      any(!grepl("^[A-Za-z0-9_]+[.](mov|mp4)$", x$recording)) ||
      anyNA(as.Date(x$recorded_on, format = "%Y-%m-%d"))
  ) {
    stop("Invalid recording metadata")
  }
  for (field in c("text", "counter", "pdf", "challenge", "otp")) {
    seconds <- x[[paste0(field, "_s")]]
    label <- x[[paste0(field, "_label")]]
    if (any(nzchar(seconds) != nzchar(label)) || any(!grepl("^[0-9]*$", seconds))) {
      stop("Missing or invalid evidence time for ", field)
    }
  }

  text <- stringr::str_match(x$text_label, "^([1-9][0-9]*) (words|characters)$")
  counter <- stringr::str_match(x$counter_label, "^[0-9]+/([1-9][0-9]*) (words|characters) entered$")
  pdf <- stringr::str_match(x$pdf_label, "^only PDF upto ([1-9][0-9]*) MB$")
  if (
    anyNA(text) || anyNA(pdf) || any(nzchar(x$counter_label) & is.na(counter[, 1])) ||
      any(!x$challenge_label %in% c("", "Enter captcha code", "Enter security code")) ||
      any(!x$otp_label %in% c("", "Enter OTP", "Enter OTP number", "Submit OTP")) ||
      any(!grepl("^[0-9]*$", x$upi_s))
  ) {
    stop("Unrecognized filing screen label or time")
  }

  # An unseen prompt may have appeared earlier or on a different filing route.
  observed <- function(value) ifelse(nzchar(value), "observed", "unknown")
  tibble::tibble(
    state_code = x$state_code,
    state = states$state[match(x$state_code, states$state_code)],
    recorded_on = x$recorded_on,
    text_limit = as.integer(text[, 2]),
    text_unit = text[, 3],
    counter_limit = as.integer(counter[, 2]),
    counter_unit = counter[, 3],
    labels_disagree = text_limit != counter_limit | text_unit != counter_unit,
    pdf_limit_mb = as.integer(pdf[, 2]),
    challenge = dplyr::recode(x$challenge_label,
      "Enter captcha code" = "captcha", "Enter security code" = "security_code",
      .default = "unknown"
    ),
    otp_prompt = observed(x$otp_label),
    upi_payment_screen = observed(x$upi_s)
  )
}
