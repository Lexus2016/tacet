#!/usr/bin/env python3
"""Build attributed, weighted native keyboard packs. / Зібрати ліцензовані мовні пакети."""
from __future__ import annotations

import argparse
import collections
import concurrent.futures
import ctypes
import ctypes.util
import gc
import hashlib
import importlib.metadata
import json
import math
from pathlib import Path
import re
import shutil
import subprocess
import struct
import sys
import tarfile
import unicodedata
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "ios/Keyboard/Lexicons"
CACHE = ROOT / ".build/keyboard-sources"
LOCK = ROOT / "scripts/keyboard-sources.lock.json"
NONE = 0xFFFFFFFF
MAGIC = b"TWLEX001"
LANGUAGES = ("en", "uk", "de", "es", "fr", "it", "pl", "pt", "ru", "cs", "hi", "nl", "sv")
REVISIONS = {
    "wooorm/dictionaries": "8cfea406b505e4d7df52d5a19bce525df98c54ab",
    "LibreOffice/dictionaries": "79195b017e6d70151337856c59e7d13d311d6630",
    "iDvel/rime-ice": "927e1cf1d3eeb9bf4be85e3f684dba4dd485b6f6",
    "rspeer/wordfreq": "912caf64b657478d1dff1138efdc078947d54bb1",
}


# Inflected languages need far more word forms than the shared budget: at 75k Ukrainian lacked
# everyday forms such as «нірвану», «зливаєте», «доїдеш» (owner's chat, 2026-12-06). See
# scripts/keyboard-build-README.md for the held-out measurement behind each value.
# Флективним мовам потрібно значно більше словоформ, ніж спільний бюджет.
LANGUAGE_LIMITS = {"uk": 260_000, "ru": 260_000, **{code: 150_000 for code in ("pl", "cs", "de", "it", "nl", "sv")}}

# A frequency list alone leaves holes: «верифікатор» is a correct word that neither wordfreq nor 15 million
# words of news contain (owner, 2026-12-30). These languages also take every word form of the corpus the
# spelling dictionary accepts, every headword of that dictionary at the lowest frequency, and the authored
# colloquial words of scripts/keyboard-words/<code>.txt.
# Частотний список лишає прогалини: «верифікатор» — правильне слово, якого немає ні у wordfreq, ні в 15 млн
# слів новин. Ці мови беруть ще всі форми з корпусу, які приймає правописний словник, усі його заголовні
# слова з найменшою частотою та авторські розмовні слова зі scripts/keyboard-words/<код>.txt.
EXTENDED = ("uk", "ru")
WORDS = ROOT / "scripts/keyboard-words"
COLLOQUIAL_FREQUENCY = 3000


def paradigm(code: str, word: str, kind: str) -> list[str]:
    """Regular declension of an authored colloquial noun. / Правильне відмінювання авторського розмовного іменника."""
    if kind == "v":
        return [word]
    velar = word[-1] in "гкхжшчщ"
    if code == "uk":
        if kind == "m":
            return [word] + [word + x for x in ("а", "у", "ом", "и", "ів", "ам", "ами", "ах", *(() if velar else ("і",)))]
        if kind == "mj":
            stem = word[:-1]
            return [word] + [stem + x for x in ("ю", "я", "єм", "ї", "їв", "ям", "ями", "ях")]
        if kind == "f":
            stem = word[:-1]
            return [word] + [stem + x for x in ("и", "і", "у", "ою", "ам", "ами", "ах")]
        if kind == "fk":
            stem = word[:-2]
            return [word] + [stem + x for x in ("ки", "ці", "ку", "кою", "ок", "кам", "ками", "ках")]
    if code == "ru":
        plural = "и" if velar else "ы"
        if kind == "m":
            return [word] + [word + x for x in ("а", "у", "ом", "е", plural, "ов", "ам", "ами", "ах")]
        if kind == "mj":
            stem = word[:-1]
            return [word] + [stem + x for x in ("я", "ю", "ем", "е", "и", "ев", "ям", "ями", "ях")]
        if kind == "f":
            stem = word[:-1]
            soft = "и" if stem[-1] in "гкхжшчщ" else "ы"
            return [word] + [stem + x for x in (soft, "е", "у", "ой", "ам", "ами", "ах")]
        if kind == "fk":
            stem = word[:-2]
            return [word] + [stem + x for x in ("ки", "ке", "ку", "кой", "ок", "кам", "ками", "ках")]
    raise ValueError(f"Unknown paradigm / Невідома парадигма: {code}:{word}:{kind}")


def colloquial_words(code: str) -> dict[str, int]:
    """Authored words with their frequency: the dictionary form of a paradigm leads its other forms.
    Авторські слова з частотою: словникова форма парадигми йде перед рештою її форм."""
    path = WORDS / f"{code}.txt"
    result: dict[str, int] = {}
    for line in path.read_text().splitlines() if path.exists() else []:
        if line.startswith("#"):
            continue
        for item in line.split():
            word, _, kind = item.partition(":")
            forms = paradigm(code, normalized(word), kind) if kind else [normalized(word)]
            for index, form in enumerate(forms):
                if not valid_word(form):
                    raise ValueError(f"Invalid colloquial word / Хибне розмовне слово: {code}:{form}")
                frequency = COLLOQUIAL_FREQUENCY + (500 if kind and index == 0 else -500 if kind else 0)
                result[form] = max(result.get(form, 0), frequency)
    return result


# Words of a used lemma get all their forms: «підказка» was known but «підказці» was not, so the strip read
# it as «під казці» (owner, 2026-12-30). A lemma counts as used when one of its forms reaches this frequency.
# Вживана лема отримує всі свої форми: «підказка» була відома, а «підказці» — ні, і смуга читала її як
# «під казці». Лема вважається вживаною, якщо одна з її форм має таку частоту.
USED_LEMMA_FREQUENCY = 2500
UNSEEN_FORM_GAP = 1600
# The frequency list of one language is polluted by text in the other: «только», «потому», «конечно» stood
# at Zipf 4+ in the Ukrainian pack. A word this much likelier in the neighbouring language keeps only the
# frequency it has in this language's own corpus.
# Частотний список однієї мови засмічений текстом іншою: «только», «потому», «конечно» мали Zipf 4+ в
# українському словнику. Слово, настільки ймовірніше в сусідній мові, зберігає лише частоту з корпусу своєї.
NEIGHBOUR = {"uk": "ru", "ru": "uk"}
NEIGHBOUR_LEAD = 0.7


def lemma_forms(code: str, aff: Path, dic: Path) -> list[list[str]]:
    """Every form of every headword, as Hunspell's unmunch expands them; cached beside the dictionary.
    Усі форми кожного заголовного слова, як їх розгортає unmunch із Hunspell; кешуються поруч зі словником."""
    cache = dic.parent / "forms.txt"
    if not cache.exists() or cache.stat().st_mtime < dic.stat().st_mtime:
        tool = shutil.which("unmunch")
        ensure(tool is not None, "unmunch (brew install hunspell) is required / Потрібен unmunch із Hunspell")
        with cache.open("wb") as output:
            subprocess.run([tool, str(dic), str(aff)], stdout=output, stderr=subprocess.DEVNULL, check=True)
    stems = [normalized(line.split("/")[0].split("\t")[0].strip()) for line in dic.read_text(encoding="utf-8").splitlines()[1:]]
    groups: list[list[str]] = []
    position = 0
    current = None
    for line in cache.read_text(encoding="utf-8", errors="ignore").splitlines():
        word = normalized(line.strip())
        for ahead in range(position, min(position + 3, len(stems))):
            if stems[ahead] == word:
                current = []
                groups.append(current)
                position = ahead + 1
                break
        if current is not None and valid_word(word):
            current.append(word)
    return groups


def corpus_words(code: str, corpus_dir: Path | None) -> dict[str, int]:
    """Word counts of the approved corpus as Zipf × 1000. / Частоти слів підтвердженого корпусу як Zipf × 1000."""
    corpus = corpus_dir / f"{code}.tar.gz" if corpus_dir else None
    if not corpus or not corpus.exists():
        return {}
    counts = collections.Counter()
    with tarfile.open(corpus, "r:gz") as archive:
        files = [x for x in archive.getmembers() if x.name.endswith("-words.txt")]
        ensure(len(files) == 1 and files[0].size < 100_000_000, f"Invalid corpus archive / Хибний корпус: {code}")
        stream = archive.extractfile(files[0])
        assert stream is not None
        for line in stream:
            parts = line.decode("utf-8").rstrip("\n").split("\t")
            if len(parts) >= 3 and parts[2].isdigit():
                counts[normalized(parts[1])] += int(parts[2])
    total = sum(counts.values())
    return {word: round(math.log10(count / total * 1e9) * 1000) for word, count in counts.items() if valid_word(word)}


def normalized(value: str) -> str:
    return unicodedata.normalize("NFC", value.lower()).replace("’", "'").replace("ʼ", "'")


def valid_word(word: str) -> bool:
    return 0 < len(word) <= 48 and unicodedata.category(word[0]).startswith("L") \
        and unicodedata.category(word[-1])[0] in "LM" \
        and all(unicodedata.category(c)[0] in "LM" or c in "'-" for c in word)


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def write_bytes(path: Path, data: bytes):
    temporary = path.with_name(path.name + ".tmp")
    temporary.write_bytes(data)
    temporary.replace(path)


def write_json(path: Path, value):
    write_bytes(path, (json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n").encode())


def ensure(condition: bool, message: str):
    if not condition:
        raise ValueError(message)


def validate_phrase_hints(seeds: dict):
    """Bound authored phrase data. / Обмежити власні підказки фраз."""
    for code, language in seeds.items():
        phrases = language.get("phrases", {})
        ensure(code in LANGUAGES and isinstance(phrases, dict) and len(phrases) <= 256,
               "Invalid phrase table / Хибна таблиця фраз")
        for phrase, words in phrases.items():
            parts = phrase.split(" ")
            ensure(1 <= len(parts) <= 2 and all(valid_word(word) for word in parts)
                   and phrase == normalized(phrase), "Invalid phrase context / Хибний контекст фрази")
            ensure(isinstance(words, list) and 1 <= len(words) <= 8
                   and all(isinstance(word, str) and valid_word(word) and word == normalized(word) for word in words)
                   and len(set(words)) == len(words), "Invalid phrase candidates / Хибні варіанти фрази")


def validate_phrase_vocabulary(seeds: dict):
    """Reject hints the shipped runtime would silently drop. / Відхилити підказки, які рушій непомітно відкине."""
    for code, language in seeds.items():
        wanted = {word.encode() for words in language.get("phrases", {}).values() for word in words}
        if not wanted:
            continue
        path = OUT / f"lexicon-{code}.twlx"
        ensure(path.is_file(), f"Build base pack first / Спершу зберіть базовий пакет: {code}")
        data = path.read_bytes()
        validate_pack(data)
        _, terms, _, records, strings, _ = struct.unpack_from("<6I", data, 8)
        for index in range(terms):
            offset, length, _ = struct.unpack_from("<3I", data, records + index * 12)
            wanted.discard(data[strings + offset:strings + offset + length])
            if not wanted:
                break
        ensure(not wanted, f"Phrase words missing from pack / Слів фрази немає у пакеті: {code}: "
               + ", ".join(word.decode() for word in sorted(wanted)))


def write_overrides(seeds: dict, manifest: dict):
    validate_phrase_hints(seeds)
    validate_phrase_vocabulary(seeds)
    path = OUT / "overrides.json"
    write_json(path, seeds)
    manifest["overrides"] = {"file": path.name, "sha256": digest(path.read_bytes())}
    manifest.setdefault("builder", {})["seed_sha256"] = digest((ROOT / "scripts/keyboard-seeds.json").read_bytes())


def raw_url(repo: str, path: str) -> str:
    return f"https://raw.githubusercontent.com/{repo}/{REVISIONS[repo]}/{path}"


class Sources:
    def __init__(self, record: bool):
        self.record = record
        self.lock = json.loads(LOCK.read_text()) if LOCK.exists() else {"revisions": REVISIONS, "files": {}}
        if self.lock["revisions"] != REVISIONS:
            raise ValueError("Source revision lock differs from builder. / Не збігається фіксація джерел.")

    def fetch(self, url: str, name: str, maximum: int = 30_000_000) -> Path:
        path = CACHE / name
        if not path.exists():
            request = urllib.request.Request(url, headers={"User-Agent": "Tacet-language-pack-builder/1"})
            with urllib.request.urlopen(request, timeout=120) as response:
                data = response.read(maximum + 1)
            if len(data) > maximum:
                raise ValueError(f"Source exceeds budget / Завелике джерело: {name}")
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        data = path.read_bytes()
        actual = {"url": url, "sha256": digest(data), "bytes": len(data)}
        expected = self.lock["files"].get(name)
        if expected != actual:
            if not self.record:
                raise ValueError(f"Unrecorded or changed source / Нове або змінене джерело: {name}; use --record-sources after review")
            self.lock["files"][name] = actual
        return path

    def save(self):
        if self.record:
            write_json(LOCK, self.lock)


class Hunspell:
    def __init__(self, aff: Path, dic: Path):
        library = ctypes.util.find_library("hunspell-1.7") or "/opt/homebrew/lib/libhunspell-1.7.dylib"
        self.lib = ctypes.CDLL(library)
        self.lib.Hunspell_create.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
        self.lib.Hunspell_create.restype = ctypes.c_void_p
        self.lib.Hunspell_spell.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        self.lib.Hunspell_spell.restype = ctypes.c_int
        self.lib.Hunspell_destroy.argtypes = [ctypes.c_void_p]
        self.handle = self.lib.Hunspell_create(str(aff).encode(), str(dic).encode())
        if not self.handle:
            raise ValueError("Hunspell failed to open dictionary. / Hunspell не відкрив словник.")

    def accepts(self, word: str) -> bool:
        return bool(self.lib.Hunspell_spell(self.handle, word.encode())
                    or self.lib.Hunspell_spell(self.handle, word.capitalize().encode()))

    def close(self):
        self.lib.Hunspell_destroy(self.handle)


def dictionary_sources(sources: Sources, code: str) -> tuple[Path, Path, list[Path]]:
    if code == "hi":
        repo, folder = "LibreOffice/dictionaries", "hi_IN"
        paths = [("hi_IN.aff", "index.aff"), ("hi_IN.dic", "index.dic"),
                 ("COPYING", "license"), ("Copyright", "copyright"), ("README_hi_IN.txt", "readme.txt")]
    else:
        repo, folder = "wooorm/dictionaries", "dictionaries/" + ("pt-PT" if code == "pt" else code)
        paths = [("index.aff", "index.aff"), ("index.dic", "index.dic"), ("license", "license"), ("readme.md", "readme.md")]
    def fetch(pair):
        src, dst = pair
        return sources.fetch(raw_url(repo, f"{folder}/{src}"), f"{code}/{dst}")
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as executor:
        files = list(executor.map(fetch, paths))
    licenses = OUT / "LICENSES"
    licenses.mkdir(parents=True, exist_ok=True)
    for file in files[2:]:
        (licenses / f"hunspell-{code}-{file.name}").write_bytes(file.read_bytes())
    return files[0], files[1], files


def make_pack(entries: dict[str, int]) -> tuple[bytes, dict]:
    """Frozen TWLEX001 format. / Незмінний формат TWLEX001."""
    terms = sorted(entries.items())
    children: list[dict[int, int]] = [{}]
    terminal, best = [NONE], [NONE]
    scalars = [0]
    for term_id, (word, score) in enumerate(terms):
        node = 0
        for scalar in map(ord, word):
            if scalar not in children[node]:
                children[node][scalar] = len(children)
                children.append({})
                terminal.append(NONE)
                best.append(NONE)
                scalars.append(scalar)
            node = children[node][scalar]
        terminal[node] = term_id
    for index in range(len(children) - 1, -1, -1):
        candidates = [best[x] for x in children[index].values()]
        if terminal[index] != NONE:
            candidates.append(terminal[index])
        best[index] = min(candidates, key=lambda t: (-terms[t][1], t))
    first, sibling = [NONE] * len(children), [NONE] * len(children)
    for index, mapping in enumerate(children):
        ordered = sorted(mapping.values(), key=lambda n: (-terms[best[n]][1], scalars[n]))
        if ordered:
            first[index] = ordered[0]
        for left, right in zip(ordered, ordered[1:]):
            sibling[left] = right
    nodes = b"".join(struct.pack("<IIIII", scalars[n], first[n], sibling[n], terminal[n], best[n]) for n in range(len(children)))
    strings, records = bytearray(), bytearray()
    for word, score in terms:
        encoded = word.encode()
        records += struct.pack("<III", len(strings), len(encoded), score)
        strings += encoded
    terms_offset = 32 + len(nodes)
    strings_offset = terms_offset + len(records)
    length = strings_offset + len(strings)
    header = MAGIC + struct.pack("<IIIIII", len(children), len(terms), 32, terms_offset, strings_offset, length)
    data = header + nodes + records + strings
    metadata = validate_pack(data)
    return data, metadata


def validate_pack(data: bytes) -> dict:
    if len(data) < 32 or data[:8] != MAGIC:
        raise ValueError("Invalid pack header. / Хибний заголовок пакета.")
    node_count, term_count, nodes, terms, strings, size = struct.unpack_from("<IIIIII", data, 8)
    ensure(nodes == 32 and terms == nodes + 20 * node_count, "Invalid node section / Хибна секція вузлів")
    ensure(strings == terms + 12 * term_count and size == len(data), "Invalid term section / Хибна секція слів")
    ensure(node_count > 1 and term_count > 0 and strings <= size, "Invalid section bounds / Хибні межі секцій")
    records = [struct.unpack_from("<III", data, terms + 12 * t) for t in range(term_count)]
    words = []
    for offset, length, score in records:
        ensure(strings + offset + length <= size and 0 < score <= 9000, "Invalid term record / Хибний запис слова")
        word = data[strings + offset:strings + offset + length].decode()
        ensure(word == normalized(word) and valid_word(word), "Invalid normalized word / Хибне нормалізоване слово")
        words.append(word)
    ensure(words == sorted(set(words)), "Duplicate or unsorted terms / Повторні або невпорядковані слова")
    visited, terminals = set(), set()
    stack = [(0, "")]
    node_values = [struct.unpack_from("<IIIII", data, nodes + 20 * n) for n in range(node_count)]
    subtree_best = [NONE] * node_count
    while stack:
        index, prefix = stack.pop()
        ensure(index not in visited and index < node_count, "Repeated or invalid node / Повторний або хибний вузол")
        visited.add(index)
        scalar, child, next_sibling, terminal, best = node_values[index]
        ensure(best < term_count, "Invalid subtree bound / Хибна межа піддерева")
        word = prefix + (chr(scalar) if index else "")
        if terminal != NONE:
            ensure(terminal < term_count and words[terminal] == word and terminal not in terminals,
                   "Invalid terminal / Хибний термінальний вузол")
            terminals.add(terminal)
        chain = set()
        while child != NONE:
            ensure(child < node_count and child not in chain, "Invalid child chain / Хибний ланцюжок нащадків")
            chain.add(child)
            stack.append((child, word))
            child = node_values[child][2]
    ensure(len(visited) == node_count and len(terminals) == term_count, "Unreachable records / Недосяжні записи")
    for index in range(node_count - 1, -1, -1):
        _, child, _, terminal, best = node_values[index]
        values = [terminal] if terminal != NONE else []
        while child != NONE:
            values.append(subtree_best[child])
            child = node_values[child][2]
        calculated = min(values, key=lambda t: (-records[t][2], t))
        ensure(best == calculated, "Incorrect subtree frequency bound / Хибна частотна межа піддерева")
        subtree_best[index] = best
    return {"terms": term_count, "nodes": node_count, "bytes": size, "sha256": digest(data)}


def build_context(code: str, vocabulary: dict[str, int], seed: dict, corpus_dir: Path | None) -> tuple[dict, dict]:
    counts = collections.Counter()
    triples = collections.Counter()
    provenance = {"kind": "authored seeds", "source": "scripts/keyboard-seeds.json"}
    corpus = corpus_dir / f"{code}.tar.gz" if corpus_dir else None
    if corpus and corpus.exists():
        import regex
        source = json.loads((corpus_dir / f"{code}.source.json").read_text())
        ensure(source["license"] == "CC-BY-4.0" and source["url"].startswith("https://downloads.wortschatz-leipzig.de/corpora/"),
               "Unapproved corpus source / Непідтверджене джерело корпусу")
        ensure(source["sha256"] == digest(corpus.read_bytes()), "Corpus checksum mismatch / Не збігається контрольна сума корпусу")
        with tarfile.open(corpus, "r:gz") as archive:
            files = [x for x in archive.getmembers() if x.name.endswith("-sentences.txt")]
            if len(files) != 1 or files[0].size > 400_000_000:
                raise ValueError(f"Invalid corpus archive / Хибний корпус: {code}")
            stream = archive.extractfile(files[0])
            assert stream is not None
            sentence_count = 0
            for line in stream:
                sentence_count += 1
                text = line.decode("utf-8").split("\t", 1)[-1]
                tokens = list(regex.finditer(r"\p{L}[\p{L}\p{M}'’ʼ-]*", text))
                words = [normalized(token.group()) for token in tokens]
                for i in range(2, len(words)):
                    a, b, c = words[i - 2:i + 1]
                    if a in vocabulary and b in vocabulary and c in vocabulary and \
                            text[tokens[i-2].end():tokens[i-1].start()].isspace() and \
                            text[tokens[i-1].end():tokens[i].start()].isspace():
                        triples[a, b, c] += 1
                for first, second in zip(words, words[1:]):
                    if first in vocabulary and second in vocabulary:
                        counts[(first, second)] += 1
        provenance = {"kind": "Leipzig corpus + authored seeds", **source,
                      "source_sha256": source["sha256"], "processed_sentences": sentence_count}
        del provenance["sha256"]
    for previous, following in seed.get("contexts", {}).items():
        for rank, word in enumerate(following):
            if previous in vocabulary and word in vocabulary:
                counts[(previous, word)] += max(2, 12 - rank)
    result = {}
    pairs = 0
    for (previous, word), count in sorted(counts.items(), key=lambda pair: (-pair[1], pair[0])):
        if count < 2:
            continue
        choices = result.setdefault(previous, [])
        if len(choices) < 12:
            choices.append({"word": word, "count": count})
            pairs += 1
            if pairs >= 80_000:
                break
    # Budgets (80k pairs, 12 per word, 16k phrases) were chosen on held-out typing:
    # 20k/4k → 80k/16k raised keystroke savings uk 33.5→33.7%, ru 30.3→30.8%, en 37.8→38.7%.
    # Leipzig 1M corpora (same series as the former 100K) fill this budget, 2.9–4.0 MB per language.
    # Against 100K at the same budget on a held-out tenth of 1M: keystroke savings +0.3…+1.0 points
    # in all 13 languages, next-word top-2 +0.2…+1.3 points (nl even over 10k words).
    # Корпуси 1M заповнюють той самий бюджет і на відкладених реченнях кращі за 100K в усіх 13 мовах.
    # Keep recurring three-word phrases within a fixed mobile resource budget.
    # Зберігаємо повторювані трислівні фрази в межах сталого обсягу мобільного словника.
    phrase_count = 0
    frequent = ((sequence, count) for sequence, count in triples.items() if count >= 4)
    for (a, b, word), count in sorted(frequent, key=lambda pair: (-pair[1], pair[0])):
        variants = result.setdefault(f"{a} {b}", [])
        if len(variants) < 3:
            variants.append({"word": word, "count": count})
            phrase_count += 1
            if phrase_count == 16_000:
                break
    return result, provenance


def build_language(sources: Sources, code: str, seed: dict, maximum: int, corpus_dir: Path | None) -> dict:
    import wordfreq
    aff, dic, files = dictionary_sources(sources, code)
    checker = Hunspell(aff, dic)
    entries = {}
    rejected = 0
    try:
        for raw in wordfreq.top_n_list(code, max(200_000, maximum * 2)):
            word = normalized(raw)
            if not valid_word(word) or word in entries:
                continue
            if not checker.accepts(word):
                rejected += 1
                continue
            entries[word] = max(1000, min(9000, round(wordfreq.zipf_frequency(raw, code) * 1000)))
            if len(entries) >= maximum:
                break
        legacy = ROOT / f"ios/Keyboard/Completions/completion-{code}.txt"
        # These new packs derive their lightweight fallback from the same validated list.
        # Нові пакети формують резервний словник із того самого перевіреного списку.
        if code in ("nl", "sv"):
            write_bytes(legacy, ("\n".join(list(entries)[:3000]) + "\n").encode())
        for word in map(normalized, legacy.read_text().splitlines()):
            if valid_word(word) and checker.accepts(word):
                entries.setdefault(word, max(1000, round(wordfreq.zipf_frequency(word, code) * 1000)))
        extended = {"frequency_list": len(entries)}
        if code in EXTENDED:
            corpus = corpus_words(code, corpus_dir)
            lowered = 0
            if corpus:
                for word, frequency in entries.items():
                    if frequency >= 2000 and wordfreq.zipf_frequency(word, NEIGHBOUR[code]) >= frequency / 1000 + NEIGHBOUR_LEAD:
                        own = max(1000, min(frequency, corpus.get(word, 1000)))
                        if own < frequency:
                            entries[word] = own
                            lowered += 1
            extended["neighbour_language_lowered"] = lowered
            for word, frequency in sorted(corpus.items()):
                # These forms rank below the whole frequency list (which starts near Zipf 1.2), in corpus
                # order among themselves; scripts/keyboard-morphology.py induces lemmas from the list only.
                # Ці форми стоять нижче за весь частотний список (він починається біля Zipf 1,2) і між
                # собою впорядковані за корпусом; морфологія виводить леми лише з частотного списку.
                if word not in entries and checker.accepts(word):
                    entries[word] = 1010 + max(0, min(180, (frequency - 1800) // 10))
            extended["corpus_forms"] = len(entries) - extended["frequency_list"]
            before = len(entries)
            for line in dic.read_text(encoding="utf-8").splitlines()[1:]:
                word = normalized(line.split("/")[0].split("\t")[0].strip())
                if valid_word(word) and word not in entries and checker.accepts(word):
                    entries[word] = 1000
            extended["dictionary_headwords"] = len(entries) - before
            before = len(entries)
            counted = dict(entries)
            unseen: list[str] = []
            for group in lemma_forms(code, aff, dic):
                best = max((counted.get(word, 0) for word in group), default=0)
                if best >= USED_LEMMA_FREQUENCY:
                    # A form nobody counted is still a form of a used word: ten times rarer than its
                    # most frequent form, not as rare as an unseen word.
                    # Форма, якої ніхто не порахував, — усе одно форма вживаного слова: удесятеро рідша
                    # за найчастішу його форму, а не така рідкісна, як небачене слово.
                    for word in group:
                        if word not in entries:
                            entries[word] = max(1005, best - UNSEEN_FORM_GAP)
                            unseen.append(word)
            extended["forms_of_used_lemmas"] = len(entries) - before
            # scripts/keyboard-morphology.py leaves these out: their frequency is assumed, not counted, and
            # with it «пошлы» made «пошел» a noun (gold test, 2026-12-30).
            # Морфологія їх не враховує: їхня частота припущена, а не порахована.
            write_bytes(OUT / f"unseen-forms-{code}.txt", ("\n".join(sorted(unseen)) + "\n").encode())
            before = len(entries)
            for word, frequency in colloquial_words(code).items():
                entries[word] = max(entries.get(word, 0), frequency, min(9000, round(wordfreq.zipf_frequency(word, code) * 1000)))
            extended["colloquial_words"] = len(entries) - before
        for raw in seed.get("words", []):
            word = normalized(raw)
            if not valid_word(word):
                raise ValueError(f"Invalid authored word / Хибне власне слово: {code}:{raw}")
            entries[word] = max(entries.get(word, 0), 4000)
        for raw in seed.get("replacements", {}).values():
            word = normalized(raw)
            if valid_word(word):
                entries.setdefault(word, max(3500, round(wordfreq.zipf_frequency(word, code) * 1000)))
    finally:
        checker.close()
    data, result = make_pack(entries)
    file = f"lexicon-{code}.twlx"
    write_bytes(OUT / file, data)
    context, context_source = build_context(code, entries, seed, corpus_dir)
    context_file = f"context-{code}.json"
    context_bytes = (json.dumps(context, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n").encode()
    write_bytes(OUT / context_file, context_bytes)
    if code in EXTENDED:
        result["extended"] = extended
    result.update({"file": file, "frequency": "Zipf × 1000; authored seed minimum 4.0", "rejected": rejected,
                   "source_files": [str(x.relative_to(CACHE)) for x in files],
                   "apostrophe_words": sum("'" in w for w in entries),
                   "context": {"file": context_file, "pairs": sum(map(len, context.values())), "sha256": digest(context_bytes), **context_source}})
    print(json.dumps({"language": code, **result}, ensure_ascii=False), flush=True)
    del entries
    gc.collect()
    return result


def build_pinyin(sources: Sources) -> dict:
    files = []
    for name in ("base.dict.yaml", "ext.dict.yaml"):
        files.append(sources.fetch(raw_url("iDvel/rime-ice", "cn_dicts/" + name), "rime/" + name, 25_000_000))
    license_file = sources.fetch(raw_url("iDvel/rime-ice", "LICENSE"), "rime/LICENSE")
    (OUT / "LICENSES/rime-ice-LICENSE").write_bytes(license_file.read_bytes())
    readme = sources.fetch(raw_url("iDvel/rime-ice", "README.md"), "rime/README.md")
    (OUT / "LICENSES/rime-ice-README.md").write_bytes(readme.read_bytes())
    for file in files:
        header = file.read_text().split("\n...\n", 1)[0]
        (OUT / "LICENSES" / ("rime-ice-" + file.name + "-header.txt")).write_text(header + "\n")
    table = collections.defaultdict(dict)
    for file in files:
        body = False
        for line in file.read_text().splitlines():
            if line == "...":
                body = True
                continue
            if not body or not line or line.startswith("#"):
                continue
            values = line.split("\t")
            if len(values) < 2:
                continue
            word, syllables = values[:2]
            key = syllables.replace(" ", "").replace("ü", "v").lower()
            if not 1 <= len(key) <= 32 or not re.fullmatch("[a-z]+", key) or not 1 <= len(word) <= 16:
                continue
            if not all("\u3400" <= c <= "\u9fff" or "\U00020000" <= c <= "\U0002ffff" for c in word):
                continue
            try:
                weight = int(values[2]) if len(values) > 2 else 1
            except ValueError:
                weight = 1
            table[key][word] = max(table[key].get(word, 0), weight)
    old_file = ROOT / "ios/Keyboard/Completions/pinyin-zh.txt"
    baseline = ROOT / "scripts/keyboard-pinyin-baseline.txt"
    # Preserve former common entries where upstream supplies them, then fill with weighted phrases.
    # Зберігаємо попередні поширені записи, наявні в джерелі, і додаємо частотні словосполучення.
    legacy = set()
    for line in baseline.read_text().splitlines():
        values = line.split("\t")
        if len(values) == 2 and values[1] in table.get(values[0], {}):
            legacy.add((values[0], values[1]))
    candidates = [(key, word, score) for key, words in table.items() for word, score in words.items()]
    candidates.sort(key=lambda item: ((item[0], item[1]) not in legacy, -item[2], len(item[1]), item[0], item[1]))
    selected = collections.defaultdict(dict)
    total = 0
    for key, word, score in candidates:
        if len(selected[key]) >= 16:
            continue
        selected[key][word] = score
        total += 1
        if total >= 80_000:
            break
    lines = []
    for key in sorted(selected):
        for word, _ in sorted(selected[key].items(), key=lambda item: (-item[1], item[0])):
            lines.append(key + "\t" + word)
    if len(lines) < 22_000:
        raise ValueError("Pinyin replacement would shrink coverage. / Піньїнь втратив би покриття.")
    data = ("\n".join(lines) + "\n").encode()
    write_bytes(old_file, data)
    return {"records": len(lines), "keys": len(selected), "bytes": len(data), "sha256": digest(data),
            "baseline_sha256": digest(baseline.read_bytes()),
            "record_limit": 80_000, "legacy_pairs_in_upstream": len(legacy),
            "source_files": [str(x.relative_to(CACHE)) for x in files], "license": "GPL-3.0-only"}


def archive_frequency_license(sources: Sources):
    """Keep legal context attached to native data. / Зберегти ліцензії разом із даними."""
    destination = OUT / "LICENSES"
    destination.mkdir(parents=True, exist_ok=True)
    for name in ("LICENSE.txt", "NOTICE.md", "README.md"):
        file = sources.fetch(raw_url("rspeer/wordfreq", name), "wordfreq/" + name)
        (destination / ("wordfreq-" + name)).write_bytes(file.read_bytes())
    distribution = importlib.metadata.distribution("wordfreq")
    metadata = distribution.read_text("METADATA")
    assert metadata is not None
    (destination / "wordfreq-3.1.1-METADATA.txt").write_text(metadata)
    import wordfreq
    data_dir = Path(wordfreq.__file__).parent / "data"
    source_data = {p.name: digest(p.read_bytes()) for p in sorted(data_dir.glob("*.msgpack.gz"))}
    if not source_data:
        raise ValueError("Missing wordfreq source data. / Відсутні вихідні дані wordfreq.")
    prior = sources.lock.get("wordfreq_data")
    if prior != source_data and not sources.record:
        raise ValueError("wordfreq data checksum mismatch. / Не збігаються контрольні суми wordfreq.")
    sources.lock["wordfreq_data"] = source_data
    for name, url in [("CC-BY-SA-4.0", "https://creativecommons.org/licenses/by-sa/4.0/legalcode.txt"),
                      ("CC-BY-4.0", "https://creativecommons.org/licenses/by/4.0/legalcode.txt")]:
        file = sources.fetch(url, "licenses/" + name + ".txt", 100_000)
        ensure(b"Attribution" in file.read_bytes(), "Unexpected license document / Неочікуваний документ ліцензії")
        (destination / (name + ".txt")).write_bytes(file.read_bytes())


def prepare_corpora(sources: Sources, languages: list[str]) -> Path:
    configuration = json.loads((ROOT / "scripts/keyboard-corpora.json").read_text())
    metadata = sources.fetch(configuration["metadata_url"], "leipzig-links.parquet")
    ensure(digest(metadata.read_bytes()) == configuration["metadata_sha256"], "Corpus index checksum mismatch / Змінився покажчик корпусів")
    def download(code: str):
        specification = configuration["languages"].get(code)
        if not specification:
            raise ValueError(f"No approved corpus / Немає підтвердженого корпусу: {code}")
        archive = sources.fetch(specification["url"], f"corpora/{code}.tar.gz", 400_000_000)
        source = {**specification, "license": configuration["corpus_license"],
                  "terms_url": configuration["terms_url"], "sha256": digest(archive.read_bytes())}
        write_json(archive.parent / f"{code}.source.json", source)
        print(json.dumps({"corpus": code, "data_id": specification["data_id"], "bytes": archive.stat().st_size}), flush=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as executor:
        list(executor.map(download, languages))
    return CACHE / "corpora"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--languages", nargs="+", choices=LANGUAGES, default=list(LANGUAGES))
    parser.add_argument("--limit", type=int, default=75_000)
    parser.add_argument("--record-sources", action="store_true")
    parser.add_argument("--pinyin", action="store_true")
    parser.add_argument("--pinyin-only", action="store_true")
    parser.add_argument("--corpus-dir", type=Path)
    parser.add_argument("--without-corpora", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--overrides-only", action="store_true")
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    manifest_path = OUT / "manifest.json"
    if args.overrides_only:
        ensure(not (args.check or args.pinyin or args.pinyin_only), "Conflicting build modes / Несумісні режими")
        manifest = json.loads(manifest_path.read_text())
        ensure(manifest.get("languages"), "Build base packs first / Спершу зберіть базові пакети")
        seeds = json.loads((ROOT / "scripts/keyboard-seeds.json").read_text())
        write_overrides(seeds, manifest)
        write_json(manifest_path, manifest)
        print(json.dumps({"updated_overrides": True, "phrase_contexts": sum(len(x.get("phrases", {})) for x in seeds.values())}))
        return
    if args.check:
        manifest = json.loads(manifest_path.read_text())
        seeds = json.loads((ROOT / "scripts/keyboard-seeds.json").read_text())
        validate_phrase_hints(seeds)
        validate_phrase_vocabulary(seeds)
        overrides = (OUT / "overrides.json").read_bytes()
        ensure(json.loads(overrides) == seeds, "Overrides differ from seeds / Підказки відрізняються від джерела")
        ensure(digest((ROOT / "scripts/keyboard-seeds.json").read_bytes()) == manifest["builder"]["seed_sha256"],
               "Seed checksum mismatch / Змінилася контрольна сума джерела")
        if "overrides" in manifest:
            ensure(digest(overrides) == manifest["overrides"]["sha256"], "Overrides checksum mismatch / Змінилися підказки")
        for code, expected in manifest["languages"].items():
            actual = validate_pack((OUT / expected["file"]).read_bytes())
            ensure(all(actual[key] == expected[key] for key in actual), f"Pack checksum/metadata mismatch / Змінився пакет: {code}")
            if "morphology" in expected:
                morphology = (OUT / expected["morphology"]["file"]).read_bytes()
                ensure(digest(morphology) == expected["morphology"]["sha256"],
                       f"Morphology checksum mismatch / Змінилася морфологія: {code}")
            if "agreement" in expected:
                agreement = (OUT / expected["agreement"]["file"]).read_bytes()
                ensure(digest(agreement) == expected["agreement"]["sha256"],
                       f"Agreement checksum mismatch / Змінилася модель узгодження: {code}")
            context = (OUT / expected["context"]["file"]).read_bytes()
            ensure(digest(context) == expected["context"]["sha256"], f"Context checksum mismatch / Змінився контекст: {code}")
            parsed = json.loads(context)
            pair_count = sum(map(len, parsed.values()))
            ensure(pair_count == expected["context"]["pairs"] and pair_count <= 96_000, f"Context count mismatch / Хибний обсяг контексту: {code}")
            for word, values in parsed.items():
                ensure(word == normalized(word) and 1 <= len(word.split(" ")) <= 2
                       and all(valid_word(token) for token in word.split(" ")) and len(values) <= (3 if " " in word else 12),
                       f"Invalid context key / Хибний ключ контексту: {code}")
                ensure(all(valid_word(x["word"]) and x["word"] == normalized(x["word"]) and x["count"] > 0 for x in values),
                       f"Invalid context candidate / Хибний варіант контексту: {code}")
        pinyin = manifest.get("pinyin")
        if pinyin:
            data = (ROOT / "ios/Keyboard/Completions/pinyin-zh.txt").read_bytes()
            ensure(digest(data) == pinyin["sha256"] and len(data) == pinyin["bytes"], "Pinyin checksum mismatch / Змінився піньїнь")
            rows = [line.split("\t") for line in data.decode().splitlines()]
            ensure(len(rows) == pinyin["records"] and len(rows) <= 80_000, "Invalid Pinyin count / Хибна кількість піньїню")
            ensure(all(len(row) == 2 and re.fullmatch("[a-z]{1,32}", row[0]) for row in rows), "Invalid Pinyin key / Хибний ключ піньїню")
            keys = collections.Counter(row[0] for row in rows)
            ensure(len(keys) == pinyin["keys"] and max(keys.values()) <= 16, "Invalid Pinyin candidates / Хибні варіанти піньїню")
        print(json.dumps({"verified_languages": len(manifest["languages"]), "verified_pinyin_records": pinyin["records"] if pinyin else 0, "format": "TWLEX001"}))
        return
    if importlib.metadata.version("wordfreq") != "3.1.1":
        raise ValueError("Build requires wordfreq3.1.1. / Потрібен wordfreq3.1.1.")
    if not 3000 <= args.limit <= 200_000 or not all(3000 <= x <= 400_000 for x in LANGUAGE_LIMITS.values()):
        raise ValueError("Dictionary budget out of range. / Хибний обсяг словника.")
    sources = Sources(args.record_sources)
    archive_frequency_license(sources)
    corpus_dir = args.corpus_dir
    if corpus_dir is None and not args.without_corpora and not args.pinyin_only:
        corpus_dir = prepare_corpora(sources, args.languages)
    seeds = json.loads((ROOT / "scripts/keyboard-seeds.json").read_text())
    manifest = json.loads(manifest_path.read_text()) if manifest_path.exists() else {"format": "TWLEX001", "languages": {}}
    try:
        for code in ([] if args.pinyin_only else args.languages):
            previous = manifest["languages"].get(code, {})
            manifest["languages"][code] = build_language(sources, code, seeds.get(code, {}),
                                                          LANGUAGE_LIMITS.get(code, args.limit), corpus_dir)
            # Agreement and morphology have their own builders; keep their provenance entries.
            # Узгодження й морфологія мають власні формувачі; зберігаємо їхні записи походження.
            for key in ("agreement", "morphology"):
                if key in previous:
                    manifest["languages"][code][key] = previous[key]
            sources.save()
            write_json(manifest_path, manifest)
        if args.pinyin or args.pinyin_only:
            manifest["pinyin"] = build_pinyin(sources)
        manifest["builder"] = {"version": 1, "wordfreq": "3.1.1", "seed_sha256": digest((ROOT / "scripts/keyboard-seeds.json").read_bytes()), "limit": args.limit}
        write_overrides(seeds, manifest)
        manifest["sources"] = sources.lock
        write_json(manifest_path, manifest)
    finally:
        sources.save()


if __name__ == "__main__":
    main()
