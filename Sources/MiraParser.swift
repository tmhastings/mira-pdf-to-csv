import Foundation
import PDFKit

// MARK: - Model

/// One hormone measurement as printed in the report.
struct Reading {
    /// `<` or `>` when the analyzer reported an out-of-range value, otherwise nil.
    let bound: String?
    let value: Double
    /// The value exactly as printed, e.g. "13.8" or "> 30.0".
    let raw: String
}

/// All four hormones recorded at one date + time.
struct Sample {
    var date: DateComponents
    var dateText: String
    var time: String
    var readings: [String: Reading] = [:]
}

enum ParseError: LocalizedError {
    case cannotOpen(String)
    case noDataSection
    case noSamples

    var errorDescription: String? {
        switch self {
        case .cannotOpen(let name):
            return "Could not open \(name). It may not be a valid PDF, or it may be password protected."
        case .noDataSection:
            return "No \u{201C}Data recorded\u{201D} section found. This does not look like a Mira report PDF."
        case .noSamples:
            return "The \u{201C}Data recorded\u{201D} section was found but contained no hormone readings."
        }
    }
}

/// What the parse produced, including anything the caller should look at twice.
struct ParseResult {
    var samples: [Sample]
    var warnings: [String]
    var pagesWithData: Int
    /// Count of `LH`/`FSH`/`E3G`/`PdG` value lines seen, before grouping.
    var readingCount: Int
}

// MARK: - Positional text reconstruction

/// PDFKit's `page.string` returns the hormone labels as one block and their values as
/// another, so "LH" and "13.8 mlU/ml 9:27 AM" end up many lines apart and cannot be
/// paired by reading order. Each token's rectangle on the page is exact, though, so the
/// printed rows are rebuilt by grouping tokens that share a row and ordering them by x.
///
/// `characterBounds(at:)` is deliberately avoided here: on this report it returns
/// rectangles that do not line up with `page.string`, which silently scrambles text.
struct TextLine {
    let text: String
    let minY: Double
}

private struct Token {
    let text: String
    let rect: CGRect
}

private func tokens(of page: PDFPage) -> [Token] {
    guard let string = page.string, !string.isEmpty else { return [] }
    let ns = string as NSString

    var ranges: [NSRange] = []
    var start = 0
    for i in 0...ns.length {
        let atEnd = (i == ns.length)
        let c: unichar = atEnd ? 10 : ns.character(at: i)
        if atEnd || c == 10 || c == 13 {
            if i > start { ranges.append(NSRange(location: start, length: i - start)) }
            start = i + 1
        }
    }

    let rotation = ((page.rotation % 360) + 360) % 360
    var result: [Token] = []
    result.reserveCapacity(ranges.count)

    for range in ranges {
        guard let selection = page.selection(for: range) else { continue }
        // Prefer the selection's own text: it is what the rectangle actually covers.
        let text = selection.string ?? ns.substring(with: range)
        if text.trimmingCharacters(in: .whitespaces).isEmpty { continue }
        var rect = selection.bounds(for: page)
        guard rect.width.isFinite, rect.height.isFinite, rect.height > 0 else { continue }
        // A rotated page lays its visual rows out along x instead of y.
        if rotation == 90 || rotation == 270 {
            rect = CGRect(x: rect.minY, y: rect.minX, width: rect.height, height: rect.width)
        }
        result.append(Token(text: text, rect: rect))
    }
    return result
}

func reconstructLines(from page: PDFPage) -> [TextLine] {
    let items = tokens(of: page)
    guard !items.isEmpty else { return [] }

    // Top of the page downwards; PDF user space has y increasing upward.
    let sorted = items.sorted { a, b in
        if abs(a.rect.midY - b.rect.midY) > 0.01 { return a.rect.midY > b.rect.midY }
        return a.rect.minX < b.rect.minX
    }

    var lines: [TextLine] = []
    var row: [Token] = []
    var rowRange: (lo: CGFloat, hi: CGFloat) = (0, 0)

    func flush() {
        guard !row.isEmpty else { return }
        let ordered = row.sorted { $0.rect.minX < $1.rect.minX }
        // A single space between cells is enough; the regexes tolerate any width.
        let text = ordered.map { $0.text.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        lines.append(TextLine(text: text, minY: Double(rowRange.lo)))
        row.removeAll(keepingCapacity: true)
    }

    for token in sorted {
        if row.isEmpty {
            rowRange = (token.rect.minY, token.rect.maxY)
        } else {
            let overlap = min(rowRange.hi, token.rect.maxY) - max(rowRange.lo, token.rect.minY)
            // Cells printed on one row share most of their height even when their
            // baselines differ by a point or so.
            if overlap < token.rect.height * 0.5 {
                flush()
                rowRange = (token.rect.minY, token.rect.maxY)
            } else {
                rowRange = (min(rowRange.lo, token.rect.minY), max(rowRange.hi, token.rect.maxY))
            }
        }
        row.append(token)
    }
    flush()
    return lines
}

// MARK: - Parsing

private let hormoneKeys = ["FSH", "LH", "E3G", "PDG"]

/// Matches a printed row such as `PdG > 30.0 μg/ml 9:15 AM`.
/// The unit and the timestamp are both required, which is what keeps chart axis
/// labels (`FSH 9.6   4.6   8.6`) from being mistaken for measurements.
///
/// The unit tolerates internal whitespace because PDF text extractors split glyph
/// runs wherever the font changes. In this report the micro sign is set in a
/// different font from the rest of "μg/ml", so some extractors emit it as its own
/// run and the rebuilt row reads "PdG 28.9 μ g/ml 9:27 AM".
private let readingPattern = try! NSRegularExpression(
    pattern: #"\b(LH|FSH|E3G|PdG|PDG|PDg|Pdg)\s*(<|>)?\s*([0-9]+(?:\.[0-9]+)?)\s*(?:m\s*[IlL]?\s*U|[nμuµ]?\s*g)\s*/\s*m\s*[lL]\s*([0-9]{1,2}:[0-9]{2})\s*([AP]M)"#,
    options: [.caseInsensitive]
)

/// Matches the date cell, e.g. `Jan 8, 2026`.
private let datePattern = try! NSRegularExpression(
    pattern: #"\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*\.?\s+([0-9]{1,2}),\s*([0-9]{4})\b"#,
    options: [.caseInsensitive]
)

private let monthNumbers: [String: Int] = [
    "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
    "jul": 7, "aug": 8, "sep": 9, "sept": 9, "oct": 10, "nov": 11, "dec": 12
]

private func group(_ match: NSTextCheckingResult, _ i: Int, in s: String) -> String? {
    guard let r = Range(match.range(at: i), in: s) else { return nil }
    return String(s[r])
}

func parseMiraPDF(at url: URL) throws -> ParseResult {
    guard let document = PDFDocument(url: url) else {
        throw ParseError.cannotOpen(url.lastPathComponent)
    }
    if document.isLocked {
        throw ParseError.cannotOpen(url.lastPathComponent)
    }

    var warnings: [String] = []
    var sawDataSection = false
    var pagesWithData = 0
    var readingCount = 0

    // Keyed by "date|time" so a day with two tests stays two rows.
    var order: [String] = []
    var samples: [String: Sample] = [:]

    for pageIndex in 0..<document.pageCount {
        guard let page = document.page(at: pageIndex) else { continue }
        guard let pageText = page.string else { continue }

        // Only the "Data recorded" tables are authoritative. The hormone charts
        // earlier in the report repeat values without units or timestamps and are
        // not a reliable source.
        guard pageText.localizedCaseInsensitiveContains("Data recorded") else { continue }
        sawDataSection = true

        let lines = reconstructLines(from: page)
        var inSection = false
        var currentDate: (text: String, comps: DateComponents)?
        var readingsOnPage = 0

        for line in lines {
            let text = line.text
            let trimmed = text.trimmingCharacters(in: .whitespaces)

            if trimmed.range(of: "Data recorded", options: .caseInsensitive) != nil {
                inSection = true
                currentDate = nil
                continue
            }
            if trimmed.uppercased().hasPrefix("DISCLAIMER") {
                inSection = false
                continue
            }
            guard inSection else { continue }

            let ns = NSRange(text.startIndex..., in: text)

            // The date cell shares a printed row with the first hormone, so read the
            // date first and then any readings on the same line.
            if let m = datePattern.firstMatch(in: text, range: ns),
               let mon = group(m, 1, in: text)?.lowercased(),
               let day = group(m, 2, in: text).flatMap({ Int($0) }),
               let year = group(m, 3, in: text).flatMap({ Int($0) }),
               let month = monthNumbers[mon] {
                var c = DateComponents()
                c.year = year; c.month = month; c.day = day
                let label = String(text[Range(m.range, in: text)!])
                currentDate = (label, c)
            }

            for m in readingPattern.matches(in: text, range: ns) {
                guard let hormoneRaw = group(m, 1, in: text),
                      let valueText = group(m, 3, in: text),
                      let value = Double(valueText),
                      let clock = group(m, 4, in: text),
                      let meridiem = group(m, 5, in: text) else { continue }

                readingCount += 1
                readingsOnPage += 1

                guard let date = currentDate else {
                    warnings.append("Page \(pageIndex + 1): a \(hormoneRaw) reading appeared before any date and was skipped.")
                    continue
                }

                let key = hormoneRaw.uppercased() == "PDG" ? "PDG" : hormoneRaw.uppercased()
                let bound = group(m, 2, in: text)
                let time = "\(clock) \(meridiem.uppercased())"
                let raw = bound.map { "\($0) \(valueText)" } ?? valueText

                let sampleKey = "\(date.text)|\(time)"
                if samples[sampleKey] == nil {
                    samples[sampleKey] = Sample(date: date.comps, dateText: date.text, time: time)
                    order.append(sampleKey)
                }
                if let existing = samples[sampleKey]?.readings[key], existing.raw != raw {
                    warnings.append("\(date.text) \(time): two different \(key) values found (\(existing.raw) and \(raw)); kept \(existing.raw).")
                    continue
                }
                samples[sampleKey]?.readings[key] = Reading(bound: bound, value: value, raw: raw)
            }
        }

        if readingsOnPage > 0 { pagesWithData += 1 }
    }

    guard sawDataSection else { throw ParseError.noDataSection }

    var result = order.compactMap { samples[$0] }
    guard !result.isEmpty else { throw ParseError.noSamples }

    // Chronological, since the report can list cycles out of order.
    let cal = Calendar(identifier: .gregorian)
    result.sort { a, b in
        let da = cal.date(from: a.date) ?? .distantPast
        let db = cal.date(from: b.date) ?? .distantPast
        if da != db { return da < db }
        return minutes(a.time) < minutes(b.time)
    }

    for sample in result {
        let missing = hormoneKeys.filter { sample.readings[$0] == nil }
        if !missing.isEmpty {
            warnings.append("\(sample.dateText) \(sample.time): no \(missing.joined(separator: ", ")) reading in the report; left blank.")
        }
    }

    return ParseResult(samples: result, warnings: warnings,
                       pagesWithData: pagesWithData, readingCount: readingCount)
}

private func minutes(_ time: String) -> Int {
    let parts = time.split(separator: " ")
    guard let hm = parts.first?.split(separator: ":"),
          hm.count == 2, var h = Int(hm[0]), let m = Int(hm[1]) else { return 0 }
    let pm = parts.count > 1 && parts[1].uppercased() == "PM"
    if h == 12 { h = 0 }
    return (h + (pm ? 12 : 0)) * 60 + m
}

// MARK: - CSV

/// Out-of-range readings keep their numeric limit in the value column so the sheet
/// stays chartable, and the `<`/`>` is preserved in Flags so nothing is silently lost.
func makeCSV(from samples: [Sample]) -> String {
    var out = "Date,Time,FSH,LH,E3G,PDG,Flags\n"
    for s in samples {
        let iso = String(format: "%04d-%02d-%02d", s.date.year ?? 0, s.date.month ?? 0, s.date.day ?? 0)
        var cells = [iso, s.time]
        var flags: [String] = []
        for key in hormoneKeys {
            if let r = s.readings[key] {
                cells.append(formatValue(r.value))
                if let b = r.bound { flags.append("\(displayName(key))\(b)\(formatValue(r.value))") }
            } else {
                cells.append("")
            }
        }
        cells.append(flags.joined(separator: "; "))
        out += cells.map(csvEscape).joined(separator: ",") + "\n"
    }
    return out
}

private func displayName(_ key: String) -> String { key == "PDG" ? "PdG" : key }

private func formatValue(_ v: Double) -> String {
    // Mira prints one decimal place; keep it rather than re-rounding.
    return String(format: "%.1f", v)
}

private func csvEscape(_ field: String) -> String {
    if field.contains(",") || field.contains("\"") || field.contains("\n") {
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
    return field
}
