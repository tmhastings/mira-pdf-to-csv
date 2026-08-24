# Mira PDF → CSV

A small macOS app that pulls hormone readings out of a Mira report PDF and writes them to a CSV.

> Unofficial and independent. Not affiliated with, endorsed by, or supported by Quanovate
> or Mira. It reads a PDF you already have; it does not connect to any Mira service.
>
> Not a medical device and not medical advice. Check anything that matters against the
> original report and talk to your clinician.

## Get it

### Download a build (no Xcode needed)

Every push is built by GitHub Actions. Grab the newest one from
[**Releases**](../../releases), or from the
[Actions tab](../../actions) if you want a build from a specific commit.

**macOS will block it on first launch, and this is expected.** The app *is* signed, but
signed locally rather than notarized by Apple — notarization requires a paid Apple
Developer account. Double-clicking a downloaded copy fails silently until you clear the
quarantine flag macOS attaches to anything downloaded:

1. Unzip `Mira-PDF-to-CSV.zip`.
2. Drag **Mira PDF to CSV.app** into your Applications folder.
3. Run this in Terminal, once:

```
xattr -dr com.apple.quarantine "/Applications/Mira PDF to CSV.app"
```

After that it opens normally, forever. If you skip step 3 the app will not start, and
macOS may claim it is damaged — it isn't, it's just unnotarized.

### Or build it yourself

Open `Mira PDF to CSV.xcodeproj` in Xcode and press **⌘R**. Signing is set to
*Sign to Run Locally*, so it needs **no Apple ID and no developer account**. An app you
build yourself is never quarantined, so it just runs.

Requires Xcode 15 or later and macOS 13 or later. There are no package dependencies —
the app uses only PDFKit, AppKit and SwiftUI.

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

## Privacy

The app is sandboxed and has **no network entitlement**, so it is not merely promising not
to phone home — macOS will not let it. It can read the file you open or drop and write the
file you save, and nothing else. No analytics, no telemetry, no network of any kind.

CI checks this on every build: if the app ever stops being sandboxed or starts requesting
network access, the build fails.

## License

MIT. See [LICENSE](LICENSE).
