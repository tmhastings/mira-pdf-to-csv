# Mira PDF → CSV

A small macOS app that pulls hormone readings out of a Mira report PDF and writes them to a CSV.

> Unofficial and independent. Not affiliated with, endorsed by, or supported by Quanovate
> or Mira. It reads a PDF you already have; it does not connect to any Mira service.
>
> Not a medical device and not medical advice. Check anything that matters against the
> original report and talk to your clinician.

## Build it

The compiled app is not checked in. Build it once:

```
./build.sh
```

That produces `Mira PDF to CSV.app` in the repo root. You need the Xcode command line
tools (`xcode-select --install`) and macOS 13 or later. There are no other dependencies —
the app uses only PDFKit, AppKit and SwiftUI.

## Use it

Open **Mira PDF to CSV.app**, drop a Mira report PDF on the window (or click *Choose PDF…*),
check the summary, then click **Save CSV…** and pick where it goes.

First launch: macOS will say the app is from an unidentified developer, because it is
ad-hoc signed rather than notarized. Right-click the app → **Open** → **Open**. Once only.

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

- `Sources/MiraParser.swift` — PDF reading, parsing and CSV generation. No UI.
- `Sources/MiraExtractApp.swift` — the window, drop zone and save panel.

## Privacy

The app runs entirely on your Mac. It reads the PDF you give it, writes the CSV where you
tell it to, and does nothing else — no network access, no analytics, no telemetry.

## License

MIT. See [LICENSE](LICENSE).
