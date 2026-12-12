"""Exports the КАТО table of stat.gov.kz (xlsx, one sheet) to UTF-8 CSV cell by
cell: same columns, same values, nothing renamed or cleaned. Standard library
only. Usage: python3 -I kato-xlsx-to-csv.py КАТО_<date>.xlsx kato-<version>-<date>.csv
"""
import csv
import re
import sys
import xml.etree.ElementTree as ET
import zipfile

NS = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
T = "{%s}t" % NS["m"]


def column(ref):
    n = 0
    for ch in re.match(r"[A-Z]+", ref).group(0):
        n = n * 26 + ord(ch) - 64
    return n - 1


def main(src, dst):
    book = zipfile.ZipFile(src)
    shared = ["".join(t.text or "" for t in si.iter(T))
              for si in ET.fromstring(book.read("xl/sharedStrings.xml")).findall("m:si", NS)]
    sheet = ET.fromstring(book.read("xl/worksheets/sheet1.xml"))
    with open(dst, "w", newline="", encoding="utf-8") as out:
        w = csv.writer(out, lineterminator="\n")
        for row in sheet.find("m:sheetData", NS):
            cells = {}
            for c in row:
                v, kind = c.find("m:v", NS), c.get("t")
                if kind == "s" and v is not None:
                    x = shared[int(v.text)]
                elif kind == "inlineStr":
                    x = "".join(e.text or "" for e in c.iter(T))
                else:
                    x = v.text if v is not None else ""
                cells[column(c.get("r"))] = x
            if cells:
                w.writerow([cells.get(i, "") for i in range(max(cells) + 1)])


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
