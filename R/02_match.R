# ---------------------------------------------------------------
# Match the indexed PDFs to one manuscript's references.
#
# Run from the top folder of the repository:
#   Rscript R/02_match.R               # the only .ris in refs/
#   Rscript R/02_match.R paper.ris     # when refs/ holds several
#
# Input : cache/pdf_index.csv, refs/<paper>.ris,
#         manual_pdfs/ (optional: PDFs added by hand, named Author_Year...pdf)
# Output: out/manifest.csv, out/to_copy.csv
#
# Needs: install.packages("stringdist")
# ---------------------------------------------------------------

if (!requireNamespace("stringdist", quietly = TRUE))
  stop("Package 'stringdist' is needed: install.packages(\"stringdist\")", call. = FALSE)

# --- settings ----------------------------------------------------
index_file  <- "cache/pdf_index.csv"
manual_dir  <- "manual_pdfs"
min_score   <- 0.85                       # title-similarity floor (0-1)
min_title   <- 20                         # shorter titles are too generic to match on

# --- 1. inputs ---------------------------------------------------
if (!file.exists(index_file))
  stop(index_file, " not found; see step 1 in README.md.", call. = FALSE)

args <- commandArgs(trailingOnly = TRUE)
ris_files <- if (length(args)) file.path("refs", basename(args[1L])) else
  list.files("refs", pattern = "\\.ris$", full.names = TRUE, ignore.case = TRUE)
if (length(ris_files) != 1L)
  stop("Expected one .ris file in refs/, found ", length(ris_files),
       ". With several, give the filename as an argument.", call. = FALSE)
if (!file.exists(ris_files)) stop(ris_files, " not found.", call. = FALSE)

index <- utils::read.csv(index_file, encoding = "UTF-8",
                         colClasses = c("character", "numeric", "character",
                                        "character", "character"))

# --- 2. reference list from the RIS ------------------------------
lines   <- readLines(ris_files, encoding = "UTF-8", warn = FALSE)
rec_end <- grep("^ER  -", lines)
if (length(rec_end) == 0L) stop("No records found in ", ris_files, call. = FALSE)
rec_beg <- c(1L, utils::head(rec_end, -1L) + 1L)

# First value of a tag within one record, or NA.
get_tag <- function(block, tag) {
  prefix <- paste0("^", tag, "  - ")
  hit <- grep(prefix, block, value = TRUE)
  if (length(hit) == 0L) NA_character_ else trimws(sub(prefix, "", hit[1L]))
}

refs <- do.call(rbind, lapply(seq_along(rec_beg), function(i) {
  block <- lines[rec_beg[i]:rec_end[i]]
  data.frame(author = sub(",.*$", "", get_tag(block, "AU")),
             year   = get_tag(block, "PY"),
             doi    = tolower(get_tag(block, "DO")),
             title  = get_tag(block, "TI"),
             stringsAsFactors = FALSE)
}))

# --- 3. PDFs added by hand ---------------------------------------
# Accented letters to plain ones: Müller -> Muller. Some systems
# return the accent as a separate mark ("u), so only the letters are kept.
to_ascii <- function(x) {
  vapply(strsplit(x, ""), function(ch) {
    odd <- grepl("[^ -~]", ch, perl = TRUE)
    plain <- iconv(ch[odd], "UTF-8", "ASCII//TRANSLIT", sub = "-")
    ch[odd] <- sub("^[^A-Za-z]*([A-Za-z]+)[^A-Za-z]*$", "\\1", plain)
    paste(ch, collapse = "")
  }, character(1))
}

# Author_Year_DOI.pdf, or Author_Year.pdf for a reference without a DOI.
slug <- function(x) gsub("[^A-Za-z0-9]+", "-", to_ascii(x))
pdf_name <- function(author, year, doi)
  paste0(slug(author), "_", year, ifelse(is.na(doi), "", paste0("_", slug(doi))), ".pdf")

refs$new_name <- pdf_name(refs$author, refs$year, refs$doi)

# A file counts if its name starts with Author_Year or is the full new name;
# capitals, spaces and underscores make no difference.
dir.create(manual_dir, showWarnings = FALSE)
manual <- list.files(manual_dir, pattern = "\\.pdf$", ignore.case = TRUE)
key    <- function(x) tolower(slug(sub("\\.pdf$", "", x, ignore.case = TRUE)))
# Full names first, so that a second copy never overwrites one of them.
manual <- manual[order(!key(manual) %in% key(refs$new_name))]
short  <- key(paste(refs$author, refs$year))
short[short %in% short[duplicated(short)]] <- NA   # two papers: full name needed
manual_ref <- match(key(manual), key(refs$new_name))
for (i in which(is.na(manual_ref)))
  manual_ref[i] <- which(startsWith(paste0(key(manual[i]), "-"), paste0(short, "-")) &
                           !is.na(short))[1L]
manual_ref[duplicated(manual_ref)] <- NA

if (anyNA(manual_ref))
  message("Not recognised in ", manual_dir, "/ (start the name with Author_Year, one PDF per paper;\n",
          "use the full name when two papers share author and year):\n",
          paste0("  ", manual[is.na(manual_ref)], collapse = "\n"))

# Give the recognised ones their full name.
for (i in which(!is.na(manual_ref) & manual != refs$new_name[manual_ref]))
  file.rename(file.path(manual_dir, manual[i]),
              file.path(manual_dir, refs$new_name[manual_ref[i]]))
manual_ref <- manual_ref[!is.na(manual_ref)]

# --- 4. match each file to a reference ---------------------------
# Same normalisation as title_guess in the index.
normalise <- function(x)
  trimws(gsub("[^a-z0-9]+", " ", tolower(x), perl = TRUE))

# 4a. exact DOI
ref   <- match(index$doi, refs$doi, incomparables = NA)
type  <- ifelse(is.na(ref), NA_character_, "doi")
score <- ifelse(is.na(ref), NA_real_, 1)

# 4b. title, comparing only the files and references still unmatched
pattern <- substr(normalise(refs$title), 1L, 80L)
usable  <- which(!is.na(pattern) & nchar(pattern) >= min_title &
                   !seq_along(pattern) %in% c(ref, manual_ref))
to_search <- which(is.na(ref) & !is.na(index$title_guess) & nzchar(index$title_guess))
if (length(to_search) && length(usable)) {
  message(sprintf("Searching %d PDFs for %d titles.",
                  length(to_search), length(usable)))
  # Groups of 20: much faster than one file at a time, and the bar can move.
  groups <- split(to_search, ceiling(seq_along(to_search) / 20))
  bar <- utils::txtProgressBar(max = length(groups), style = 3)
  for (g in seq_along(groups)) {
    files <- groups[[g]]
    found <- stringdist::afind(index$title_guess[files], pattern[usable], method = "lcs")
    # one row per file, one column per reference
    sims  <- 1 - sweep(found$distance, 2L, nchar(pattern[usable]), "/")
    top   <- max.col(sims, ties.method = "first")
    best_score <- sims[cbind(seq_along(files), top)]
    hit <- best_score >= min_score
    ref[files[hit]]   <- usable[top[hit]]
    type[files[hit]]  <- "title"
    score[files[hit]] <- round(best_score[hit], 2)
    utils::setTxtProgressBar(bar, g)
  }
  close(bar)
}

# 4c. one file per reference: a DOI match first, then the best title score
ranked    <- order(type, -score, na.last = NA)
best      <- ranked[!duplicated(ref[ranked])]
duplicate <- setdiff(ranked, best)

# --- 5. write the results ----------------------------------------
row      <- match(seq_len(nrow(refs)), ref[best])
file     <- index$file[best][row]
manifest <- data.frame(
  refs[c("author", "year", "doi", "title")],
  status     = ifelse(is.na(file), "missing", "have"),
  file       = file,
  new_name   = refs$new_name,
  match_type = type[best][row],
  score      = score[best][row],
  stringsAsFactors = FALSE
)

# A PDF added by hand replaces whatever the index gave.
manifest$status[manual_ref]     <- "have"
manifest$file[manual_ref]       <- refs$new_name[manual_ref]
manifest$match_type[manual_ref] <- "manual"
manifest$score[manual_ref]      <- 1

dir.create("out", showWarnings = FALSE)
utils::write.csv(manifest, "out/manifest.csv", row.names = FALSE, fileEncoding = "UTF-8")
from_index <- manifest$match_type %in% c("doi", "title")
utils::write.csv(manifest[from_index, c("file", "new_name")],
                 "out/to_copy.csv", row.names = FALSE, fileEncoding = "UTF-8")

# --- 6. report ---------------------------------------------------
# The name to save a missing paper under: Author_Year.pdf is enough unless two
# papers would share it.
save_as <- ifelse(is.na(short), refs$new_name,
                  paste0(slug(refs$author), "_", refs$year, ".pdf"))
label <- function(i) sprintf("  %s  %s", save_as[i],
                             ifelse(is.na(refs$doi[i]), "(no DOI)", refs$doi[i]))

message(sprintf("%d references: %d have (%d from %s/), %d missing.", nrow(manifest),
                sum(manifest$status == "have"), length(manual_ref), manual_dir,
                sum(manifest$status == "missing")))
if (length(duplicate))
  message("\nDuplicate files, not used:\n",
          paste0("  ", index$file[duplicate], "  (", refs$author[ref[duplicate]], " ",
                 refs$year[ref[duplicate]], ")", collapse = "\n"))
if (any(manifest$status == "missing"))
  message("\nStill missing (to add one by hand, save it in ", manual_dir,
          "/ under this name):\n",
          paste(label(which(manifest$status == "missing")), collapse = "\n"))
