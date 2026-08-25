# Mira PDF → CSV

**[tmhastings.github.io/mira-pdf-to-csv](https://tmhastings.github.io/mira-pdf-to-csv/)**

Turn a Mira report PDF into a spreadsheet of your FSH, LH, E3G and PDG readings.
Drop the PDF on the page, download the CSV. Nothing to install.

> Unofficial and independent. Not affiliated with, endorsed by, or supported by Quanovate
> or Mira. It reads a PDF you already have; it does not connect to any Mira service.
>
> Not a medical device and not medical advice. Check anything that matters against the
> original report and talk to your clinician.

## Your report never leaves your device

The PDF is read by JavaScript running in your browser. There is no server to send it to,
no upload, no analytics and no cookies — the site is static files on GitHub Pages.
[pdf.js](https://github.com/mozilla/pdf.js) is served from this site rather than a CDN, so
the page makes **no third-party requests at all**. Load it once and it keeps working with
the network switched off.

CI enforces this: if an off-origin URL or a network API ever appears in the site code, the
build fails.

## Output

| Column | Contents |
|---|---|
| `Date` | ISO date, e.g. `2026-01-17` |
| `Time` | Time the test was taken, e.g. `9:15 AM` |
| `FSH` | mIU/ml |
| `LH` | mIU/ml |
| `E3G` | ng/ml |
| `PDG` | µg/ml |
| `Flags` | Out-of-range markers, e.g. `LH<1.0; PdG>30.0` |

Rows are sorted oldest to newest. One row per test; a day with two tests produces two rows.

### About `Flags`

The analyzer reports some results as out of range — `LH < 1.0`, `PdG > 30.0`. Dropping the
`<` / `>` would misstate the data, and keeping it in the value cell would turn the whole
column into text and break charting. So the numeric column holds the limit value and the
`Flags` column records that it was a limit. Nothing is lost, and the numbers still chart.

## Where the data comes from

Only the **Data recorded** tables at the back of the report. The hormone charts earlier in
the report repeat values without units or timestamps and are not read — feed the page a PDF
containing only chart pages and it refuses rather than guessing.

## Accuracy

Checked against a real report cell by cell using Poppler `pdftotext` as an independent
reference: 113 tests, 452 readings, zero mismatches across all seven columns. That count
also matches the report's own statement that it contains 113 testing data points. A second
implementation built on Apple's PDFKit produced a byte-identical CSV, so three independent
PDF engines agree on the same output.

Two things this parser has to get right, both learned the hard way:

**Rows are rebuilt from position, not reading order.** The date cell and the first hormone
share a printed row but sit far apart horizontally, and PDF text extractors disagree about
how to order that — some return every hormone label as one block and every value as
another, so `LH` and `13.8 mlU/ml 9:27 AM` end up nowhere near each other. Pairing them by
reading order looks fine until it isn't. Each row is reassembled by grouping text by
vertical overlap and sorting by x.

**The unit tolerates internal whitespace.** The micro sign in `μg/ml` is set in a different
font from the rest of the unit, so some extractors emit it as its own text run and the
rebuilt row reads `PdG 28.9 μ g/ml`. An earlier pattern required them to be adjacent and
dropped **every PdG reading** — 339 of 452 — while still producing a clean-looking CSV with
one column quietly empty. That is the failure mode this project guards hardest against.

### Tests

`.github/workflows/check.yml` runs on every push:

- generates a synthetic report with `tools/make-fixture.py` — invented values, but it
  reproduces the split micro sign, the out-of-range markers, the split date column and a
  decoy chart page — and asserts the resulting CSV exactly, **including the reading count**,
  so a silently dropped hormone fails the build instead of shipping;
- refuses a corrupt PDF rather than returning empty results;
- checks the vendored pdf.js matches the version the test runs against;
- fails if any off-origin URL or network API appears in the site code.

Run them yourself:

```
python3 tools/make-fixture.py /tmp/fixture.pdf
npm install --no-save pdfjs-dist@5.4.149
node tools/test-parser.mjs /tmp/fixture.pdf
```

## Layout

- `docs/mira-parser.js` — PDF reading, parsing and CSV generation. No UI, no dependencies
  beyond pdf.js; this is the part worth reviewing if you care about correctness.
- `docs/app.js`, `docs/index.html`, `docs/styles.css` — the page.
- `docs/vendor/` — [pdf.js](https://github.com/mozilla/pdf.js) (Apache-2.0), vendored so
  the page makes no third-party requests and works offline.
- `tools/` — fixture generator and parser tests.

Editing `docs/` and pushing to `main` republishes the site; GitHub Pages serves from that
folder. There is no build step.

## License

MIT. See [LICENSE](LICENSE). Includes pdf.js, which is Apache-2.0 — see
[`docs/vendor/pdfjs-LICENSE`](docs/vendor/pdfjs-LICENSE).
