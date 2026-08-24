# Mira PDF → CSV

A small macOS app that pulls hormone readings out of a Mira report PDF and writes them to a CSV.

> Unofficial and independent. Not affiliated with, endorsed by, or supported by Quanovate
> or Mira. It reads a PDF you already have; it does not connect to any Mira service.
>
> Not a medical device and not medical advice. Check anything that matters against the
> original report and talk to your clinician.

## Use it in your browser — nothing to install

**https://tmhastings.github.io/mira-pdf-to-csv/**

Drop your PDF on the page and download the CSV. It works in any modern browser on any
computer, Mac or not, and there is nothing to download, sign or unblock.

Your report never leaves your device. The PDF is read by JavaScript in your browser —
there is no server, no upload and no analytics, and pdf.js is served from this site
rather than a CDN, so the page makes no third-party requests at all. Load it once and it
keeps working with the network switched off.

The browser version and the Mac app share the same extraction logic and were checked
against each other: on the sample report they produce byte-for-byte identical CSVs
(matching SHA-256).

## Or get the Mac app

### Download a build (no Xcode needed)

Every push is built by GitHub Actions. Grab the newest one from
[**Releases**](../../releases), or from the
[Actions tab](../../actions) if you want a build from a specific commit.

**macOS will block it on first launch, and this is expected.** The app *is* signed, but
signed locally rather than notarized by Apple — notarization requires a paid Apple
Developer account. macOS attaches a quarantine flag to anything downloaded, and refuses to
run unnotarized apps that carry it.

Clear the flag **on the zip, before you open the app**:

1. Download `Mira-PDF-to-CSV.zip` from the release.
2. Run this in Terminal, once:

   ```
   xattr -d com.apple.quarantine ~/Downloads/Mira-PDF-to-CSV.zip
   ```

3. Double-click the zip to unpack it, then drag **Mira PDF to CSV.app** to Applications.

It now opens normally, and you never have to do this again.

**Order matters.** Do this on the zip, not on the app, and do it before the first launch
attempt. Once macOS has blocked the app it marks the bundle as protected, and `xattr` on
the app itself then fails with *Operation not permitted*. If you have already hit that:
delete the unpacked app, run the command above on the zip, and unpack it again.

If you would rather not touch Terminal, try opening the app, then go to **System Settings →
Privacy & Security** and look for an **Open Anyway** button near the bottom. That path is
Apple's, not something this project controls, and it does not always appear for locally
signed apps — the Terminal command above is the one that reliably works.

### Or build it yourself

Open `Mira PDF to CSV.xcodeproj` in Xcode and press **⌘R**. Signing is set to
*Sign to Run Locally*, so it needs **no Apple ID and no developer account**. An app you
build yourself is never quarantined, so it just runs.

Requires Xcode 15 or later and macOS 13 or later. There are no package dependencies —
the app uses only PDFKit, AppKit and SwiftUI.

This is the easiest route if you have Xcode: an app you build yourself is never
quarantined, so none of the above applies.

## Use it

Drop a Mira report PDF on the window (or click *Choose PDF…*), check the summary, then
click **Save CSV…** and pick where it goes.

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
the report repeat values without units or timestamps and are not read — if you feed the app
a PDF containing only chart pages, it refuses rather than guessing.

## Accuracy

The parser was checked against the sample report cell by cell using a completely separate
PDF engine (Poppler `pdftotext`) as an independent reference: 113 tests, 452 readings,
zero mismatches across all seven columns. That count also matches the report's own
statement that it contains 113 testing data points.

One implementation note worth keeping: PDFKit's `page.string` returns the hormone labels as
one block and their values as another, so `LH` and `13.8 mlU/ml 9:27 AM` are many lines
apart and cannot be paired by reading order. The app rebuilds each printed row from the
on-page rectangle of every text token instead. `characterBounds(at:)` looks like the
obvious tool for this and is deliberately not used — on this report it returns rectangles
that do not line up with `page.string`, which silently scrambles the text.

## Layout

- `Sources/MiraParser.swift` — PDF reading, parsing and CSV generation. No UI, no
  dependencies; this is the part worth reviewing if you care about correctness.
- `Sources/MiraExtractApp.swift` — the window, drop zone and save panel.
- `Sources/MiraExtract.entitlements` — sandbox, minus network.
- `.github/workflows/build.yml` — builds, verifies and publishes each release.
- `docs/` — the browser version, served by GitHub Pages. `docs/mira-parser.js` is a
  direct port of `MiraParser.swift` and must stay behaviourally identical to it.
- `docs/vendor/` — [pdf.js](https://github.com/mozilla/pdf.js) (Apache-2.0), vendored so
  the page makes no third-party requests and works offline.

## Privacy

The app is sandboxed and has **no network entitlement**, so it is not merely promising not
to phone home — macOS will not let it. It can read the file you open or drop and write the
file you save, and nothing else. No analytics, no telemetry, no network of any kind.

CI checks this on every build: if the app ever stops being sandboxed or starts requesting
network access, the build fails.

## License

MIT. See [LICENSE](LICENSE).
