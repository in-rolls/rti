# Data dictionary

`make release` generates three UTF-8 data tables and their checksums with blank strings for unavailable text. IDs are strings. Literal `NA` values in historical state sources remain literal source values; they are not interpreted as R missing values when reading the snapshots.

## Public release

`authorities.csv` has one row per office and a unique `authority_id`. Tamil Nadu retains its original `TN-<node_id>` identifiers. Other states use a hash of normalized state, office, district, and block from the frozen frame, with occurrence suffixes for repeated normalized keys. The input snapshots fix occurrence order. Use the supplied IDs for joins because [Telangana location corrections](frame.md#telangana-location-matches) follow ID creation.

| Column | Meaning |
| --- | --- |
| `authority_id` | Stable office key within the frozen frame |
| `state`, `state_code` | Full state name and TN, TG, KA, DL, or MH |
| `office_name` | Office label used to identify the authority on its portal |
| `district`, `block` | Historical location labels with the Telangana corrections described above. Unmatched Karnataka districts may be inferred from the office name |
| `portal` | Historical portal label |
| `node_id`, `tree_department`, `tier` | Tamil Nadu hierarchy; blank elsewhere |
| `dept_group` | Department grouping used for sampling |

`assignments.csv` has one row per issued application and a unique `application_id`. Its `authority_id` is a many-to-one foreign key to authorities (currently each selected office occurs once). The join must preserve every assignment. Flat state batches match the frame by exact state and office label, with no fuzzy fallback. Tamil Nadu already supplies the authority ID.

Identify a treatment group for reshuffling by **both** `batch_id` and `randomization_stratum`. In each joint batch, Delhi and Maharashtra randomized separately (7 legal letters among 22 in Delhi and 10 among 33 in Maharashtra). Karnataka and Telangana used one shuffle per batch. Tamil Nadu used department and tier within its batch. Office sampling groups alone do not identify these shuffles.

Additional assignment columns are `batch_id`, `treatment` (`plain` or `legal_salience`), `assigned_ra`, `randomization_stratum`, `template_version`, `language`, and `channel`. An assignment does not establish that a request was filed. Source metadata and original assignment columns remain available in `data/reference/analysis_inputs/`.

`checksums.csv` records the SHA-256 digest of each release CSV. `docs/source_manifest.csv` maps each imported file to its source repository, commit, original path, destination path, and SHA-256 digest. Generated release files are reproducible views; frozen files are evidence and must not be edited.

## Private intake

`data/private/intake.rds` is one R list containing `applications`, `events`, and `submissions`, saved atomically after validation. Keeping the ledger and records in one file prevents an interrupted import from saving one without the other. Run a single intake writer at a time.

Applications retain all assigned offices, including unreported and failed filings. `filing_outcome` is blank, `filed`, or `not_filed`. A successful filing requires an ISO date; a failed filing requires a controlled reason. A failure clears registration, dates, payment reference, fee, and payment mode. A subsequent successful filing clears the failure reason. Private fields include filer identity, registration, payment details, evidence URLs, and free-text notes.

Events are append-only and may repeat a type for one application. Each has an event ID, application ID, event type, date, direction, medium, document link, and recording metadata. The allowed values and human-readable labels live in `config/vocabularies.json`; form aliases live in `config/forms.yaml`.

Submissions record the form, application ID, timestamp, source-row hash, and payload hash. A previously seen source ID with a different payload requires explicit review. The submission ledger is never inferred from the latest application row.

## Filing burden

[filing_burden.csv](../data/release/filing_burden.csv) describes one recorded online request
per study state in July or August 2026. It measures what a filer saw on that route.
It cannot establish which steps were unavoidable, what the server enforced, or how long
an ordinary filing took. Do not rank states by adding these fields. Joining by
`state_code` repeats five observations across the assignments. It provides no independent
variation within a state.

| Column | Meaning |
| --- | --- |
| state_code, state | Unique study code and name from issued assignments |
| recorded_on | Recording creation date in UTC, YYYY-MM-DD |
| text_limit, text_unit | Number and unit printed next to the request box, words or characters |
| counter_limit, counter_unit | Denominator and unit on the live counter. Blank if unread or unseen |
| labels_disagree | TRUE if the number or unit differs, FALSE if both agree, blank without a counter |
| pdf_limit_mb | Displayed maximum size in MB for the supporting PDF. Upload can be optional |
| challenge | Prompt labeled captcha or security_code. Unknown if unseen |
| otp_prompt | One-time password prompt observed or unknown |
| upi_payment_screen | Unified Payments Interface option or payment screen observed or unknown. This does not establish payment method or success |

### Source and reproduction

The common source is the state portal's own request form as recorded during fieldwork.
[The public readings](../data/reference/filing_screens.csv) contain short normalized labels,
the recording name and SHA-256, and elapsed seconds from the start of the clip for each
observation. The suffix `_s` marks seconds. A blank label and time mean no reading.
A UPI time records the visible option alone. No private registration or payment data are needed.

A model screened the ten study-state clips at ten-second intervals using local Apple Vision
text recognition, then read selected labels from OCR. This is a single coding pass without
independent human review. Two Rajasthan clips were outside the study. One clip per state
was selected for legible text, attachment and payment screens, favoring the August
walkthroughs where available. The filename and hash fix the selection. Clip length includes
waiting and navigation outside the form. A missing prompt could reflect an earlier login,
a different route, or a missed frame.

Run `make release` offline to parse the readings and regenerate the CSV and checksums.
Run `make check` to compare the generated rows to the release and check coverage.
### Rebuild from a recordings folder

Public releases use the reviewed CSV and R alone. Replaying private recordings requires
macOS, Swift command line tools and Apple Vision. Download the shared Drive folder
`rti_filing_recordings` outside the repository. Use a local path, including a mounted
Drive folder. The reader never changes the sources or sends frames to an online service.

```sh
Rscript scripts/read_recordings.R "/path/to/rti_filing_recordings"
```

This verifies the SHA-256 of each selected recording, reruns OCR at the reviewed times
and stops if the readings differ. The Karnataka QuickTime file can also be named
`RTI_Karnataka` as on Drive. OCR can vary across OS versions.

For a new wave supply a CSV with just `state_code,recorded_on,recording`. Use one
row per study state, an ISO date and a neutral filename such as `DL_2027.mp4`
(letters, numbers and underscores with a lowercase .mov or .mp4 extension).
Do not copy dates from the old wave.

```sh
Rscript scripts/read_recordings.R "/path/to/new/recordings" "/path/to/wave.csv"
```

The second command samples at 2, 12, 22 seconds and so on without consulting prior
timestamps or labels. Both modes replace the two candidate CSVs in
`data/private/filing/` on success. Read the command exit status before using them.
The reader keeps the first recognized label per field, treats a changing counter numerator
as typing, and stops for conflicting limits or unreadable text and PDF limits.
It normalizes the OCR spelling “choracters” to “characters.” A UPI match alone needs
visual confirmation that the screen concerns payment. Brief prompts can be missed.

Check each candidate against the video at the reported seconds. Review unknowns and
conflicts manually. After review, replace `data/reference/filing_screens.csv`, update
the wave description and expected results in the tests, then run `make release` and
`make check`. Keep the prior wave in Git history. Never commit recordings or screenshots.

For example, at 72 seconds Delhi says “3000 words” but shows “457/3000 characters entered.”
The [Delhi citizen manual](https://rtionline.delhi.gov.in/UMcitizen_Eng.pdf#page=6)
also describes a word limit. The [Tamil Nadu FAQ](https://www.rtionline.tn.gov.in/)
describes a character limit, while the [Maharashtra guidelines](https://rtionline.maharashtra.gov.in/guidelines.php?request=)
use words. These live guides provide context only. They can change independently of
the recorded forms. Filing fees, payment surcharges, network restrictions and enforced
limits require separate evidence.
