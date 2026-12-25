"""Builds the translation (meal) packs from QuranEnc.

- DE Bubenheim, EN Saheeh and TR Özek via QuranEnc: unchanged, with source and version.
  QuranEnc prefixes some texts with the verse number as "(n) "; it is dropped because
  the app sets the number itself. Footnotes are kept in a separate column.
"""

import json
import re
import sqlite3
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # -I drops the script directory from sys.path
from ortak import kaynak, paket_yaz  # noqa: E402

SEMA = """
CREATE TABLE meal(
    sure INTEGER NOT NULL, ayet INTEGER NOT NULL, metin TEXT NOT NULL, dipnot TEXT,
    PRIMARY KEY(sure, ayet)) WITHOUT ROWID;
-- Verses the translation renders together; the text stands unchanged at each of them.
CREATE TABLE grup(
    sure INTEGER NOT NULL, ilk INTEGER NOT NULL, son INTEGER NOT NULL,
    PRIMARY KEY(sure, ilk)) WITHOUT ROWID;
"""

VERSNUMMER = re.compile(r"^\(\d+\)\s*")

# Places where the SOURCE carries a text at the wrong verse (checked against four other translations).
# No word is changed: every sentence goes to the verses it translates. (surah, first, last): the raw
# rows whose texts belong there; a string instead of rows = the source has no usable text, and the app
# says so. The third value is the expected beginning of the raw row: once the source corrects itself,
# the build stops here instead of moving the text a second time.
HATALI = "[Bu ayetin meali kaynakta hatalı olduğu için gösterilmiyor.]"
YERLESTIRME: dict[str, list[tuple[tuple[int, int, int], list[int] | str, str]]] = {
    "meal-tr-shaban": [((3, 193, 194), [193, 194], "Rabbimiz, biz")],
    "meal-tr-rowwad": [((75, 27, 27), HATALI, "Hayır! Can boğaza")],
    "meal-tr-ozek": [
        ((44, 45, 46), [45, 46], "O, karınlarda"),
        ((53, 36, 37), [36, 37], "Yoksa, Musa"),
        ((114, 1, 3), [1, 2, 3], "De ki: İnsanların ilâhına"),
    ],
}
# "92-93: Rabbine ...": the range inside the text; the app names it itself.
BEREICH_IM_TEXT = re.compile(r"^\d+-\d+:?\s+")


def yerlestir(kimlik: str, satirlar: list[tuple]) -> list[tuple]:
    ham = {(s, a): (m, d) for s, a, m, d in satirlar}
    yeni = {k: (BEREICH_IM_TEXT.sub("", m), d) for k, (m, d) in ham.items()}
    for (s, ilk, son), kaynaklar, baslangic in YERLESTIRME.get(kimlik, []):
        if isinstance(kaynaklar, str):
            assert ham[(s, ilk)][0].startswith(baslangic), (kimlik, s, ilk, "source changed")
            metin = kaynaklar
        else:
            assert ham[(s, kaynaklar[0])][0].startswith(baslangic), (kimlik, s, kaynaklar, "source changed")
            assert not any(ham[(s, k)][1] for k in kaynaklar), (kimlik, s, kaynaklar, "footnote")
            metin = " ".join(ham[(s, k)][0] for k in kaynaklar)
        for a in range(ilk, son + 1):
            yeni[(s, a)] = (metin, None)
    return [(s, a, *yeni[(s, a)]) for s, a, _, _ in satirlar]


def gruplar(satirlar: list[tuple]) -> list[tuple[int, int, int]]:
    """Consecutive verses of a surah with the same text = one joint translation."""
    cikti: list[tuple[int, int, int]] = []
    onceki = None
    for s, a, m, _ in satirlar:
        if onceki and onceki[0] == s and onceki[2] == m:
            ilk = cikti.pop()[1] if cikti and cikti[-1][0] == s and cikti[-1][2] == a - 1 else a - 1
            cikti.append((s, ilk, a))
        onceki = (s, a, m)
    return cikti


def quranenc(anahtar: str) -> tuple[list[tuple], dict]:
    liste = json.loads(kaynak("liste.json").read_text(encoding="utf-8"))
    bilgi = next(t for t in liste["translations"] if t["key"] == anahtar)
    db = sqlite3.connect(f"file:{kaynak(anahtar + '.sqlite')}?mode=ro", uri=True)
    satirlar = [(s, a, VERSNUMMER.sub("", m).strip(), (d or "").strip() or None)
                for s, a, m, d in db.execute(
                    "SELECT sura, aya, translation, footnotes FROM translations ORDER BY id")]
    return satirlar, bilgi


def yaz(manifest: dict, satirlar: list[tuple]) -> None:
    assert len(satirlar) == 6236, (manifest["id"], len(satirlar))
    satirlar = yerlestir(manifest["id"], satirlar)

    def doldur(db) -> None:
        db.executemany("INSERT INTO meal VALUES(?,?,?,?)", satirlar)
        db.executemany("INSERT INTO grup VALUES(?,?,?)", gruplar(satirlar))
        if manifest.get("telif"):
            db.execute("INSERT INTO bilgi VALUES('telif', ?)", (manifest["telif"],))

    paket_yaz(manifest, SEMA, doldur)


def main() -> None:
    for anahtar, kimlik, dil, titel, yazar in (
        ("german_bubenheim", "meal-de-bubenheim", "de", "Bubenheim & Elyas", "Frank Bubenheim, Nadeem Elyas"),
        ("english_saheeh", "meal-en-saheeh", "en", "Saheeh International", "Saheeh International"),
        # Turkish: Özek et al. (TDV translation team), distributed by QuranEnc.
        ("turkish_shahin", "meal-tr-ozek", "tr", "Ali Özek ve arkadaşları", "Dr. Ali Özek, Hayreddin Karaman ve arkadaşları"),
        ("turkish_rwwad", "meal-tr-rowwad", "tr", "Rowwad Tercüme Merkezi", "Rowwad Tercüme Merkezi"),
        ("turkish_shaban", "meal-tr-shaban", "tr", "Shaaban British", "Shaaban British"),
        ("german_rwwad", "meal-de-rowwad", "de", "Rowwad Übersetzungszentrum", "Rowwad Translation Center"),
        ("english_rwwad", "meal-en-rowwad", "en", "Rowwad Translation Center", "Rowwad Translation Center"),
        ("english_hilali_khan", "meal-en-hilali-khan", "en", "Hilali & Khan", "Muhammad Taqi-ud-Din al-Hilali, Muhammad Muhsin Khan"),
    ):
        satirlar, bilgi = quranenc(anahtar)
        yaz({
            "id": kimlik,
            "art": "meal",
            "sprache": dil,
            "titel": titel,
            "yazar": yazar,
            "quelle": f"QuranEnc.com – {bilgi['title']}",
            "quelle_url": f"https://quranenc.com/en/browse/{anahtar}",
            "lizenz": "QuranEnc terms: unchanged, cite source and version, not for sale",
            "store_tauglich": True,
            "version": bilgi["version"],
            "textstand": None,
        }, satirlar)


if __name__ == "__main__":
    main()
