#!/usr/bin/env python3
"""Make the dictionaries that come with this fork (StarDict format), in resources/dict.

    dictionaries.py <ejdict-hand-utf8.txt> <raw-wiktextract-data.jsonl.gz>

English-Japanese: EJDict-hand, public domain (CC0),
    https://github.com/kujirahand/EJDict
Japanese: Wiktionary in Japanese, CC BY-SA 4.0, as extracted by https://kaikki.org/jawiktionary/
    (all the text of the Japanese words; the categories, the links to sound files and the
    tables of inflected forms are not shown, but the inflected forms can be looked up)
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


TAGS = {"form-of": None, "no-gloss": None, "slang": "俗語", "abbreviation": "略語", "dated": "古用法",
        "transitive": "他動詞", "intransitive": "自動詞", "figuratively": "比喩", "literary": "文語",
        "Internet": "インターネット", "offensive": "侮蔑", "Christian": "キリスト教", "place": "地名",
        "informal": "口語", "historical": "歴史", "onomatopoeic": "擬音・擬態", "broadly": "広義",
        "dialectal": "方言", "initialism": "頭字語", "childish": "幼児語", "obsolete": "廃語",
        "archaic": "古語", "rare": "まれ", "Judaism": "ユダヤ教", "vulgar": "卑語", "humorous": "おどけて",
        "euphemistic": "婉曲", "rhetoric": "修辞", "Hinduism": "ヒンドゥー教", "neologism": "新語",
        "especially": "特に", "literally": "字義どおり", "idiomatic": "慣用", "Russia": "ロシア",
        "US": "米国", "UK": "英国", "Germany": "ドイツ", "French": "フランス語", "Canada": "カナダ",
        "Spain": "スペイン", "Europe": "ヨーロッパ", "masculine": "男性", "feminine": "女性", "neuter": "中性",
        "plural": "複数", "common": "通性"}
RELATIONS = (("synonyms", "類義語"), ("antonyms", "対義語"), ("hypernyms", "上位語"), ("hyponyms", "下位語"),
             ("holonyms", "全体語"), ("meronyms", "部分語"), ("coordinate_terms", "同位語"),
             ("abbreviations", "略語"), ("derived", "派生語"), ("related", "関連語"),
             ("collocations", "連語"), ("phrases", "成句"), ("proverbs", "熟語・ことわざ"),
             ("cognates", "同系語"), ("anagrams", "アナグラム"))
POINTER = re.compile(r"^「?([^「」。、（）\s]{1,20}?)」?(?:の漢字表記|の異表記|の別表記|の表記揺れ|の表記ゆれ|の略|に同じ|と同じ|を?参照|を見よ)。?")
WORD = re.compile(r"^[ぁ-ゖァ-ヺー㐀-䶿一-鿿々〆]+$")


def clean(text):
    return re.sub(r"\s+", " ", text).strip()


def marks(item):
    names = item.get("raw_tags", []) + [TAGS[tag] for tag in item.get("tags", []) if TAGS.get(tag)]
    return "".join(f"〔{name}〕" for name in dict.fromkeys(names))


def grouped(items, text):
    """One line for each meaning that the items are about"""
    groups = {}
    for item in items:
        value = text(item)
        if value:
            groups.setdefault(clean(item.get("sense", "")), []).append(value)
    return [(f"（{sense}）" if sense else "") + "、".join(dict.fromkeys(values)) for sense, values in groups.items()]


def section(title, lines):
    return [f"［{title}］" + lines[0], *lines[1:]] if lines else []


def article(data, targets):
    """All the text of a word, with its meanings first"""
    word, forms = data["word"], [form for form in data.get("forms", []) if form.get("form")]
    readings = [f["form"] for f in forms if "transliteration" in f.get("tags", [])]
    writings = [f["form"] for f in forms if {"kanji", "alternative", "canonical", "kyūjitai"} & set(f.get("tags", []))]
    lines = []
    head = f"【{'・'.join(dict.fromkeys(readings))}】 " if readings else ""
    lines.append(f"{head}〔{data['pos_title']}〕{marks(data)}")
    senses, last = [], None
    for sense in data.get("senses", []):
        glosses = [clean(gloss) for gloss in sense.get("glosses", [])]
        glosses = [gloss for gloss in glosses if gloss]
        if not glosses:
            continue
        details = [clean(e["text"]) + (f"（{clean(e['translation'])}）" if e.get("translation") else "")
                   + (f"――{clean(e['ref'])}" if e.get("ref") else "") for e in sense.get("examples", []) if e.get("text")]
        details = [f"　・{text}" for text in details] + [f"　注：{clean(note)}" for note in sense.get("notes", [])]
        if len(glosses) > 1 and glosses[0] == last:  # sub-senses repeat the main one
            senses[-1] += [f"　― {marks(sense)}{glosses[-1]}", *details]
        else:
            last = glosses[0]
            senses.append([marks(sense) + glosses[0], *(f"　― {gloss}" for gloss in glosses[1:]), *details])
    for number, texts in enumerate(senses, 1):
        lines += [(f"{number}. " if len(senses) > 1 else "") + texts[0], *texts[1:]]
    for target in targets:
        lines.append(f"→{target}")
    if word not in writings and writings:
        lines += section("表記", ["、".join(dict.fromkeys(writings))])
    lines += section("注記", [clean(note) for note in data.get("notes", [])])
    lines += section("語源", [clean(text) for text in data.get("etymology_texts", [])])
    lines += section("発音", ["、".join(dict.fromkeys(s["ipa"] for s in data.get("sounds", []) if s.get("ipa")))]
                     if any(s.get("ipa") for s in data.get("sounds", [])) else [])
    homophones = [h if isinstance(h, str) else h.get("word", "") for s in data.get("sounds", []) for h in
                  (s.get("homophones") if isinstance(s.get("homophones"), list) else [s.get("homophones")]) if h]
    lines += section("同音語", ["、".join(dict.fromkeys(homophones))] if homophones else [])
    for key, title in RELATIONS:
        lines += section(title, grouped(data.get(key, []), lambda item: item.get("word")))
    lines += section("諸言語", grouped(data.get("descendants", []),
                     lambda item: item.get("word") and f"{item.get('lang', '')} {item['word']}"))
    languages = {}
    for item in data.get("translations", []):
        if item.get("word"):
            text = item["word"] + (f" ({item['roman']})" if item.get("roman") else "") + marks(item)
            languages.setdefault(clean(item.get("sense", "")), {}).setdefault(item.get("lang", ""), []).append(text)
    first = lambda pair: pair[0] != "英語"
    lines += section("訳語", [(f"（{sense}）" if sense else "") + "；".join(
        f"{lang} {', '.join(dict.fromkeys(texts))}" for lang, texts in sorted(names.items(), key=first))
        for sense, names in languages.items()])
    return "\n".join(lines), bool(senses)


def japanese(path):
    found, pointers, forms = {}, {}, {}
    fits = lambda word: len(word.encode()) < 256
    with gzip.open(path, "rt", encoding="utf-8") as lines:
        for line in lines:
            data = json.loads(line)
            word = data.get("word")
            if data.get("lang_code") != "ja" or not word or not fits(word):
                continue
            targets, others = [], []
            for sense in data.get("senses", []):
                pointer = POINTER.match(sense["glosses"][0]) if sense.get("glosses") else None
                if pointer and pointer[1] != word:
                    targets.append(pointer[1])
                elif sense.get("glosses"):
                    others.append(sense)
            # "Other way to write ...": replaced with what it is about
            text, has_senses = article(data, [])
            only_pointer = targets and not others and not (set(data) & {key for key, _ in RELATIONS}
                                                           | set(data) & {"translations", "notes", "etymology_texts"})
            pointers.setdefault(word, []).extend(targets)
            if not only_pointer and (has_senses or text.count("\n")):
                found.setdefault(word, []).append(text)
            forms.setdefault(word, []).extend(form["form"] for form in data.get("forms", []) if form.get("form"))

    entries = {word: "\n\n".join(dict.fromkeys(texts)) for word, texts in found.items()}
    own = dict(entries)
    for word, targets in pointers.items():
        texts = [f"→{t}\n{own[t]}" for t in dict.fromkeys(targets) if t in own and t != word]
        if texts:
            entries[word] = "\n\n".join(([own[word]] if word in own else []) + texts)
    # Other ways to write a word, and what it becomes in a sentence
    full = set(entries)
    for word, names in forms.items():
        for name in names:
            if len(name) >= 2 and fits(name) and name not in entries and word in full:
                entries[name] = (None, word)
    # For the recognition of words on a long press (frontend/lite/wordfinder.lua)
    words = sorted(word.encode() for word in found.keys() | pointers.keys() if len(word) <= 12 and WORD.match(word))
    (OUTPUT / "words.txt").write_bytes(b"\n" + b"\n".join(words) + b"\n")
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
    Extracted by wiktextract (https://kaikki.org/jawiktionary/). Changed: laid out as
    plain text, without the categories, the links to sound files, and the tables of
    inflected forms.
""", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
