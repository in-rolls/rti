source(file.path(project_root, "R", "filing_burden.R"), local = TRUE)

testthat::test_that("the release reproduces screen readings without duplicating assignments", {
  directory <- file.path(project_root, "data", "release")
  assignments <- read_csv_text(file.path(directory, "assignments.csv"))
  burden <- filing_burden(assignments)
  testthat::expect_equal(nrow(burden), 5L)
  testthat::expect_equal(nrow(dplyr::inner_join(assignments, burden, by = c("state", "state_code"))), nrow(assignments))
  testthat::expect_setequal(burden$state_code[which(burden$labels_disagree)], c("DL", "KA", "TN"))
  testthat::expect_true(all(is.na(burden$labels_disagree[burden$state_code %in% c("TG", "MH")])))
  testthat::expect_equal(burden$otp_prompt[burden$state_code == "DL"], "unknown")
  path <- tempfile()
  on.exit(unlink(path))
  write_csv_text(burden, path)
  checks <- read_csv_text(file.path(directory, "checksums.csv"))
  testthat::expect_identical(hash_file(path), hash_file(file.path(directory, "filing_burden.csv")))
  testthat::expect_identical(hash_file(path), checks$sha256[checks$path == "filing_burden.csv"])
})

testthat::test_that("missing evidence and unexpected labels fail before publication", {
  x <- read_filing_screens()
  a <- read_csv_text(file.path(project_root, "data", "release", "assignments.csv"))
  testthat::expect_error(filing_burden(a, x[-1, ]), "coverage")
  testthat::expect_error(filing_burden(a, rbind(x, x[1, ])), "duplicate key")
  x$pdf_label[1] <- "100 KB"
  testthat::expect_error(filing_burden(a, x), "Unrecognized")
  x <- read_filing_screens()
  x$otp_s[x$state_code == "TN"] <- ""
  testthat::expect_error(filing_burden(a, x), "evidence time")
  x <- read_filing_screens()
  x$text_label[x$state_code == "DL"] <- "3000 characters"
  testthat::expect_false(filing_burden(a, x)$labels_disagree[x$state_code == "DL"])
})
