# Postal addresses of the offices in the frame, for applications sent by post.
# Every address comes from a state portal's own public listing, already frozen
# in this repository; nothing here is typed by hand.
#   Tamil Nadu: the office tree crawled from rtionline.tn.gov.in (address under each office name).
#   Karnataka:  the nodal-officer roster at rtionline.karnataka.gov.in/NodalOfficerDetails.php.
#   Telangana, Delhi, Maharashtra: the portals publish no address without a login or CAPTCHA,
#   so the address is left blank and the assistant looks it up.

address_sources <- c(
  TN = "Tamil Nadu RTI portal office list (rtionline.tn.gov.in)",
  KA = "Karnataka RTI portal nodal officer list (rtionline.karnataka.gov.in/NodalOfficerDetails.php)"
)

# Official contact numbers and email addresses are not needed on an envelope;
# dropping them keeps the public files free of anything that looks like contact details.
strip_contact_details <- function(text) {
  email <- "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"
  phone <- "(?<![0-9A-Za-z.])(?:\\+?91[ -]?)?(?:[6-9][0-9]{9}|0[0-9]{10})(?![0-9A-Za-z])"
  text <- gsub(paste(email, phone, sep = "|"), "", text, perl = TRUE)
  text <- gsub("(\\s*,\\s*)+", ", ", text, perl = TRUE)
  normalize_text(gsub("^[,\\s]+|[,\\s]+$", "", text, perl = TRUE))
}

parse_karnataka_roster <- function(html) {
  document <- xml2::read_html(html)
  rows <- xml2::xml_find_all(document, "//table[@id='example']/tbody/tr[count(td) >= 5]")
  cell <- function(row, i) {
    node <- xml2::xml_find_all(row, "./td")[[i]]
    for (br in xml2::xml_find_all(node, ".//br")) xml2::xml_replace(br, xml2::read_xml("<span>, </span>"))
    normalize_text(xml2::xml_text(node))
  }
  data.frame(
    office_name = vapply(rows, cell, character(1), i = 2L),
    address = vapply(rows, cell, character(1), i = 5L)
  )
}

pio_addresses <- function(assignments, root = project_root) {
  assert_key(assignments, "application_id")
  tn <- read_csv_text(file.path(root, "data", "reference", "tn", "universe_categorized.csv"))
  tn <- tn[!duplicated(tn$node_id), ]
  roster <- parse_karnataka_roster(file.path(
    root, "data", "raw", "ka", "portal_scrape_2026-09-07", "NodalOfficerDetails.html"
  ))
  roster <- roster[!duplicated(normalize_key(roster$office_name)), ]
  address <- rep("", nrow(assignments))
  is_tn <- assignments$state_code == "TN"
  address[is_tn] <- tn$address[match(assignments$node_id[is_tn], tn$node_id)]
  is_ka <- assignments$state_code == "KA"
  index <- match(normalize_key(assignments$office_name[is_ka]), normalize_key(roster$office_name))
  address[is_ka] <- roster$address[index]
  address <- strip_contact_details(dplyr::coalesce(address, ""))
  source <- ifelse(nzchar(address), unname(address_sources[assignments$state_code]), "")
  data.frame(
    application_id = assignments$application_id, pio_address = address,
    address_source = dplyr::coalesce(source, "")
  )
}

state_portals <- function(root = project_root) {
  yaml::read_yaml(file.path(root, "config", "portals.yaml"))
}
