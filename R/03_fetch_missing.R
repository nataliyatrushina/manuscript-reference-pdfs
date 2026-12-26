# ---------------------------------------------------------------
# Get the missing papers: download free copies through Unpaywall,
# then open the PubMed pages of the others in the browser.
#
# Run from the top folder of the repository, after 02_match.R:
#   Rscript R/03_fetch_missing.R
# Afterwards run 02_match.R again to count the new PDFs.
#
# Input : out/manifest.csv, environment variable UNPAYWALL_EMAIL
# Output: PDFs in manual_pdfs/, updated statuses in out/manifest.csv
#
# Needs: install.packages(c("httr2", "jsonlite"))
# ---------------------------------------------------------------

for (p in c("httr2", "jsonlite"))
  if (!requireNamespace(p, quietly = TRUE))
    stop("Package '", p, "' is needed: install.packages(\"", p, "\")", call. = FALSE)

# --- settings ----------------------------------------------------
manifest_file <- "out/manifest.csv"
manual_dir    <- "manual_pdfs"
api           <- "https://api.unpaywall.org/v2/"
batch         <- 5                       # browser tabs opened per round
user_agent    <- paste("Mozilla/5.0 (Windows NT 10.0; Win64; x64)",
                       "AppleWebKit/537.36 (KHTML, like Gecko)",
                       "Chrome/131.0.0.0 Safari/537.36")

# --- 1. inputs ---------------------------------------------------
if (!file.exists(manifest_file))
  stop(manifest_file, " not found; run R/02_match.R first.", call. = FALSE)
manifest <- utils::read.csv(manifest_file, colClasses = "character", encoding = "UTF-8")
if (anyNA(manifest$new_name))
  stop(manifest_file, " is out of date; run R/02_match.R again.", call. = FALSE)

email <- Sys.getenv("UNPAYWALL_EMAIL")
if (!nzchar(email))
  stop("Unpaywall needs an email address. Set it first, then run this again:\n",
       "  PowerShell:  $env:UNPAYWALL_EMAIL = \"you@example.org\"\n",
       "  macOS:       export UNPAYWALL_EMAIL=you@example.org", call. = FALSE)

dir.create(manual_dir, showWarnings = FALSE)

# --- 2. helpers --------------------------------------------------
# Ask Unpaywall for a free PDF. Gives its status and, if there is one, the URL.
find_oa <- function(doi) {
  resp <- try(
    httr2::request(api) |>
      httr2::req_url_path_append(doi) |>
      httr2::req_url_query(email = email) |>
      httr2::req_timeout(30) |>
      httr2::req_error(is_error = function(r) FALSE) |>
      httr2::req_perform(),
    silent = TRUE
  )
  if (inherits(resp, "try-error")) return(list(status = "missing", url = NULL))
  if (httr2::resp_status(resp) == 404L) return(list(status = "not_found", url = NULL))
  # Any other failure, such as a rejected email, leaves the paper to be retried.
  if (httr2::resp_status(resp) != 200L) return(list(status = "missing", url = NULL))
  url <- httr2::resp_body_json(resp)$best_oa_location$url_for_pdf
  list(status = if (is.null(url)) "no_oa_copy" else "paywalled", url = url)
}

# Download with a browser user agent; keep the file only if it is a real PDF.
fetch_pdf <- function(url, path) {
  resp <- try(
    httr2::request(url) |>
      httr2::req_headers(`User-Agent` = user_agent, Accept = "application/pdf,*/*",
                         `Accept-Language` = "en-GB,en;q=0.9") |>
      httr2::req_options(followlocation = TRUE) |>
      httr2::req_timeout(60) |>
      httr2::req_retry(max_tries = 3, backoff = function(i) 2^i) |>
      httr2::req_error(is_error = function(r) FALSE) |>
      httr2::req_perform(),
    silent = TRUE
  )
  if (inherits(resp, "try-error") || httr2::resp_status(resp) != 200L ||
      !httr2::resp_has_body(resp)) return(FALSE)
  body <- httr2::resp_body_raw(resp)
  if (length(body) <= 10000 || !identical(body[1:4], charToRaw("%PDF"))) return(FALSE)
  writeBin(body, path)
  TRUE
}

# --- 3. try Unpaywall --------------------------------------------
todo <- which(manifest$status == "missing" & !is.na(manifest$doi))
message(length(todo), " missing papers to look up in Unpaywall.")

for (n in seq_along(todo)) {
  i    <- todo[n]
  path <- file.path(manual_dir, manifest$new_name[i])
  if (file.exists(path)) {                # never overwrite
    manifest$status[i] <- "downloaded"
  } else {
    oa <- find_oa(manifest$doi[i])
    manifest$status[i] <- oa$status
    if (!is.null(oa$url) && fetch_pdf(oa$url, path)) manifest$status[i] <- "downloaded"
    Sys.sleep(0.5)                        # be polite to the API
  }
  message(sprintf("[%d/%d] %s %s: %s", n, length(todo), manifest$author[i],
                  manifest$year[i],
                  switch(manifest$status[i], downloaded = "downloaded",
                         no_oa_copy = "no free copy", paywalled = "download refused",
                         not_found = "not known to Unpaywall", "Unpaywall did not answer")))
}
utils::write.csv(manifest, manifest_file, row.names = FALSE, fileEncoding = "UTF-8")

# --- 4. open the others in the browser ---------------------------
rest <- which(!manifest$status %in% c("have", "downloaded"))
no_doi <- rest[is.na(manifest$doi[rest])]
rest   <- setdiff(rest, no_doi)
if (length(no_doi))
  message("\nNo DOI, look these up yourself:\n",
          paste0("  ", manifest$author[no_doi], " ", manifest$year[no_doi], "  ",
                 manifest$title[no_doi], collapse = "\n"))

# Author_Year.pdf is enough as a name unless two papers would share it.
short   <- sub("^([^_]+_[^_]+)_.*$", "\\1.pdf", manifest$new_name)
shared  <- short %in% short[duplicated(short)]
save_as <- ifelse(shared, manifest$new_name, short)

# PubMed search for one DOI, which goes straight to the paper. Its page links to
# the free PMC text, if there is one, and to the journal.
pubmed_url <- function(doi)
  paste0("https://pubmed.ncbi.nlm.nih.gov/?term=",
         utils::URLencode(paste0('"', doi, '"[doi]'), reserved = TRUE))

# Under Rscript interactive() is always FALSE, so look for a terminal instead.
can_ask <- interactive() || isatty(stdin())
input   <- if (!interactive()) file("stdin", "r")
ask <- function(text) {
  if (interactive()) return(readline(text))
  cat(text)
  answer <- readLines(input, n = 1L)
  if (length(answer)) answer else "q"
}

if (length(rest)) {
  message("\nStill to get by hand (", length(rest), "). Save each PDF in ", manual_dir,
          "/ under the name shown.\n",
          "If PubMed does not have a paper, use its doi.org link:")
  groups <- split(rest, ceiling(seq_along(rest) / batch))
  for (g in seq_along(groups)) {
    for (i in groups[[g]])
      message("  ", save_as[i], "\n      https://doi.org/", manifest$doi[i])
    if (!can_ask) next                    # nobody to ask: only list them
    answer <- ask(sprintf("Press Enter to open these %d in PubMed (q to stop): ",
                          length(groups[[g]])))
    if (tolower(trimws(answer)) == "q") break
    for (i in groups[[g]]) {
      utils::browseURL(pubmed_url(manifest$doi[i]))
      Sys.sleep(1)                        # let the browser keep up
    }
  }
}
if (!is.null(input)) close(input)

message("\nWhen the PDFs are saved, run R/02_match.R again.")
