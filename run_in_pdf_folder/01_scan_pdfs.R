# ---------------------------------------------------------------
# Index the PDFs in the folder this script is run from.
#
# Run from the folder of PDFs:
#   Rscript <project>/run_in_pdf_folder/01_scan_pdfs.R
#
# Output: pdf_index.csv, in the same folder. On later runs only
# new or changed files are read again. The PDFs are only ever read.
#
# Needs: install.packages("pdftools")
# ---------------------------------------------------------------

if (!requireNamespace("pdftools", quietly = TRUE))
  stop("Package 'pdftools' is needed: install.packages(\"pdftools\")", call. = FALSE)

index_file <- "pdf_index.csv"

# --- helpers -----------------------------------------------------

# Remove trailing punctuation, and a trailing ) only when it closes
# nothing inside the DOI: 10.5555/s0000-0000(00)00000-0 stays whole.
trim_doi <- function(doi) {
  count <- function(ch) nchar(gsub(paste0("[^", ch, "]"), "", doi))
  repeat {
    before <- doi
    doi <- sub("[.,;]+$", "", doi)
    if (endsWith(doi, ")") && count(")") > count("(")) doi <- sub("\\)$", "", doi)
    if (identical(doi, before)) return(doi)
  }
}

# First DOI in the text, lowercased, or NA.
find_doi <- function(text) {
  hit <- regmatches(text, regexpr("10\\.\\d{4,9}/[^[:space:]\"'<>,;]+",
                                  text, perl = TRUE))
  if (length(hit) == 0L) return(NA_character_)
  trim_doi(tolower(hit))
}

# Opening text reduced to lower-case letters, digits and single spaces.
guess_title <- function(text) {
  text <- gsub("[^a-z0-9]+", " ", tolower(text), perl = TRUE)
  substr(trimws(text), 1L, 1000L)
}

# Text of the first two pages. pdf_text() always reads a whole document, so
# those pages are first copied to a temporary file outside this folder.
first_pages <- function(path) {
  short <- tempfile(fileext = ".pdf")
  on.exit(unlink(short))
  n <- min(2L, pdftools::pdf_length(path))
  pdftools::pdf_subset(path, pages = seq_len(n), output = short)
  pdftools::pdf_text(short)
}

# DOI and title guess for one PDF; both NA if it cannot be read.
read_pdf <- function(path) {
  pages <- try(first_pages(path), silent = TRUE)
  # Some files, such as protected ones, cannot be split: read those whole.
  if (inherits(pages, "try-error"))
    pages <- try(pdftools::pdf_text(path), silent = TRUE)
  if (inherits(pages, "try-error") || length(pages) == 0L)
    return(list(doi = NA_character_, title_guess = NA_character_))
  list(doi         = find_doi(paste(utils::head(pages, 2L), collapse = " ")),
       title_guess = guess_title(pages[1L]))
}

# --- 1. list the files -------------------------------------------
paths <- list.files(".", pattern = "\\.pdf$", recursive = TRUE, ignore.case = TRUE)
# renamed/ holds the copies made by 04_copy_and_rename.R, not original files.
paths <- paths[!startsWith(paths, "renamed/")]
if (length(paths) == 0L)
  stop("No PDF files found in ", getwd(), call. = FALSE)

info  <- file.info(paths, extra_cols = FALSE)
index <- data.frame(file        = basename(paths),
                    size_bytes  = info$size,
                    mtime       = format(info$mtime, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                    doi         = NA_character_,
                    title_guess = NA_character_,
                    stringsAsFactors = FALSE)

# --- 2. reuse rows for unchanged files ---------------------------
file_key <- function(d) paste(d$file, d$size_bytes, d$mtime, sep = "|")

cached <- rep(FALSE, nrow(index))
if (file.exists(index_file)) {
  old <- utils::read.csv(index_file, encoding = "UTF-8",
                         colClasses = c("character", "numeric", "character",
                                        "character", "character"))
  row    <- match(file_key(index), file_key(old))
  cached <- !is.na(row)
  index[cached, c("doi", "title_guess")] <- old[row[cached], c("doi", "title_guess")]
}

# --- 3. read the rest --------------------------------------------
to_read <- which(!cached)
message(sprintf("%d PDFs found: %d to read, %d unchanged.",
                nrow(index), length(to_read), sum(cached)))

if (length(to_read)) {
  bar <- utils::txtProgressBar(max = length(to_read), style = 3)
  for (n in seq_along(to_read)) {
    i     <- to_read[n]
    found <- read_pdf(paths[i])
    index$doi[i]         <- found$doi
    index$title_guess[i] <- found$title_guess
    utils::setTxtProgressBar(bar, n)
  }
  close(bar)
}

utils::write.csv(index, index_file, row.names = FALSE, fileEncoding = "UTF-8")

message(sprintf("%d files seen, %d re-read, %d cached, %d DOIs found.",
                nrow(index), sum(!cached), sum(cached), sum(!is.na(index$doi))))
