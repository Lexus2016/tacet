#!/usr/bin/env python3
"""Build per-language agreement models for keyboard suggestions.

For each language, count which word endings follow a frequent previous word (prepositions,
pronouns, auxiliaries) and which endings follow a previous word's own ending (adjective-noun
agreement). The keyboard uses these counts to prefer the inflected form that fits the context:
case after a preposition, person after a pronoun, gender/case after an adjective.

Будує моделі узгодження для підказок клавіатури: які закінчення йдуть після частих слів
(прийменників, займенників) і після закінчень попереднього слова. Клавіатура за цими
підрахунками віддає перевагу формі з правильним відмінком, особою чи родом.

Input: the CC-BY-4.0 Leipzig 100K news corpora recorded in manifest.json (agreement.corpus and
corpus_sha256), cached in .build/keyboard-sources/corpora-100K. The next-word context moved to the
1M corpora of the same series; agreement stays on 100K because the 1M build measured no better on
held-out text (top-2 from the stem at the shipped weight, e.g. uk .747 vs .734, ru .733 vs .713).
Вхід: корпуси Leipzig 100K, зафіксовані в manifest.json. Контекст перейшов на 1M тієї ж серії, а
узгодження лишається на 100K: на відкладеному тексті 1M не дав кращого результату.
Output: ios/Keyboard/Lexicons/agreement-<code>.json
"""
import collections
import hashlib
import json
import sys
import tarfile
import unicodedata
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CORPORA = ROOT / ".build/keyboard-sources/corpora-100K"
OUT = ROOT / "ios/Keyboard/Lexicons"
LANGUAGES = ["cs", "de", "en", "es", "fr", "hi", "it", "nl", "pl", "pt", "ru", "sv", "uk"]
SUFFIX = 2          # characters of the next word's ending / довжина закінчення
MIN_NEXT = 3        # shorter words are function words, not inflection targets
WORDS = 600         # previous words modelled by identity / слова-контексти за ідентичністю
ENDINGS = 800       # previous endings modelled / закінчення-контексти
PER_CONTEXT = 40    # endings kept per context / закінчень на контекст
# Ranking weight per language, chosen on a held-out tenth of each corpus (--holdout):
# share of true forms in the top two suggestions from the word stem, baseline -> weighted.
# Вага для кожної мови, обрана на відкладеній десятій частині корпусу (--holdout).
# uk .617->.725  ru .589->.727  pl .601->.690  cs .599->.696  de .809->.830  es .722->.822
# fr .751->.841  it .750->.831  pt .708->.794  sv .744->.792  en .798->.814  hi .791->.816
# nl .836->.828 (worse, disabled / гірше, вимкнено)
WEIGHTS = {"cs": 300, "de": 300, "en": 150, "es": 300, "fr": 300, "hi": 150, "it": 300,
           "nl": 0, "pl": 300, "pt": 300, "ru": 300, "sv": 300, "uk": 300}


def normalized(value: str) -> str:
    value = unicodedata.normalize("NFC", value.lower())
    return value.replace("’", "'").replace("ʼ", "'")


def ending(word: str) -> str | None:
    return word[-SUFFIX:] if len(word) >= MIN_NEXT else None


def build(code: str, holdout: Path | None = None) -> dict:
    import regex
    corpus = CORPORA / f"{code}.tar.gz"
    pinned = json.loads((OUT / "manifest.json").read_text())["languages"][code]["agreement"]
    source = {"url": pinned["corpus"], "license": pinned["license"], "sha256": pinned["corpus_sha256"]}
    if not corpus.exists():
        if not source["url"].startswith("https://downloads.wortschatz-leipzig.de/corpora/"):
            raise SystemExit(f"Unapproved corpus source / Непідтверджене джерело корпусу: {code}")
        request = urllib.request.Request(source["url"], headers={"User-Agent": "Tacet-language-pack-builder/1"})
        with urllib.request.urlopen(request, timeout=120) as response:
            downloaded = response.read(60_000_001)
        if len(downloaded) > 60_000_000:
            raise SystemExit(f"Corpus exceeds budget / Завеликий корпус: {code}")
        CORPORA.mkdir(parents=True, exist_ok=True)
        corpus.write_bytes(downloaded)
    data = corpus.read_bytes()
    if source["license"] != "CC-BY-4.0" or hashlib.sha256(data).hexdigest() != source["sha256"]:
        raise SystemExit(f"Unapproved or changed corpus / Непідтверджений корпус: {code}")
    by_word: dict[str, collections.Counter] = collections.defaultdict(collections.Counter)
    by_ending: dict[str, collections.Counter] = collections.defaultdict(collections.Counter)
    sentences = 0
    held = []
    with tarfile.open(corpus, "r:gz") as archive:
        member = next(x for x in archive.getmembers() if x.name.endswith("-sentences.txt"))
        stream = archive.extractfile(member)
        assert stream is not None
        for line in stream:
            sentences += 1
            text = line.decode("utf-8").split("\t", 1)[-1]
            # Evaluation mode keeps every tenth sentence out of the model.
            # У режимі оцінки кожне десяте речення не потрапляє до моделі.
            if holdout is not None and sentences % 10 == 0:
                held.append(text)
                continue
            tokens = list(regex.finditer(r"\p{L}[\p{L}\p{M}'’ʼ-]*", text))
            for left, right in zip(tokens, tokens[1:]):
                # Agreement holds inside a clause; punctuation between words breaks it.
                # Узгодження діє в межах фрази; розділовий знак між словами його перериває.
                if not text[left.end():right.start()].isspace():
                    continue
                previous, word = normalized(left.group()), normalized(right.group())
                suffix = ending(word)
                if suffix is None:
                    continue
                by_word[previous][suffix] += 1
                if (previous_ending := ending(previous)) is not None:
                    by_ending[previous_ending][suffix] += 1

    def table(counters: dict[str, collections.Counter], limit: int) -> dict:
        ranked = sorted(counters.items(), key=lambda pair: (-sum(pair[1].values()), pair[0]))[:limit]
        result = {}
        for key, counter in ranked:
            total = sum(counter.values())
            kept = {suffix: count for suffix, count in counter.most_common(PER_CONTEXT) if count >= 3}
            if total >= 50 and kept:
                result[key] = {"total": total, "endings": kept}
        return result

    if holdout is not None:
        holdout.write_text("\n".join(held) + "\n")
    return {
        "version": 1,
        "weight": WEIGHTS[code],
        "suffix": SUFFIX,
        "minimum_length": MIN_NEXT,
        "source": {"corpus": source["url"], "license": "CC-BY-4.0", "sha256": source["sha256"],
                   "processed_sentences": sentences},
        "words": table(by_word, WORDS),
        "endings": table(by_ending, ENDINGS),
    }


def main():
    arguments = sys.argv[1:]
    evaluation = None
    if arguments[:1] == ["--holdout"]:
        evaluation = Path(arguments[1])
        evaluation.mkdir(parents=True, exist_ok=True)
        arguments = arguments[2:]
    for code in arguments or LANGUAGES:
        model = build(code, evaluation / f"{code}.txt" if evaluation else None)
        path = (evaluation or OUT) / f"agreement-{code}.json"
        data = (json.dumps(model, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n").encode()
        path.write_bytes(data)
        if evaluation is None:
            # Record provenance beside the context model built from the same corpus.
            # Записуємо походження поруч із контекстною моделлю з того самого корпусу.
            manifest_path = OUT / "manifest.json"
            manifest = json.loads(manifest_path.read_text())
            source = model["source"]
            manifest["languages"][code]["agreement"] = {
                "file": path.name, "sha256": hashlib.sha256(data).hexdigest(), "weight": model["weight"],
                "builder": "scripts/keyboard-agreement.py", "words": len(model["words"]),
                "endings": len(model["endings"]), "corpus": source["corpus"], "license": source["license"],
                "corpus_sha256": source["sha256"], "processed_sentences": source["processed_sentences"]}
            manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
        print(code, len(model["words"]), len(model["endings"]), len(data))


if __name__ == "__main__":
    main()
