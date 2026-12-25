"""Builds the `kitaplik` pack: a selection of free books from IslamHouse.com (list only).

The pack holds title, author, publisher and the address of the PDF. The app downloads a book from
IslamHouse only when it is opened, so readers always get the corrected edition. `kitaplik.json`
lists the books per language and topic (IslamHouse item numbers). Titles stay unchanged (condition
of the source), only line breaks are dropped.
"""

import json
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I drops the script directory from sys.path
from ortak import KAYNAK, paket_yaz  # noqa: E402

# The key in the address is public and part of the IslamHouse documentation.
API = "https://api3.islamhouse.com/v3/paV29H2gm56kvLPy/main/get-item"

SEMA = """
CREATE TABLE kitap(
    id INTEGER PRIMARY KEY, dil TEXT NOT NULL, konu TEXT NOT NULL, sira INTEGER NOT NULL,
    baslik TEXT NOT NULL, yazar TEXT, yayinci TEXT, url TEXT NOT NULL, bayt INTEGER NOT NULL);
"""
BIRIM = {"KB": 1024, "MB": 1024 ** 2}


def getir(dil: str, no: int) -> dict:
    """Via curl: the python.org build on macOS ships no CA certificates."""
    yol = KAYNAK / "kitaplik" / f"{no}.json"
    if not yol.exists():
        yol.parent.mkdir(parents=True, exist_ok=True)
        y = subprocess.run(["curl", "-fsSL", "--retry", "3", "--max-time", "30", "-A", "KiblegahBuild/1.0",
                            f"{API}/{no}/{dil}/json"], capture_output=True, check=True)
        json.loads(y.stdout)
        yol.write_bytes(y.stdout)
    return json.loads(yol.read_text(encoding="utf-8"))


def satir(dil: str, konu: str, sira: int, no: int) -> tuple:
    k = getir(dil, no)
    pdf = next((a for a in k["attachments"] if a["extension_type"] == "PDF"), None)
    if not pdf or not pdf["url"].startswith("https://"):
        sys.exit(f"{no}: no PDF over https")
    boyut = re.match(r"([\d.]+)\s*(KB|MB)", pdf["size"] or "")
    kisiler = {tur: ", ".join(p["title"].strip() for p in k.get("prepared_by") or [] if p["kind"] == tur and p["title"])
               for tur in ("author", "publisher")}
    return (no, dil, konu, sira, " ".join(k["title"].split()), kisiler["author"] or None,
            kisiler["publisher"] or None, pdf["url"],
            int(float(boyut[1]) * BIRIM[boyut[2]]) if boyut else 0)


def main() -> None:
    liste = json.loads((Path(__file__).resolve().parent / "kitaplik.json").read_text(encoding="utf-8"))
    isler = [(dil, konu, i, no) for dil, konular in liste.items()
             for konu, nolar in konular.items() for i, no in enumerate(nolar)]
    with ThreadPoolExecutor(4) as havuz:
        satirlar = list(havuz.map(lambda i: satir(*i), isler))

    def doldur(db) -> None:
        db.executemany("INSERT INTO kitap VALUES(?,?,?,?,?,?,?,?,?)", satirlar)

    paket_yaz({
        "id": "kitaplik",
        "art": "kitaplik",
        "sprache": "mul",
        "titel": "IslamHouse",
        "quelle": "IslamHouse.com",
        "quelle_url": "https://islamhouse.com",
        "lizenz": "IslamHouse terms: unchanged, cite the source, not for sale",
        "store_tauglich": True,
        "version": "2026-12-23",
        "textstand": None,
        "inceleme": "ungeprüft",
    }, SEMA, doldur)


if __name__ == "__main__":
    main()
