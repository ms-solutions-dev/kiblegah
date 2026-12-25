"""Builds the tafsir packs: "Al-Mukhtasar fi al-Tafsir" (Tafsir Center) via QuranEnc, TR and EN.

Short and easy to understand, one entry per verse. The schema allows ranges (`ilk`..`son`)
because other tafsirs explain whole passages. QuranEnc has no German edition; the app
then shows the English one and says so.
"""

import json
import re
import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I drops the script directory from sys.path
from ortak import KAYNAK, kaynak, paket_yaz  # noqa: E402

SEMA = """
CREATE TABLE tefsir(
    sure INTEGER NOT NULL, ilk INTEGER NOT NULL, son INTEGER NOT NULL, metin TEXT NOT NULL,
    PRIMARY KEY(sure, ilk)) WITHOUT ROWID;
"""

# "3. ", "3-4 ", "66-68- ", "22 - 23 - ", "40 & 41. ": the verse or range the explanation belongs to
NUMARA = re.compile(r"^\s*\(?(\d+)\)?(?:\s*[-–&]\s*(\d+))*[.)]*(?:\s*-(?=\s))?\s*")
# English edition: these verses only carry the explanation of the last verse of their group (2:3 begins
# with "4. They believe in the revelation ..."). Rather none than that of another verse.
FREMD_EN = {(2, 3), (4, 66), (4, 67), (4, 98), (11, 54), (14, 49), (36, 4), (37, 165), (37, 171), (37, 172), (42, 49)}


def araliklar(satirlar: list[tuple[int, int, str]], fremd: set[tuple[int, int]]) -> list[tuple[int, int, int, str]]:
    """Assigns every explanation to the verses it explains.

    QuranEnc repeats the explanation of a verse group at each verse: the range stands at the beginning
    ("66-68- "), otherwise identical neighbours count as a group. A single foreign number means nothing:
    for verses that recur word for word (55:13 ...) the source gives the number of the last place.
    """
    cikti: list[tuple[int, int, int, str]] = []
    for s, a, ham in satirlar:
        if (s, a) in fremd:
            continue
        ilk = son = a
        metin = ham.strip()
        if m := NUMARA.match(metin):
            metin = metin[m.end():]
            if m[2] and int(m[1]) <= a <= int(m[2]):
                ilk, son = int(m[1]), int(m[2])
            # "1. 1. We have ...", "3. 3He ...": the same number twice
            metin = re.sub(rf"^{a}(?:\.\s*|(?=[A-Z]))", "", metin).strip()
        if cikti and cikti[-1][0] == s:
            _, i, j, onceki = cikti[-1]
            if ilk <= j and son <= j:
                continue  # already covered as part of the range
            if metin == onceki:
                cikti[-1] = (s, min(i, ilk), max(j, son), metin)
                continue
        cikti.append((s, ilk, son, metin))
    return cikti


def yaz(kimlik: str, dil: str, ham: list[tuple[int, int, str]], surum: str) -> None:
    assert len(ham) == 6236, (kimlik, len(ham))
    satirlar = araliklar(ham, FREMD_EN if dil == "en" else set())
    kapsanan = [(s, a) for s, i, j, _ in satirlar for a in range(i, j + 1)]
    assert len(kapsanan) == len(set(kapsanan)), kimlik

    def doldur(db) -> None:
        db.executemany("INSERT INTO tefsir VALUES(?,?,?,?)", satirlar)

    paket_yaz({
        "id": kimlik,
        "art": "tefsir",
        "sprache": dil,
        "titel": "Muhtasar Tefsir" if dil == "tr" else "Al-Mukhtasar Tafsir",
        "yazar": "Tefsir Araştırmaları Merkezi (Markaz Tafsir)",
        "quelle": "QuranEnc.com – Al-Mukhtasar fi al-Tafsir",
        "quelle_url": f"https://quranenc.com/en/browse/{'turkish' if dil == 'tr' else 'english'}_mokhtasar",
        "lizenz": "QuranEnc terms: unchanged, cite source and version, not for sale",
        "store_tauglich": True,
        "version": surum,
        "textstand": None,
    }, SEMA, doldur)


def main() -> None:
    db = sqlite3.connect(f"file:{kaynak('turkish_mokhtasar.sqlite')}?mode=ro", uri=True)
    tr = [(s, a, m or "") for s, a, m in
          db.execute("SELECT sura, aya, translation FROM translations ORDER BY id")]
    yaz("tefsir-tr-muhtasar", "tr", tr, "quranenc-2026-10")

    # QuranEnc withdrew the English edition (December 2026, HTTP 404). Without complete raw files the
    # pack is skipped, and German and English then have no tafsir.
    if not all((KAYNAK / "mokhtasar-en" / f"{s}.json").exists() for s in range(1, 115)):
        print("  mokhtasar-en incomplete: tefsir-en-muhtasar not built")
        return
    en = []
    for s in range(1, 115):
        veri = json.loads((KAYNAK / "mokhtasar-en" / f"{s}.json").read_text(encoding="utf-8"))["result"]
        en += [(int(v["sura"]), int(v["aya"]), v["translation"]) for v in veri]
    yaz("tefsir-en-muhtasar", "en", en, "quranenc-2026-10")


if __name__ == "__main__":
    main()
