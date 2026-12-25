"""Checks the content packs.

    python3 -I tools/content/denetle.py App/Resources/Paketler          basic check
    python3 -I tools/content/denetle.py App/Resources/Paketler --store  App Store build

Checked: manifest complete, `veri.sqlite` readable and carrying the pack id, packs with
a text revision match the Quran text, basic counts are right. With `--store` the run
fails on every pack with `store_tauglich: false`.
"""

import json
import sqlite3
import sys
from pathlib import Path

FELDER = ("id", "art", "sprache", "titel", "quelle", "quelle_url", "lizenz",
          "store_tauglich", "version", "textstand")
ZAEHLUNG = {
    "kuran-text": [("SELECT count(*) FROM ayet", 6236), ("SELECT count(*) FROM sure", 114),
                   ("SELECT count(*) FROM sayfa WHERE mushaf='medine-604'", 604),
                   ("SELECT count(*) FROM cuz", 30)],
    "meal": [("SELECT count(*) FROM meal", 6236)],
    "okunus": [("SELECT count(*) FROM okunus", 6236)],
    # Ranges without overlap, no leftover numbers, equal neighbours are one range.
    "tefsir": [("SELECT sum(son - ilk + 1) BETWEEN 6225 AND 6236 FROM tefsir", 1),
               ("SELECT count(*) FROM tefsir x JOIN tefsir y ON y.sure = x.sure AND y.ilk > x.ilk AND y.ilk <= x.son", 0),
               ("SELECT count(*) FROM tefsir x JOIN tefsir y ON y.sure = x.sure AND y.ilk = x.son + 1 AND y.metin = x.metin", 0),
               ("SELECT count(*) FROM tefsir WHERE metin GLOB '[0-9]*' OR metin GLOB '-[0-9]*' OR metin GLOB '&*'", 0)],
    "esma": [("SELECT count(*) FROM esma", 99)],
    "dua": [("SELECT count(*) >= 50 FROM dua", 1)],
    # 63 verses have no rule (cpfair), so only a lower bound on the spans.
    "tecvid": [("SELECT count(*) > 60000 FROM tecvid", 1)],
    "hadis": [("SELECT count(DISTINCT kimlik) > 2000 FROM hadis", 1), ("SELECT count(*) > 100 FROM bag", 1)],
    "kitaplik": [("SELECT count(DISTINCT dil) FROM kitap", 3), ("SELECT count(*) >= 100 FROM kitap", 1),
                 ("SELECT count(*) FROM kitap WHERE url NOT LIKE 'https://%.pdf'", 0)],
    "arama-vektor": [("SELECT count(*) % 6236 FROM ayet", 0), ("SELECT count(*) >= 3 FROM merkez", 1),
                     ("SELECT count(*) FROM ayet WHERE length(vektor) <> 260", 0)],
}


def meal_gruplari(db: sqlite3.Connection) -> list[str]:
    """No verse may silently carry the text of another: equal neighbours must be listed in `grup`."""
    metin = {(s, a): (m or "").strip() for s, a, m in db.execute("SELECT sure, ayet, metin FROM meal")}
    grup = db.execute("SELECT sure, ilk, son FROM grup").fetchall()
    icinde = {(s, a): (s, i) for s, i, j in grup for a in range(i, j + 1)}
    h = [f"{s}:{a} without text" for (s, a), m in metin.items() if not m]
    h += [f"{s}:{a} and {s}:{a + 1} equal, but not a group" for (s, a), m in metin.items()
          if metin.get((s, a + 1)) == m
          and (icinde.get((s, a)) is None or icinde.get((s, a)) != icinde.get((s, a + 1)))]
    h += [f"group {s}:{i}-{j} has different texts" for s, i, j in grup
          if i >= j or len({metin.get((s, a)) for a in range(i, j + 1)}) != 1]
    return h[:10]


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: denetle.py <pack folder> [--store]")
        return 2
    kok = Path(sys.argv[1])
    store = "--store" in sys.argv[2:]
    hatalar: list[str] = []
    manifestler: dict[str, dict] = {}
    for klasor in sorted(p for p in kok.iterdir() if p.is_dir()):
        m_yol, v_yol = klasor / "manifest.json", klasor / "veri.sqlite"
        if not m_yol.exists() or not v_yol.exists():
            hatalar.append(f"{klasor.name}: manifest.json or veri.sqlite missing")
            continue
        m = json.loads(m_yol.read_text(encoding="utf-8"))
        eksik = [f for f in FELDER if f not in m]
        if eksik:
            hatalar.append(f"{klasor.name}: manifest lacks {eksik}")
            continue
        if m["id"] != klasor.name:
            hatalar.append(f"{klasor.name}: folder and id ({m['id']}) differ")
        if store and not m["store_tauglich"]:
            hatalar.append(f"{m['id']}: not suitable for the App Store ({m['lizenz']})")
        db = sqlite3.connect(f"file:{v_yol}?mode=ro", uri=True)
        try:
            paket = db.execute("SELECT deger FROM bilgi WHERE anahtar='paket'").fetchone()
            if not paket or paket[0] != m["id"]:
                hatalar.append(f"{m['id']}: bilgi.paket does not match")
            for sorgu, beklenen in ZAEHLUNG.get(m["art"], []):
                gercek = db.execute(sorgu).fetchone()[0]
                if gercek != beklenen:
                    hatalar.append(f"{m['id']}: {sorgu} -> {gercek}, expected {beklenen}")
            if m["art"] == "meal":
                hatalar += [f"{m['id']}: {h}" for h in meal_gruplari(db)]
        except sqlite3.Error as e:
            hatalar.append(f"{m['id']}: {e}")
        finally:
            db.close()
        manifestler[m["id"]] = m

    kuran = manifestler.get("kuran-text")
    if not kuran:
        hatalar.append("kuran-text missing")
    else:
        for m in manifestler.values():
            if m["textstand"] and m["textstand"] != kuran["textstand"]:
                hatalar.append(f"{m['id']}: text revision {m['textstand']} != {kuran['textstand']}")
    for h in hatalar:
        print(f"  {h}")
    if not hatalar:
        print(f"  {len(manifestler)} packs OK" + (" (store)" if store else ""))
    return 1 if hatalar else 0


if __name__ == "__main__":
    sys.exit(main())
