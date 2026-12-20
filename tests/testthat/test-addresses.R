testthat::test_that("postal addresses come from the portals' listings without contact details", {
  assignments <- public_assignments(read_assignments(build_frames()))
  addresses <- pio_addresses(assignments)
  testthat::expect_equal(addresses$application_id, assignments$application_id)
  found <- c(tapply(nzchar(addresses$pio_address), assignments$state_code, sum))
  testthat::expect_equal(unname(found[c("DL", "KA", "MH", "TG")]), c(0L, 180L, 0L, 0L))
  testthat::expect_gt(found[["TN"]], 900L)
  testthat::expect_false(contains_contact_details(addresses$pio_address))
  testthat::expect_true(all(nzchar(addresses$address_source) == nzchar(addresses$pio_address)))
  testthat::expect_setequal(names(state_portals()), unique(assignments$state))
})

testthat::test_that("contact details are removed from an address", {
  testthat::expect_equal(
    strip_contact_details("Collectorate, Salem 636001, 9876543210, pio@example.org"),
    "Collectorate, Salem 636001"
  )
})
