// Extraction logic for Mira report PDFs.
//
// This is a direct port of Sources/MiraParser.swift and must stay behaviourally
// identical to it: same row reconstruction, same patterns, same CSV. Both were
// validated against the same report, cell for cell.

const HORMONE_KEYS = ["FSH", "LH", "E3G", "PDG"];

// Matches a printed row such as `PdG > 30.0 μg/ml 9:15 AM`.
// The unit and the timestamp are both required, which is what keeps chart axis
// labels (`FSH 9.6   4.6   8.6`) from being mistaken for measurements.
// The unit tolerates internal whitespace because PDF text extractors split glyph
// runs wherever the font changes. In this report the micro sign is set in a
// different font from the rest of "μg/ml", so it arrives as its own run and the
// rebuilt row reads "PdG 28.9 μ g/ml 9:27 AM".
const READING_RE =
  /\b(LH|FSH|E3G|PdG|PDG)\s*(<|>)?\s*(\d+(?:\.\d+)?)\s*(?:m\s*[IlL]?\s*U|[nμµu]?\s*g)\s*\/\s*m\s*[lL]\s*(\d{1,2}:\d{2})\s*([AP]M)/gi;

// Matches the date cell, e.g. `Jan 8, 2026`.
const DATE_RE =
  /\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec)[a-z]*\.?\s+(\d{1,2}),\s*(\d{4})\b/i;

const MONTHS = {
  jan: 1, feb: 2, mar: 3, apr: 4, may: 5, jun: 6,
  jul: 7, aug: 8, sep: 9, sept: 9, oct: 10, nov: 11, dec: 12,
};

/**
 * Rebuild the printed rows of a page from the position of each text item.
 *
 * The date cell and the first hormone share a printed row but are far apart
 * horizontally, and PDF viewers do not agree on how to order that. Grouping by
 * vertical overlap and then sorting by x reproduces what the page actually shows.
 */
function reconstructLines(textContent) {
  const items = [];
  for (const item of textContent.items) {
    if (!item.str || !item.str.trim()) continue;
    const t = item.transform;
    const x = t[4];
    const y = t[5];
    const h = Math.abs(item.height) || Math.abs(t[3]) || 1;
    const w = item.width || 0;
    if (!isFinite(x) || !isFinite(y) || !isFinite(h)) continue;
    items.push({ text: item.str, minX: x, maxX: x + w, minY: y, maxY: y + h, height: h });
  }
  if (!items.length) return [];

  // Top of the page downwards; PDF user space has y increasing upward.
  items.sort((a, b) => {
    const mid = (b.minY + b.maxY) / 2 - (a.minY + a.maxY) / 2;
    if (Math.abs(mid) > 0.01) return mid;
    return a.minX - b.minX;
  });

  const lines = [];
  let row = [];
  let lo = 0;
  let hi = 0;

  const flush = () => {
    if (!row.length) return;
    row.sort((a, b) => a.minX - b.minX);
    lines.push(row.map((i) => i.text.trim()).filter(Boolean).join(" "));
    row = [];
  };

  for (const item of items) {
    if (!row.length) {
      lo = item.minY;
      hi = item.maxY;
    } else {
      const overlap = Math.min(hi, item.maxY) - Math.max(lo, item.minY);
      // Cells printed on one row share most of their height even when their
      // baselines differ by a point or so.
      if (overlap < item.height * 0.5) {
        flush();
        lo = item.minY;
        hi = item.maxY;
      } else {
        lo = Math.min(lo, item.minY);
        hi = Math.max(hi, item.maxY);
      }
    }
    row.push(item);
  }
  flush();
  return lines;
}

function timeToMinutes(time) {
  const m = /^(\d{1,2}):(\d{2})\s*(AM|PM)$/i.exec(time.trim());
  if (!m) return 0;
  let h = parseInt(m[1], 10);
  const min = parseInt(m[2], 10);
  const pm = m[3].toUpperCase() === "PM";
  if (h === 12) h = 0;
  return (h + (pm ? 12 : 0)) * 60 + min;
}

export class ParseError extends Error {}

/**
 * @param {ArrayBuffer} data raw bytes of the PDF
 * @param {*} pdfjsLib the pdf.js module
 */
export async function parseMiraPDF(data, pdfjsLib) {
  let doc;
  try {
    doc = await pdfjsLib.getDocument({ data, isEvalSupported: false }).promise;
  } catch (e) {
    throw new ParseError(
      "Could not open that file. It may not be a valid PDF, or it may be password protected."
    );
  }

  const warnings = [];
  const order = [];
  const samples = new Map();
  let sawDataSection = false;
  let pagesWithData = 0;
  let readingCount = 0;

  for (let p = 1; p <= doc.numPages; p++) {
    const page = await doc.getPage(p);
    const content = await page.getTextContent();
    const raw = content.items.map((i) => i.str).join(" ");

    // Only the "Data recorded" tables are authoritative. The hormone charts
    // earlier in the report repeat values without units or timestamps and are
    // not a reliable source.
    if (!/Data\s*recorded/i.test(raw)) continue;
    sawDataSection = true;

    const lines = reconstructLines(content);
    let inSection = false;
    let currentDate = null;
    let readingsOnPage = 0;

    for (const line of lines) {
      const trimmed = line.trim();
      if (/Data\s*recorded/i.test(trimmed)) {
        inSection = true;
        currentDate = null;
        continue;
      }
      if (/^DISCLAIMER/i.test(trimmed)) {
        inSection = false;
        continue;
      }
      if (!inSection) continue;

      // The date cell shares a printed row with the first hormone, so read the
      // date first and then any readings on the same line.
      const dm = DATE_RE.exec(line);
      if (dm) {
        const month = MONTHS[dm[1].toLowerCase()];
        if (month) {
          currentDate = {
            text: dm[0],
            year: parseInt(dm[3], 10),
            month,
            day: parseInt(dm[2], 10),
          };
        }
      }

      READING_RE.lastIndex = 0;
      let rm;
      while ((rm = READING_RE.exec(line)) !== null) {
        readingCount++;
        readingsOnPage++;

        if (!currentDate) {
          warnings.push(
            `Page ${p}: a ${rm[1]} reading appeared before any date and was skipped.`
          );
          continue;
        }

        const key = rm[1].toUpperCase();
        const bound = rm[2] || null;
        const valueText = rm[3];
        const time = `${rm[4]} ${rm[5].toUpperCase()}`;
        const rawValue = bound ? `${bound} ${valueText}` : valueText;

        const sampleKey = `${currentDate.text}|${time}`;
        if (!samples.has(sampleKey)) {
          samples.set(sampleKey, {
            date: currentDate,
            dateText: currentDate.text,
            time,
            readings: {},
          });
          order.push(sampleKey);
        }
        const sample = samples.get(sampleKey);
        const existing = sample.readings[key];
        if (existing && existing.raw !== rawValue) {
          warnings.push(
            `${currentDate.text} ${time}: two different ${key} values found ` +
              `(${existing.raw} and ${rawValue}); kept ${existing.raw}.`
          );
          continue;
        }
        sample.readings[key] = { bound, value: parseFloat(valueText), raw: rawValue };
      }
    }

    if (readingsOnPage > 0) pagesWithData++;
  }

  if (!sawDataSection) {
    throw new ParseError(
      "No “Data recorded” section found. This does not look like a Mira report PDF."
    );
  }

  const result = order.map((k) => samples.get(k));
  if (!result.length) {
    throw new ParseError(
      "The “Data recorded” section was found but contained no hormone readings."
    );
  }

  // Chronological, since the report can list cycles out of order.
  result.sort((a, b) => {
    const da = a.date.year * 10000 + a.date.month * 100 + a.date.day;
    const db = b.date.year * 10000 + b.date.month * 100 + b.date.day;
    if (da !== db) return da - db;
    return timeToMinutes(a.time) - timeToMinutes(b.time);
  });

  for (const s of result) {
    const missing = HORMONE_KEYS.filter((k) => !s.readings[k]);
    if (missing.length) {
      warnings.push(
        `${s.dateText} ${s.time}: no ${missing.join(", ")} reading in the report; left blank.`
      );
    }
  }

  return { samples: result, warnings, pagesWithData, readingCount };
}

const displayName = (key) => (key === "PDG" ? "PdG" : key);
const fmt = (v) => v.toFixed(1);

function csvEscape(field) {
  return /[",\n]/.test(field) ? `"${field.replace(/"/g, '""')}"` : field;
}

/**
 * Out-of-range readings keep their numeric limit in the value column so the sheet
 * stays chartable, and the `<`/`>` is preserved in Flags so nothing is silently lost.
 */
export function makeCSV(samples) {
  let out = "Date,Time,FSH,LH,E3G,PDG,Flags\n";
  for (const s of samples) {
    const iso =
      `${String(s.date.year).padStart(4, "0")}-` +
      `${String(s.date.month).padStart(2, "0")}-` +
      `${String(s.date.day).padStart(2, "0")}`;
    const cells = [iso, s.time];
    const flags = [];
    for (const key of HORMONE_KEYS) {
      const r = s.readings[key];
      if (r) {
        cells.push(fmt(r.value));
        if (r.bound) flags.push(`${displayName(key)}${r.bound}${fmt(r.value)}`);
      } else {
        cells.push("");
      }
    }
    cells.push(flags.join("; "));
    out += cells.map(csvEscape).join(",") + "\n";
  }
  return out;
}

export { HORMONE_KEYS };
