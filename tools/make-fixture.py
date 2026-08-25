#!/usr/bin/env python3
"""Generate a synthetic Mira-format report PDF for the parser tests.

The data is invented. The point is to reproduce the awkward parts of a real
report's layout so a regression cannot slip through unnoticed:

  * the date cell and the first hormone share a printed row but sit far apart
    horizontally, so the parser has to rebuild rows from positions;
  * the micro sign in "ug/ml" is drawn as its own text run, which is what broke
    PdG extraction once already;
  * out-of-range results are printed as "< 1.0" and "> 30.0";
  * chart-style labels appear on an earlier page with no units or timestamps,
    and must not be mistaken for measurements.
"""
import sys, zlib

# (date, time, FSH, LH, E3G, PdG) — invented values.
ROWS = [
    ("Jan 8, 2026",  "9:27 AM", "9.6",   "13.8",   "548.0", "28.9"),
    ("Jan 9, 2026",  "8:00 AM", "2.8",   "4.6",    "230.7", "5.3"),
    ("Jan 10, 2026", "9:36 AM", "< 1.5", "8.2",    "226.4", "> 30.0"),
    ("Jan 11, 2026", "7:01 AM", "4.6",   "< 1.0",  "278.1", "> 30.0"),
    ("Feb 2, 2027",  "1:11 PM", "8.4",   "5.8",    "146.7", "11.8"),
]

MICRO = "\265"  # WinAnsiEncoding micro sign; drawn as a separate run on purpose.


def esc(s):
    return s.replace("\\", r"\\").replace("(", r"\(").replace(")", r"\)")


def show(x, y, text, size=9):
    return f"BT /F1 {size} Tf 1 0 0 1 {x} {y} Tm ({esc(text)}) Tj ET\n"


def chart_page():
    """Looks like the report's hormone charts: labels and bare numbers, no units."""
    s = show(70, 750, "All hormones chart", 11)
    s += show(70, 730, "LH  E3G  PdG  FSH")
    s += show(70, 700, "FSH 9.6   4.6   8.6   4.7   9.5")
    s += show(70, 685, "PdG 28.9  19.3  1.4")
    s += show(70, 670, "E3G 548   186.3  180.4")
    s += show(70, 655, "DISCLAIMER: THIS REPORT DOES NOT PROVIDE MEDICAL ADVICE.")
    return s


def data_page():
    s = show(35, 750, "Data recorded", 11)
    s += show(103, 735, "Date   Test results   Pregnancy test   Medication")
    y = 710
    for date, time, fsh, lh, e3g, pdg in ROWS:
        # Date cell sits in its own column, level with the first hormone row.
        s += show(96, y, date)
        for label, value, unit in (
            ("LH", lh, "mlU/ml"),
            ("FSH", fsh, "mIU/ml"),
            ("E3G", e3g, "ng/ml"),
        ):
            s += show(210, y, label)
            s += show(222, y, f"{value} {unit} {time}")
            y -= 14
        # PdG: the micro sign is a separate run, mirroring the real report.
        s += show(210, y, "PdG")
        s += show(222, y, f"{pdg} ")
        s += show(262, y, MICRO)
        s += show(268, y, f"g/ml {time}")
        y -= 24
    s += show(35, y - 10, "DISCLAIMER: THIS REPORT DOES NOT PROVIDE MEDICAL ADVICE.")
    return s


def build():
    streams = [chart_page(), data_page()]
    objects = {}
    # 1 catalog, 2 pages, 3+4 page objects, 5+6 contents, 7 font
    objects[1] = b"<< /Type /Catalog /Pages 2 0 R >>"
    objects[2] = b"<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>"
    for i, _ in enumerate(streams):
        objects[3 + i] = (
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
            f"/Resources << /Font << /F1 7 0 R >> >> /Contents {5 + i} 0 R >>"
        ).encode()
    for i, s in enumerate(streams):
        raw = zlib.compress(s.encode("latin-1"))
        objects[5 + i] = (
            f"<< /Length {len(raw)} /Filter /FlateDecode >>\nstream\n".encode()
            + raw
            + b"\nendstream"
        )
    objects[7] = (
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica "
        b"/Encoding /WinAnsiEncoding >>"
    )

    out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = {}
    for num in sorted(objects):
        offsets[num] = len(out)
        out += f"{num} 0 obj\n".encode() + objects[num] + b"\nendobj\n"

    xref = len(out)
    n = max(objects) + 1
    out += f"xref\n0 {n}\n".encode()
    out += b"0000000000 65535 f \n"
    for num in range(1, n):
        out += f"{offsets[num]:010d} 00000 n \n".encode()
    out += (
        f"trailer\n<< /Size {n} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n"
    ).encode()
    return bytes(out)


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else "fixture.pdf"
    open(path, "wb").write(build())
    print(f"wrote {path}")
