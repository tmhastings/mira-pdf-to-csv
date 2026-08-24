import { parseMiraPDF, makeCSV, ParseError, HORMONE_KEYS } from "./mira-parser.js";
import * as pdfjsLib from "./vendor/pdf.min.mjs";

// The worker is served from this origin too, so the page makes no third-party
// requests at all and keeps working with the network switched off.
pdfjsLib.GlobalWorkerOptions.workerSrc = new URL("./vendor/pdf.worker.min.mjs", import.meta.url).href;

const $ = (id) => document.getElementById(id);
const drop = $("drop"), fileInput = $("file"), statusEl = $("status"), resultEl = $("result");

let csvText = null;
let suggestedName = "mira-readings.csv";

function setStatus(message, isError = false) {
  statusEl.hidden = false;
  statusEl.className = isError ? "status error" : "status";
  statusEl.textContent = message;
}

function reset() {
  csvText = null;
  statusEl.hidden = true;
  resultEl.hidden = true;
  fileInput.value = "";
}

async function handleFile(file) {
  if (!file) return;
  if (!/\.pdf$/i.test(file.name) && file.type !== "application/pdf") {
    reset();
    setStatus(`${file.name} is not a PDF.`, true);
    return;
  }

  resultEl.hidden = true;
  setStatus(`Reading ${file.name}…`);

  try {
    const buffer = await file.arrayBuffer();
    const result = await parseMiraPDF(buffer, pdfjsLib);
    suggestedName = file.name.replace(/\.pdf$/i, "") + ".csv";
    csvText = makeCSV(result.samples);
    render(result);
    statusEl.hidden = true;
  } catch (err) {
    reset();
    setStatus(
      err instanceof ParseError ? err.message : `Something went wrong reading that file: ${err.message}`,
      true
    );
  }
}

function render(result) {
  const first = result.samples[0], last = result.samples[result.samples.length - 1];
  $("s-tests").textContent = result.samples.length;
  $("s-readings").textContent = result.readingCount;
  $("s-range").textContent =
    first.dateText === last.dateText ? first.dateText : `${first.dateText} – ${last.dateText}`;

  const notes = $("notes");
  if (result.warnings.length) {
    notes.className = "notes";
    notes.innerHTML =
      `<strong>${result.warnings.length} item${result.warnings.length === 1 ? "" : "s"} to check</strong><ul>` +
      result.warnings.map((w) => `<li></li>`).join("") + "</ul>";
    // Set text via the DOM so report content is never treated as markup.
    notes.querySelectorAll("li").forEach((li, i) => { li.textContent = result.warnings[i]; });
  } else {
    notes.className = "notes ok";
    notes.textContent = "Every test has all four hormones.";
  }
  notes.hidden = false;

  const rows = csvText.trimEnd().split("\n").map(splitCSVLine);
  const table = $("table");
  table.innerHTML = "";
  const thead = table.createTHead().insertRow();
  for (const h of rows[0]) { const th = document.createElement("th"); th.textContent = h; thead.append(th); }
  const tbody = table.createTBody();
  for (const row of rows.slice(1)) {
    const tr = tbody.insertRow();
    row.forEach((cell, i) => {
      const td = tr.insertCell();
      td.textContent = cell;
      if (i === row.length - 1 && cell) td.className = "flag";
    });
  }

  resultEl.hidden = false;
}

function splitCSVLine(line) {
  const out = [];
  let cur = "", inQuotes = false;
  for (let i = 0; i < line.length; i++) {
    const c = line[i];
    if (inQuotes) {
      if (c === '"' && line[i + 1] === '"') { cur += '"'; i++; }
      else if (c === '"') inQuotes = false;
      else cur += c;
    } else if (c === '"') inQuotes = true;
    else if (c === ",") { out.push(cur); cur = ""; }
    else cur += c;
  }
  out.push(cur);
  return out;
}

$("download").addEventListener("click", () => {
  if (!csvText) return;
  // A BOM keeps Excel from mangling the file; Numbers and Sheets ignore it.
  const blob = new Blob(["﻿" + csvText], { type: "text/csv;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = suggestedName;
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
});

$("again").addEventListener("click", reset);
$("browse").addEventListener("click", (e) => { e.stopPropagation(); fileInput.click(); });
drop.addEventListener("click", () => fileInput.click());
drop.addEventListener("keydown", (e) => {
  if (e.key === "Enter" || e.key === " ") { e.preventDefault(); fileInput.click(); }
});
fileInput.addEventListener("change", () => handleFile(fileInput.files[0]));

for (const type of ["dragenter", "dragover"]) {
  drop.addEventListener(type, (e) => { e.preventDefault(); drop.classList.add("over"); });
}
for (const type of ["dragleave", "drop"]) {
  drop.addEventListener(type, (e) => { e.preventDefault(); drop.classList.remove("over"); });
}
drop.addEventListener("drop", (e) => handleFile(e.dataTransfer?.files?.[0]));
// Stop a stray drop elsewhere on the page from navigating away from the app.
window.addEventListener("dragover", (e) => e.preventDefault());
window.addEventListener("drop", (e) => e.preventDefault());

// Expose the parser for the automated check in tools/verify.md.
window.__mira = { parseMiraPDF, makeCSV, pdfjsLib };
