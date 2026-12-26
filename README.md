# Manuscript reference PDFs

Reference managers often store PDFs under machine-generated file names, for
example `00000000-1111-2222-3333-444444444444.pdf`. This makes it difficult to
collect the papers cited in a particular manuscript.

These R scripts identify each PDF by its DOI or title and match it to the
manuscript's reference list. They also help to retrieve missing papers. The
matched PDFs are copied under uniform names of the form `Author_Year_DOI.pdf`,
for example `Smith_2020_10-5555-12345678.pdf`.

The original files are not modified.

## Settings

Install [Git](https://git-scm.com/downloads) and [R](https://cran.r-project.org).

Clone this repository into the folder of your manuscript. Use a separate clone
for each manuscript.

```sh
git clone https://github.com/nataliyatrushina/manuscript-reference-pdfs.git
```

Run this once in R:

```r
install.packages(c("pdftools", "stringdist", "httr2", "jsonlite"))
```

Open PowerShell from the Start menu. Fill in the words in capitals and paste the
block. Do this each time you open a new PowerShell window. On a Mac, see
[macOS](#macos).

```powershell
$repo    = "PATH-TO-THIS-PROJECT"
$pdfs    = "PATH-TO-YOUR-PDFS"
$rscript = "C:\Program Files\R\R-X.Y.Z\bin\Rscript.exe"
$env:UNPAYWALL_EMAIL = "YOUR-EMAIL"
```

- `PATH-TO-THIS-PROJECT`: open this project in File Explorer, click the address
  bar and copy the path.
- `PATH-TO-YOUR-PDFS`: the same for your folder of PDFs. For Mendeley, use
  `$env:APPDATA\Mendeley Reference Manager\userfiles` exactly as written.
- `R-X.Y.Z`: open `C:\Program Files\R` and use the folder name you see there.
- `YOUR-EMAIL`: your email address. Unpaywall, which finds free copies of
  papers, asks for it.

## Use

### 1. Scan your PDFs

```powershell
cd $pdfs
& $rscript "$repo\run_in_pdf_folder\01_scan_pdfs.R"
Copy-Item pdf_index.csv "$repo\cache\"
```

### 2. Match them to your manuscript

Export the manuscript's references as a `.ris` file and put it in `refs/`. It
must be the only `.ris` file there.

```powershell
cd $repo
& $rscript R\02_match.R
```

This lists the missing papers and the file name to use for each. The table
`out/manifest.csv` shows which PDF was matched to which reference.

### 3. Get the missing papers

```powershell
cd $repo
& $rscript R\03_fetch_missing.R
```

Free copies are downloaded for you. Press Enter to open the others in PubMed,
and save each PDF in `manual_pdfs/` under the name shown.

If you already have a paper that is listed as missing, put a copy in
`manual_pdfs/` under the name shown in the list. Use exactly this name, even if
the PDF itself gives a different year.

Then run step 2 again.

### 4. Copy and rename

```powershell
cd $pdfs
Copy-Item "$repo\out\to_copy.csv" .
& $rscript "$repo\run_in_pdf_folder\04_copy_and_rename.R"
Move-Item renamed "$repo\out\"
Copy-Item "$repo\manual_pdfs\*.pdf" "$repo\out\renamed\"
Remove-Item to_copy.csv
```

The renamed PDFs are in `out/renamed/`. Delete that folder before you repeat this
step.

## macOS

Fill in the words in capitals. The steps are the same as above.

```sh
repo="PATH-TO-THIS-PROJECT"
pdfs="PATH-TO-YOUR-PDFS"
export UNPAYWALL_EMAIL="YOUR-EMAIL"
```

- `PATH-TO-THIS-PROJECT` and `PATH-TO-YOUR-PDFS`: right-click the folder in
  Finder, hold Option and choose Copy as Pathname. For Mendeley, use
  `$HOME/Library/Application Support/Mendeley Reference Manager/userfiles`
  exactly as written.

```sh
# 1. Scan your PDFs
cd "$pdfs"
Rscript "$repo/run_in_pdf_folder/01_scan_pdfs.R"
cp pdf_index.csv "$repo/cache/"
```

```sh
# 2. Match them to your manuscript
cd "$repo"
Rscript R/02_match.R
```

```sh
# 3. Get the missing papers, then run step 2 again
cd "$repo"
Rscript R/03_fetch_missing.R
```

```sh
# 4. Copy and rename
cd "$pdfs"
cp "$repo/out/to_copy.csv" .
Rscript "$repo/run_in_pdf_folder/04_copy_and_rename.R"
mv renamed "$repo/out/"
cp "$repo/manual_pdfs/"*.pdf "$repo/out/renamed/"
rm to_copy.csv
```

## Licence

MIT, see [LICENSE](LICENSE).
