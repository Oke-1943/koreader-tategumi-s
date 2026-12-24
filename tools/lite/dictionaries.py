#!/usr/bin/env python3
"""Make the dictionaries that come with this fork (StarDict format), in resources/dict.

    dictionaries.py <ejdict-hand-utf8.txt> <raw-wiktextract-data.jsonl.gz>

English-Japanese: EJDict-hand, public domain (CC0),
    https://github.com/kujirahand/EJDict
Japanese: Wiktionary in Japanese, CC BY-SA 4.0, as extracted by https://kaikki.org/jawiktionary/
    (only the meanings are kept, shortened to the first ones)
"""

import gzip
import json
import re
import shutil
import struct
import sys
from pathlib import Path

OUTPUT = Path(__file__).resolve().parents[2] / "resources" / "dict"


def lower(word: bytes) -> bytes:  # as g_ascii_strcasecmp() does
    return bytes(c + 32 if 65 <= c <= 90 else c for c in word)


def write(directory, name, bookname, languages, description, entries):
    """entries: { word: text }, or { word: other word } for the synonyms, as (None, word)"""
    target = OUTPUT / directory
    shutil.rmtree(target, ignore_errors=True)
    target.mkdir(parents=True)
    order = lambda word: (lower(word.encode()), word.encode())
    words = sorted((w for w, text in entries.items() if isinstance(text, str)), key=order)
    position = {word: i for i, word in enumerate(words)}
    index, data = bytearray(), bytearray()
    for word in words:
        text = entries[word].encode()
        index += word.encode() + b"\0" + struct.pack(">II", len(data), len(text))
        data += text
    synonyms = sorted(((w, link[1]) for w, link in entries.items() if isinstance(link, tuple)),
                      key=lambda item: order(item[0]))
    syn = b"".join(w.encode() + b"\0" + struct.pack(">I", position[to]) for w, to in synonyms)
    (target / f"{name}.idx").write_bytes(index)
    (target / f"{name}.dict").write_bytes(data)
    if synonyms:
        (target / f"{name}.syn").write_bytes(syn)
    info = ["StarDict's dict ifo file", "version=2.4.2", f"wordcount={len(words)}"]
    if synonyms:
        info.append(f"synwordcount={len(synonyms)}")
    info += [f"idxfilesize={len(index)}", f"bookname={bookname}", f"description={description}",
             "sametypesequence=m", f"lang={languages}"]
    (target / f"{name}.ifo").write_text("\n".join(info) + "\n", encoding="utf-8", newline="\n")
    print(bookname, len(words), "words", len(synonyms), "synonyms", len(index) + len(data) + len(syn), "bytes")


def english(path):
    entries = {}
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        words, _, text = line.partition("\t")
        if not text:
            continue
        # Drop the marks of important words, and the grammar of the prepositions
        text = re.sub(r"《\+[^》]*》", "", text)
        text = re.sub(r"『([^』]*)』", r"\1", text)
        text = "\n".join(part.strip() for part in text.split(" / ") if part.strip())
        for word in words.split(","):
            word = word.strip()
            if word and len(word.encode()) < 256:
                entries[word] = entries[word] + "\n" + text if word in entries else text
    write("ejdict", "ejdict", "英和辞書 EJDict", "en-ja", "EJDict-hand (public domain, CC0)", entries)


PARTS = {"noun": "名", "verb": "動", "adj": "形", "adj_noun": "形動", "adv": "副", "pron": "代",
         "intj": "感", "conj": "接続", "particle": "助", "suffix": "接尾", "prefix": "接頭",
         "adnominal": "連体", "name": "固有", "phrase": "句", "proverb": "諺", "abbrev": "略",
         "counter": "助数", "num": "数", "aux": "助動", "idiom": "句"}
POINTER = re.compile(r"^「?([^「」。、（）\s]{1,20}?)」?(?:の漢字表記|の異表記|の別表記|の表記揺れ|に同じ|を参照|を見よ)")
KANA = re.compile(r"^[ぁ-ゖァ-ヺー・]+$")
JAPANESE = re.compile(r"^[ぁ-ゖァ-ヺー・々〆ヶ〇\u3400-\u9fff\uf900-\ufaff]+$")
MAX_SENSES, MAX_LENGTH = 8, 160


def shorten(text):
    text = re.sub(r"\s+", " ", text).strip()
    if len(text) <= MAX_LENGTH:
        return text
    cut = text.rfind("。", 40, MAX_LENGTH)
    return text[:cut + 1] if cut > 0 else text[:MAX_LENGTH] + "…"


def japanese(path):
    found, pointers, forms = {}, {}, {}
    with gzip.open(path, "rt", encoding="utf-8") as lines:
        for line in lines:
            data = json.loads(line)
            if data.get("lang_code") != "ja":
                continue
            word = data["word"]
            if not JAPANESE.match(word) or len(word) > 30:
                continue
            senses = []
            for sense in data.get("senses", []):
                glosses = sense.get("glosses")
                if not glosses:
                    continue
                pointer = POINTER.match(glosses[0])
                if pointer and pointer[1] != word:
                    pointers.setdefault(word, []).append(pointer[1])
                    continue
                # Sub-senses repeat the main one
                text = shorten(glosses[-1])
                if text and text not in senses:
                    senses.append(text)
            names = [form.get("form", "") for form in data.get("forms", [])]
            names = [name for name in names if JAPANESE.match(name) and len(name) <= 30]
            if senses:
                reading = next((n for n in names if KANA.match(n)), None) if not KANA.match(word) else None
                found.setdefault(word, []).append((data.get("pos"), reading, senses))
                forms.setdefault(word, []).extend(names)

    def render(word):
        parts = []
        for pos, reading, senses in found[word]:
            head = " ".join(filter(None, [f"【{reading}】" if reading else "",
                                          f"〔{PARTS[pos]}〕" if pos in PARTS else ""]))
            shown = senses[:MAX_SENSES]
            body = shown[0] if len(shown) == 1 else "\n".join(f"{i}. {t}" for i, t in enumerate(shown, 1))
            parts.append(f"{head}{chr(10) if len(shown) > 1 and head else ' ' if head else ''}{body}")
        return "\n".join(parts)

    entries = {word: render(word) for word in found}
    for word, targets in pointers.items():
        targets = [t for t in dict.fromkeys(targets) if t in found]
        if not targets:
            continue
        if word in found:  # has meanings of its own too
            entries[word] += "".join(f"\n→{t}\n{render(t)}" for t in targets if t != word)
        else:
            entries[word] = "\n".join(f"→{t}\n{render(t)}" for t in targets)
    # Other ways to write a word, and what it becomes in a sentence
    for word, names in forms.items():
        for name in names:
            if len(name) >= 2 and name not in entries:
                entries[name] = (None, word)
    write("jawiktionary", "jawiktionary", "国語辞書 ウィクショナリー", "ja-ja",
          "ウィクショナリー日本語版 (CC BY-SA 4.0) https://ja.wiktionary.org/ via kaikki.org", entries)


def main():
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    english(sys.argv[1])
    japanese(sys.argv[2])
    (OUTPUT / "LICENSES.txt").write_text("""\
ejdict: EJDict-hand, public domain (CC0 1.0)
    https://github.com/kujirahand/EJDict

jawiktionary: made from Wiktionary in Japanese by its contributors, under CC BY-SA 4.0
    https://ja.wiktionary.org/  https://creativecommons.org/licenses/by-sa/4.0/
    Extracted by wiktextract (https://kaikki.org/jawiktionary/). Changed: only the
    meanings of the Japanese words are kept, and long ones are shortened.
""", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
