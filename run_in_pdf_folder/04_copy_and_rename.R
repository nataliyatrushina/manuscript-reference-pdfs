# ---------------------------------------------------------------
# Copy the PDFs listed in to_copy.csv into ./renamed/ under
# readable names.
#
# Copy to_copy.csv (written by R/02_match.R) into the folder of PDFs and
# run from there:
#   Rscript <project>/run_in_pdf_folder/04_copy_and_rename.R
#
# The originals are only ever read, and nothing is overwritten.
#
# Needs: base R only
# ---------------------------------------------------------------

list_file <- "to_copy.csv"
out_dir   <- "renamed"

if (!file.exists(list_file))
  stop("No ", list_file, " found in ", getwd(), call. = FALSE)

to_copy <- utils::read.csv(list_file, colClasses = "character", encoding = "UTF-8")
if (!all(c("file", "new_name") %in% names(to_copy)))
  stop(list_file, " needs the columns 'file' and 'new_name'.", call. = FALSE)

# The list holds bare filenames, so look each one up in the folder tree,
# leaving out earlier copies.
paths <- list.files(".", pattern = "\\.pdf$", recursive = TRUE, ignore.case = TRUE)
paths <- paths[!startsWith(paths, paste0(out_dir, "/"))]
from  <- paths[match(to_copy$file, basename(paths))]

# First free name in out_dir: Name.pdf, Name_2.pdf, Name_3.pdf, ...
free_path <- function(new_name) {
  dest <- file.path(out_dir, new_name)
  k <- 2L
  while (file.exists(dest)) {
    dest <- file.path(out_dir, sub("(\\.pdf)$", paste0("_", k, "\\1"), new_name,
                                   ignore.case = TRUE))
    k <- k + 1L
  }
  dest
}

dir.create(out_dir, showWarnings = FALSE)

copied <- rep(FALSE, nrow(to_copy))
for (i in which(!is.na(from)))
  copied[i] <- file.copy(from[i], free_path(to_copy$new_name[i]), overwrite = FALSE)

message(sprintf("%d files listed, %d copied into %s/, %d not found, %d failed.",
                nrow(to_copy), sum(copied), out_dir, sum(is.na(from)),
                sum(!is.na(from) & !copied)))
if (any(is.na(from)))
  message("Not found:\n", paste0("  ", to_copy$file[is.na(from)], collapse = "\n"))
if (any(!is.na(from) & !copied))
  message("Could not be copied:\n",
          paste0("  ", to_copy$file[!is.na(from) & !copied], collapse = "\n"))
