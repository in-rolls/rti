read_assignments <- function(frame, root = project_root) {
  catalog <- read_csv_text(file.path(root, "config", "batches.csv"))
  rows <- lapply(seq_len(nrow(catalog)), function(i) {
    batch <- catalog[i, ]
    assignments <- read_csv_text(file.path(root, batch$path))
    if (any(assignments$batch_id != batch$batch_id) || nrow(assignments) != as.integer(batch$n)) {
      stop("Batch catalog mismatch")
    }
    assignments$state_code <- sub("-.*", "", assignments$application_id)
    if (!"dept_group" %in% names(assignments)) assignments$dept_group <- assignments$tree_department
    if (!"randomization_stratum" %in% names(assignments)) {
      assignments$randomization_stratum <- switch(batch$randomization,
        state = assignments$state_code,
        batch = "batch",
        stop("Missing randomization stratum for ", batch$batch_id)
      )
    }
    if (!"authority_id" %in% names(assignments)) {
      # Exact portal names disambiguate offices whose normalized spellings coincide.
      key <- function(state, office) paste(state, office, sep = "|")
      index <- match(key(assignments$state, assignments$office_name), key(frame$state, frame$office_name))
      if (anyNA(index)) stop("Assignment has no exact frame match: ", assignments$application_id[is.na(index)][1])
      assignments$authority_id <- frame$authority_id[index]
    }
    assignments
  })
  assignments <- dplyr::bind_rows(rows)
  for (column in names(assignments)) assignments[[column]][is.na(assignments[[column]])] <- ""
  assert_key(assignments, "application_id")
  if (any(!assignments$authority_id %in% frame$authority_id)) stop("Assignment references an unknown authority")
  if (anyDuplicated(assignments$authority_id)) stop("Office selected in multiple frozen batches")
  assignments
}

build_release <- function(root = project_root) {
  verify_sources(root)
  frame <- build_frames(root)
  assignments <- public_assignments(read_assignments(frame, root))
  sources <- yaml::read_yaml(file.path(root, "config", "sources.yaml"))
  frame <- resolve_tg_locations(frame, read_csv_text(file.path(root, sources$TG$legacy)))
  tg <- assignments$state_code == "TG"
  index <- match(assignments$authority_id[tg], frame$authority_id)
  assignments[tg, c("district", "block")] <- frame[index, c("district", "block")]
  check_public_assignments(assignments)
  burden <- filing_burden(assignments, read_filing_screens(root))
  directory <- file.path(root, "data", "release")
  write_csv_text(frame, file.path(directory, "authorities.csv"))
  write_csv_text(assignments, file.path(directory, "assignments.csv"))
  write_csv_text(burden, file.path(directory, "filing_burden.csv"))
  paths <- c("authorities.csv", "assignments.csv", "filing_burden.csv")
  manifest <- data.frame(path = paths, sha256 = vapply(file.path(directory, paths), hash_file, character(1)))
  write_csv_text(manifest, file.path(directory, "checksums.csv"))
  invisible(list(authorities = frame, assignments = assignments))
}

build_site <- function(release, root = project_root, directory = file.path(root, "_site")) {
  dir.create(directory, recursive = TRUE, showWarnings = FALSE)
  file.copy(list.files(file.path(root, "site"), full.names = TRUE), directory, overwrite = TRUE)
  data <- file.path(directory, "data")
  dir.create(data, recursive = TRUE, showWarnings = FALSE)
  assignments <- public_assignments(release$assignments)
  jsonlite::write_json(assignments, file.path(data, "assignments.json"), dataframe = "rows", auto_unbox = TRUE)
  write_csv_text(assignments, file.path(data, "assignments.csv"))
  write_worklists(assignments, file.path(data, "worklists"))
  # Serve the hashed, issued instruments directly; no second rendering pipeline.
  file.copy(file.path(root, "data", "reference", "batches"), directory, recursive = TRUE, overwrite = TRUE)
  instruments <- read_csv_text(file.path(root, "config", "instruments.csv"))
  if (any(!file.exists(file.path(directory, "batches", instruments$path)))) stop("Missing issued instrument")
  instruments$name <- paste(instruments$treatment, instruments$template_version)
  instruments$path <- paste0("batches/", instruments$path)
  jsonlite::write_json(instruments, file.path(data, "instruments.json"), dataframe = "rows", auto_unbox = TRUE)
  # Postal filing: office addresses from the portals' public listings, and each state's online portal.
  addresses <- pio_addresses(assignments, root)
  if (contains_contact_details(addresses$pio_address)) stop("Contact details in office addresses")
  jsonlite::write_json(addresses, file.path(data, "addresses.json"), dataframe = "rows", auto_unbox = TRUE)
  jsonlite::write_json(state_portals(root), file.path(data, "portals.json"), auto_unbox = TRUE)
  invisible(directory)
}

read_issued_assignments <- function(root = project_root) {
  frozen <- read_assignments(build_frames(root), root)
  path <- file.path(root, "data", "private", "batches.rds")
  if (!file.exists(path)) {
    return(frozen)
  }
  batches <- readRDS(path)
  combine_issued_assignments(frozen, batches)
}

combine_issued_assignments <- function(frozen, batches) {
  pending <- lapply(batches, function(batch) {
    rows <- batch$assignments
    published <- frozen[frozen$batch_id %in% rows$batch_id, , drop = FALSE]
    if (!nrow(published)) return(rows)
    same_ids <- nrow(published) == nrow(rows) && setequal(published$application_id, rows$application_id)
    same_columns <- all(names(rows) %in% names(published))
    if (!same_ids || !same_columns) stop("Published batch differs from its private registration")
    published <- published[match(rows$application_id, published$application_id), , drop = FALSE]
    same_values <- vapply(names(rows), function(column) {
      identical(as.character(rows[[column]]), as.character(published[[column]]))
    }, logical(1))
    if (!all(same_values)) stop("Published batch differs from its private registration")
    NULL
  })
  issued <- dplyr::bind_rows(c(list(frozen), pending))
  assert_key(issued, "application_id")
  assert_key(issued, "authority_id")
  issued
}

register_batch <- function(batch, issued) {
  rows <- batch$assignments
  for (key in c("application_id", "authority_id")) {
    assert_key(rows, key)
    if (any(rows[[key]] %in% issued[[key]])) stop("Batch conflicts with issued ", key)
  }
  if (length(unique(rows$batch_id)) != 1L || any(rows$batch_id %in% issued$batch_id)) {
    stop("Batch ID already issued or invalid")
  }
  if (!all(c("template_version", "language", "channel", "assigned_ra", "treatment") %in% names(rows))) {
    stop("Batch lacks required instrument or assignment fields")
  }
  if (any(!rows$treatment %in% c("plain", "legal_salience"))) stop("Invalid treatment")
  invisible(batch)
}
