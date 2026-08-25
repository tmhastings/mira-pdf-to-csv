// Parses the synthetic fixture with the same module the website ships and checks
// the CSV exactly. Run: node tools/test-parser.mjs <fixture.pdf>
//
// This exists because the parser's worst failure mode is silent: a unit-matching
// bug once dropped every PdG reading and produced a clean-looking CSV with a
// column quietly missing. Counting readings catches that; eyeballing does not.

import { readFileSync } from "node:fs";
import { parseMiraPDF, makeCSV } from "../docs/mira-parser.js";
import * as pdfjsLib from "pdfjs-dist/legacy/build/pdf.mjs";

const EXPECTED = `Date,Time,FSH,LH,E3G,PDG,Flags
2026-01-08,9:27 AM,9.6,13.8,548.0,28.9,
2026-01-09,8:00 AM,2.8,4.6,230.7,5.3,
2026-01-10,9:36 AM,1.5,8.2,226.4,30.0,FSH<1.5; PdG>30.0
2026-01-11,7:01 AM,4.6,1.0,278.1,30.0,LH<1.0; PdG>30.0
2027-02-02,1:11 PM,8.4,5.8,146.7,11.8,
`;

const failures = [];
const check = (name, actual, expected) => {
  if (actual !== expected) {
    failures.push(`${name}\n    expected: ${JSON.stringify(expected)}\n    actual:   ${JSON.stringify(actual)}`);
  } else {
    console.log(`  ok  ${name}`);
  }
};

const bytes = readFileSync(process.argv[2] || "fixture.pdf");
const result = await parseMiraPDF(
  bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength),
  pdfjsLib
);

// Five tests of four hormones each. If a hormone stops matching, this drops to
// 15 and fails, rather than producing a CSV with a silently empty column.
check("reading count", result.readingCount, 20);
check("sample count", result.samples.length, 5);
check("no warnings", result.warnings.join(" | "), "");
check("chart page ignored", result.pagesWithData, 1);
check("CSV matches expected", makeCSV(result.samples), EXPECTED);

// A PDF with no "Data recorded" table must be refused rather than scraped from
// the charts, which repeat values without units or timestamps.
try {
  await parseMiraPDF(new TextEncoder().encode("not a pdf").buffer, pdfjsLib);
  failures.push("corrupt input was accepted");
} catch {
  console.log("  ok  corrupt input rejected");
}

if (failures.length) {
  console.error("\nFAILED:\n" + failures.map((f) => "  - " + f).join("\n"));
  process.exit(1);
}
console.log("\nAll parser checks passed.");
