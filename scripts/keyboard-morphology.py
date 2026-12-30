#!/usr/bin/env python3
"""Build Ukrainian and Russian morphology models for keyboard suggestions.

The grammar is authored here: declension and conjugation paradigms, prepositions with the cases
they govern, subject pronouns, possessives and demonstratives. Lemmas are induced only from word
forms already shipped in lexicon-<code>.twlx: a stem is accepted for a paradigm when enough of its
forms are in the lexicon. No third-party morphological dictionary or affix rules are used.

Граматику написано тут: парадигми відмінювання й дієвідмінювання, прийменники з відмінками,
займенники-підмети, присвійні та вказівні слова. Леми виводяться лише з форм, які вже є в
lexicon-<code>.twlx: основа належить парадигмі, якщо достатньо її форм є в лексиконі.
Сторонні морфологічні словники чи правила афіксів не використовуються.

Output: ios/Keyboard/Lexicons/morphology-<code>.json
"""
import collections
import hashlib
import json
import re
import struct
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LEXICONS = ROOT / "ios/Keyboard/Lexicons"
CASES = ["nom", "gen", "dat", "acc", "ins", "loc", "voc"]
HARD = "бвгґдзклмнпрстфх"
VOWELS_UK = "аеєиіїоуюя"
VOWELS_RU = "аеиоуыэюяё"


def fold(word: str) -> str:
    word = unicodedata.normalize("NFC", word.lower()).replace("’", "'").replace("ʼ", "'")
    return word.replace("ё", "е")


def read_lexicon(code: str) -> dict[str, int]:
    data = (LEXICONS / f"lexicon-{code}.twlx").read_bytes()
    _, terms, _, table, strings, _ = struct.unpack("<6I", data[8:32])
    words: dict[str, int] = {}
    for index in range(terms):
        offset, length, frequency = struct.unpack("<3I", data[table + index * 12:table + index * 12 + 12])
        key = fold(data[strings + offset:strings + offset + length].decode())
        words[key] = max(words.get(key, 0), frequency)
    return words


# Tag: part of speech | case | number | gender | person | tense
# Тег: частина мови | відмінок | число | рід | особа | час
def tag(pos="", case="", number="", gender="", person="", tense="") -> str:
    return "|".join([pos, case, number, gender, person, tense])


class Paradigm:
    def __init__(self, pid: str, pos: str, stem: str, slots: list[tuple[str, str, str]], minimum=3):
        self.id, self.pos, self.stem, self.slots, self.minimum = pid, pos, re.compile(stem), slots, minimum


def endings(spec: str) -> list[tuple[str, str]]:
    """'а|n:ь|m:і|-' → [(variant, ending)]; '-' is the empty ending.
    n: nominative stem (alternations), m: stem with velar mutation, d: stem without its last letter."""
    result = []
    for item in spec.split("|"):
        variant, ending = item.split(":", 1) if ":" in item else ("", item)
        result.append((variant, "" if ending == "-" else ending))
    return result


def noun(pid, gender, stem, singular, plural):
    slots = []
    for number, table in (("sg", singular), ("pl", plural)):
        for case in CASES:
            spec = table.get(case)
            if spec is None:
                continue
            # Accusative of animate/inanimate nouns equals the genitive/nominative: tag both.
            # Знахідний живих/неживих збігається з родовим/називним: позначаємо обидва.
            sources = [table[s[1:]] for s in spec.split("|")] if spec.startswith("=") else [spec]
            for source in sources:
                for variant, ending in endings(source):
                    slots.append((variant, ending, tag("N", case, number, gender if number == "sg" else "")))
    return Paradigm(pid, "N", stem, slots)


def adjective(pid, stem, table):
    slots = []
    for gender, cases in table.items():
        number, kind = ("pl", "") if gender == "pl" else ("sg", gender)
        for case, spec in cases.items():
            sources = [cases[s[1:]] for s in spec.split("|")] if spec.startswith("=") else [spec]
            for source in sources:
                for variant, ending in endings(source):
                    slots.append((variant, ending, tag("A", case, number, kind)))
    return Paradigm(pid, "A", stem, slots, minimum=4)


PERSONS = [("1", "sg"), ("2", "sg"), ("3", "sg"), ("1", "pl"), ("2", "pl"), ("3", "pl")]


def present(pid, stem, specs, tense="pres"):
    slots = [(variant, ending, tag("V", "", number, "", person, tense))
             for (person, number), spec in zip(PERSONS, specs) for variant, ending in endings(spec)]
    return Paradigm(pid, "V", stem, slots)


def past(pid, stem, specs, infinitive):
    slots = []
    for (number, gender), spec in zip([("sg", "m"), ("sg", "f"), ("sg", "n"), ("pl", "")], specs):
        for variant, ending in endings(spec):
            slots.append((variant, ending, tag("V", "", number, gender, "", "past")))
    for variant, ending in endings(infinitive) if infinitive != "-" else []:
        slots.append((variant, ending, tag("V", "", "", "", "", "inf")))
    return Paradigm(pid, "V", stem, slots)


def reflexive(paradigm: Paradigm, language: str) -> Paradigm:
    vowels = VOWELS_UK if language == "uk" else VOWELS_RU
    slots = []
    for variant, ending, label in paradigm.slots:
        if language == "uk":
            base = ending + "ть" if ending in ("є", "е") else ending
            forms = [base + "ся"] + ([base + "сь"] if base[-1:] in vowels else [])
        else:
            forms = [ending + ("сь" if ending[-1:] in vowels else "ся")]
            if ending in ("ет", "ит"):
                forms = [ending + "ся"]
        slots += [(variant, form, label) for form in forms]
    return Paradigm(paradigm.id + "R", "V", paradigm.stem.pattern, slots)


C = f"[{HARD}ц]$"
UK_PARADIGMS = [
    noun("uFa", "f", f"[{HARD}ц]$", dict(nom="а", gen="и", dat="m:і", acc="у", ins="ою", loc="m:і", voc="о"),
         dict(nom="и", gen="n:-", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("uFah", "f", "[жчшщ]$", dict(nom="а", gen="і", dat="і", acc="у", ins="ею", loc="і", voc="е|о"),
         dict(nom="і", gen="-", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("uFja", "f", f"[{HARD}цжчшщ]$", dict(nom="я", gen="і", dat="і", acc="ю", ins="ею", loc="і", voc="е|ю"),
         dict(nom="і", gen="n:ь|-", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("uFvja", "f", "[аеєіїоуюя]$", dict(nom="я", gen="ї", dat="ї", acc="ю", ins="єю", loc="ї", voc="є"),
         dict(nom="ї", gen="й", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("uFc", "f", f"[{HARD}цжчшщ]$", dict(nom="n:ь|n:-", gen="і", dat="і", acc="n:ь|n:-", ins="n:ю", loc="і", voc="е"),
         dict(nom="і", gen="ей", dat="ям|ам", acc="=nom|=gen", ins="ями|ами", loc="ях|ах")),
    noun("uMh", "m", f"[{HARD}ц]$", dict(nom="n:-", gen="а|у", dat="у|ові", acc="=nom|=gen", ins="ом", loc="m:і|у|ові", voc="е|у"),
         dict(nom="и", gen="ів", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("uMin", "m", "[ая]н$", dict(nom="ин", gen="ина", dat="инові|ину", acc="ина", ins="ином", loc="инові|ині"),
         dict(nom="и", gen="-", dat="ам", acc="-", ins="ами", loc="ах")),
    noun("uMhu", "m", "[жчшщ]$", dict(nom="n:-", gen="а|у", dat="у|еві", acc="=nom|=gen", ins="ем", loc="і|у|еві", voc="е"),
         dict(nom="і", gen="ів", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("uMs", "m", f"[{HARD}ц]$", dict(nom="n:ь", gen="я|ю", dat="ю|еві", acc="=nom|=gen", ins="ем", loc="і|ю|еві", voc="ю|е"),
         dict(nom="і", gen="ів", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("uMr", "m", "р$", dict(nom="n:-", gen="я", dat="ю|еві", acc="=nom|=gen", ins="ем", loc="і|ю|еві", voc="ю|е"),
         dict(nom="і", gen="ів", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("uMj", "m", "[аеєіїоуюя]$", dict(nom="й", gen="я|ю", dat="ю|єві", acc="=nom|=gen", ins="єм", loc="ї|ю|єві", voc="ю"),
         dict(nom="ї", gen="їв", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("uNo", "n", f"[{HARD}цжчшщ]$", dict(nom="о", gen="а", dat="у", acc="о", ins="ом", loc="m:і|у", voc="о"),
         dict(nom="а", gen="n:-", dat="ам", acc="а", ins="ами", loc="ах")),
    noun("uNes", "n", f"[{HARD}ц]$", dict(nom="е", gen="я", dat="ю", acc="е", ins="ем", loc="і", voc="е"),
         dict(nom="я", gen="ів|ь", dat="ям", acc="я", ins="ями", loc="ях")),
    noun("uNeh", "n", "[жчшщ]$", dict(nom="е", gen="а", dat="у", acc="е", ins="ем", loc="і", voc="е"),
         dict(nom="а", gen="-", dat="ам", acc="а", ins="ами", loc="ах")),
    noun("uNja", "n", f"[{HARD}цжчшщ']$", dict(nom="я", gen="я", dat="ю", acc="я", ins="ям", loc="і|ю", voc="я"),
         dict(nom="я", gen="-", dat="ям", acc="я", ins="ями", loc="ях")),
    adjective("uAh", f"[{HARD}цжчшщ]$", {
        "m": dict(nom="ий", gen="ого", dat="ому", acc="=nom|=gen", ins="им", loc="ому|ім"),
        "f": dict(nom="а", gen="ої", dat="ій", acc="у", ins="ою", loc="ій"),
        "n": dict(nom="е", gen="ого", dat="ому", acc="е", ins="им", loc="ому|ім"),
        "pl": dict(nom="і", gen="их", dat="им", acc="=nom|=gen", ins="ими", loc="их")}),
    adjective("uAs", f"[{HARD}ц]$", {
        "m": dict(nom="ій", gen="ього", dat="ьому", acc="=nom|=gen", ins="ім", loc="ьому|ім"),
        "f": dict(nom="я", gen="ьої", dat="ій", acc="ю", ins="ьою", loc="ій"),
        "n": dict(nom="є", gen="ього", dat="ьому", acc="є", ins="ім", loc="ьому|ім"),
        "pl": dict(nom="і", gen="іх", dat="ім", acc="=nom|=gen", ins="іми", loc="іх")}),
    present("uVev", "[аеєіїоуюя]$", ["ю", "єш", "є", "ємо", "єте", "ють"]),
    present("uVec", f"[{HARD}цжчшщ]$", ["у|ю", "еш", "е", "емо", "ете", "уть|ють"]),
    present("uVi", f"[{HARD}цжчшщ]$", ["у|ю", "иш", "ить", "имо", "ите", "ять|ать"]),
    present("uViv", "[аеєіїоуюя]$", ["ю", "їш", "їть", "їмо", "їте", "ять"]),
    past("uVp", "[аеєиіїоуюя]$", ["в", "ла", "ло", "ли"], "ти|ть"),
    past("uVpl", "[^аеєиіїоуюя]л$", ["d:ов", "а", "о", "и"], "-"),
    present("uVf", "[аеєиіїоуюя]$", ["тиму", "тимеш", "тиме", "тимемо", "тимете", "тимуть"], tense="fut"),
]
UK_PARADIGMS += [reflexive(p, "uk") for p in UK_PARADIGMS if p.pos == "V" and p.id != "uVf"]

RH = "бвдзлмнпрстф"
RU_PARADIGMS = [
    noun("rFa", "f", f"[{RH}]$", dict(nom="а", gen="ы", dat="е", acc="у", ins="ой|ою", loc="е"),
         dict(nom="ы", gen="n:-", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("rFav", "f", "[гкх]$", dict(nom="а", gen="и", dat="е", acc="у", ins="ой|ою", loc="е"),
         dict(nom="и", gen="n:-", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("rFah", "f", "[жшчщ]$", dict(nom="а", gen="и", dat="е", acc="у", ins="ей|ой|ею|ою", loc="е"),
         dict(nom="и", gen="-|ей", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("rFac", "f", "ц$", dict(nom="а", gen="ы", dat="е", acc="у", ins="ей|ой", loc="е"),
         dict(nom="ы", gen="-", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("rFja", "f", f"[{RH}гкхжшчщц]$", dict(nom="я", gen="и", dat="е", acc="ю", ins="ей|ею", loc="е"),
         dict(nom="и", gen="n:ь|ей", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("rFija", "f", "и$", dict(nom="я", gen="и", dat="и", acc="ю", ins="ей", loc="и"),
         dict(nom="и", gen="й", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("rFs", "f", f"[{RH}гкхжшчщц]$", dict(nom="n:ь", gen="и", dat="и", acc="n:ь", ins="ью", loc="и"),
         dict(nom="и", gen="ей", dat="ям|ам", acc="=nom|=gen", ins="ями|ами", loc="ях|ах")),
    noun("rMh", "m", f"[{RH}]$", dict(nom="n:-", gen="а|у", dat="у", acc="=nom|=gen", ins="ом", loc="е|у"),
         dict(nom="ы", gen="ов", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("rMv", "m", "[гкх]$", dict(nom="n:-", gen="а|у", dat="у", acc="=nom|=gen", ins="ом", loc="е|у"),
         dict(nom="и", gen="ов", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("rMin", "m", "[ая]н$", dict(nom="ин", gen="ина", dat="ину", acc="ина", ins="ином", loc="ине"),
         dict(nom="е", gen="-", dat="ам", acc="-", ins="ами", loc="ах")),
    noun("rMhu", "m", "[жшчщ]$", dict(nom="n:-", gen="а", dat="у", acc="=nom|=gen", ins="ом|ем", loc="е"),
         dict(nom="и", gen="ей", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("rMc", "m", "ц$", dict(nom="n:-", gen="а", dat="у", acc="=nom|=gen", ins="ом|ем", loc="е"),
         dict(nom="ы", gen="ов|ев", dat="ам", acc="=nom|=gen", ins="ами", loc="ах")),
    noun("rMs", "m", f"[{RH}гкхжшчщц]$", dict(nom="n:ь", gen="я", dat="ю", acc="=nom|=gen", ins="ем", loc="е"),
         dict(nom="и", gen="ей", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("rMj", "m", "[аеоуэюя]$", dict(nom="й", gen="я", dat="ю", acc="=nom|=gen", ins="ем", loc="е|ю"),
         dict(nom="и", gen="ев", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("rMij", "m", "и$", dict(nom="й", gen="я", dat="ю", acc="=nom|=gen", ins="ем", loc="и"),
         dict(nom="и", gen="ев", dat="ям", acc="=nom|=gen", ins="ями", loc="ях")),
    noun("rNo", "n", f"[{RH}гкхжшчщц]$", dict(nom="о", gen="а", dat="у", acc="о", ins="ом", loc="е"),
         dict(nom="а", gen="n:-", dat="ам", acc="а", ins="ами", loc="ах")),
    noun("rNes", "n", f"[{RH}]$", dict(nom="е", gen="я", dat="ю", acc="е", ins="ем", loc="е"),
         dict(nom="я", gen="ей", dat="ям", acc="я", ins="ями", loc="ях")),
    noun("rNeh", "n", "[жшчщц]$", dict(nom="е", gen="а", dat="у", acc="е", ins="ем", loc="е"),
         dict(nom="а", gen="-", dat="ам", acc="а", ins="ами", loc="ах")),
    noun("rNie", "n", "и$", dict(nom="е", gen="я", dat="ю", acc="е", ins="ем", loc="и"),
         dict(nom="я", gen="й", dat="ям", acc="я", ins="ями", loc="ях")),
    adjective("rAh", f"[{RH}]$", {
        "m": dict(nom="ый|ой", gen="ого", dat="ому", acc="=nom|=gen", ins="ым", loc="ом"),
        "f": dict(nom="ая", gen="ой", dat="ой", acc="ую", ins="ой|ою", loc="ой"),
        "n": dict(nom="ое", gen="ого", dat="ому", acc="ое", ins="ым", loc="ом"),
        "pl": dict(nom="ые", gen="ых", dat="ым", acc="=nom|=gen", ins="ыми", loc="ых")}),
    adjective("rAv", "[гкх]$", {
        "m": dict(nom="ий|ой", gen="ого", dat="ому", acc="=nom|=gen", ins="им", loc="ом"),
        "f": dict(nom="ая", gen="ой", dat="ой", acc="ую", ins="ой|ою", loc="ой"),
        "n": dict(nom="ое", gen="ого", dat="ому", acc="ое", ins="им", loc="ом"),
        "pl": dict(nom="ие", gen="их", dat="им", acc="=nom|=gen", ins="ими", loc="их")}),
    adjective("rAhu", "[жшчщ]$", {
        "m": dict(nom="ий|ой", gen="его|ого", dat="ему|ому", acc="=nom|=gen", ins="им", loc="ем|ом"),
        "f": dict(nom="ая", gen="ей|ой", dat="ей|ой", acc="ую", ins="ей|ой|ею|ою", loc="ей|ой"),
        "n": dict(nom="ее|ое", gen="его|ого", dat="ему|ому", acc="ее|ое", ins="им", loc="ем|ом"),
        "pl": dict(nom="ие", gen="их", dat="им", acc="=nom|=gen", ins="ими", loc="их")}),
    adjective("rAs", "[нлр]$", {
        "m": dict(nom="ий", gen="его", dat="ему", acc="=nom|=gen", ins="им", loc="ем"),
        "f": dict(nom="яя", gen="ей", dat="ей", acc="юю", ins="ей|ею", loc="ей"),
        "n": dict(nom="ее", gen="его", dat="ему", acc="ее", ins="им", loc="ем"),
        "pl": dict(nom="ие", gen="их", dat="им", acc="=nom|=gen", ins="ими", loc="их")}),
    present("rVev", "[аеиоуыэюя]$", ["ю", "ешь", "ет", "ем", "ете", "ют"]),
    present("rVec", f"[{RH}гкхжшчщц]$", ["у|ю", "ешь", "ет", "ем", "ете", "ут|ют"]),
    present("rVi", f"[{RH}гкхжшчщц]$", ["у|ю", "ишь", "ит", "им", "ите", "ят|ат"]),
    present("rViv", "[аеиоуыэюя]$", ["ю", "ишь", "ит", "им", "ите", "ят"]),
    past("rVp", "[аеиоуыэюя]$", ["л", "ла", "ло", "ли"], "ть"),
    past("rVpl", "[^аеиоуыэюя]л$", ["d:ел", "а", "о", "и"], "-"),
]
RU_PARADIGMS += [reflexive(p, "ru") for p in RU_PARADIGMS if p.pos == "V"]


def declined(stems: list[str], forms: dict[str, list[str]]) -> dict[str, list[str]]:
    """Expand a closed-class table written with a '*' stem placeholder for each stem."""
    table: dict[str, list[str]] = collections.defaultdict(list)
    for stem in stems:
        for pattern, labels in forms.items():
            for form in pattern.split("|"):
                table[fold(form.replace("*", stem))] += labels
    return table


def adjective_labels(spec: dict[str, str]) -> dict[str, list[str]]:
    """{'m.nom': 'мій', ...} → form → tags, with animate accusatives tagged as in nouns."""
    result: dict[str, list[str]] = collections.defaultdict(list)
    for key, forms in spec.items():
        gender, case = key.split(".")
        number, kind = ("pl", "") if gender == "pl" else ("sg", gender)
        cases = [case] + (["acc"] if case in ("nom", "gen") and gender in ("m", "pl")
                          or case == "nom" and gender == "n" else [])
        # Masculine oblique forms serve the neuter too (мого життя, этого места).
        # Непрямі форми чоловічого роду слугують і середньому.
        kinds = [kind, "n"] if gender == "m" and case != "nom" else [kind]
        for form in forms.split("|"):
            result[form] += [tag("A", c, number, k) for c in cases for k in kinds]
    return result


def possessive_uk(m):
    return adjective_labels({
        "m.nom": m, "m.gen": "*го", "m.dat": "*єму", "m.ins": "*їм", "m.loc": "*єму|*їм",
        "f.nom": "*я", "f.gen": "*єї", "f.dat": "*їй", "f.acc": "*ю", "f.ins": "*єю", "f.loc": "*їй",
        "n.nom": "*є", "pl.nom": "*ї", "pl.gen": "*їх", "pl.dat": "*їм", "pl.ins": "*їми", "pl.loc": "*їх"})


def pronouns(spec: dict[str, str]) -> dict[str, list[str]]:
    result: dict[str, list[str]] = collections.defaultdict(list)
    for forms, cases in spec.items():
        for form in forms.split("|"):
            result[fold(form)] += [tag("P", case) for case in cases.split(",")]
    return result


def nouns(spec: dict[str, str]) -> dict[str, list[str]]:
    result: dict[str, list[str]] = collections.defaultdict(list)
    for forms, slots in spec.items():
        for form in forms.split("|"):
            result[form] += [tag("N", *slot.split(".")) for slot in slots.split(",")]
    return result


def numerals(spec: dict[str, str]) -> dict[str, list[str]]:
    """'одному': 'm.dat|m.loc' → adjective-like tags; masculine oblique forms serve the neuter too."""
    result: dict[str, list[str]] = collections.defaultdict(list)
    for forms, slots in spec.items():
        for slot in slots.split("|"):
            gender, case = slot.split(".")
            number, kind = ("pl", "") if gender == "pl" else ("sg", gender)
            cases = [case] + (["acc"] if case == "nom" and gender in ("m", "n", "pl") or
                              case == "gen" and gender in ("m", "pl") else [])
            kinds = [kind, "n"] if gender == "m" and case != "nom" else [kind]
            for form in forms.split("|"):
                result[form] += [tag("A", c, number, k) for c in cases for k in kinds]
    return result


def merge(*tables) -> dict[str, list[str]]:
    result: dict[str, list[str]] = collections.defaultdict(list)
    for table in tables:
        for form, labels in table.items():
            result[fold(form)] += [label for label in labels if label not in result[fold(form)]]
    return dict(result)


UK_CLOSED = merge(
    declined(["мо"], possessive_uk("мій")), declined(["тво"], possessive_uk("твій")),
    declined(["сво"], possessive_uk("свій")),
    declined(["наш", "ваш"], adjective_labels({
        "m.nom": "*", "m.gen": "*ого", "m.dat": "*ому", "m.ins": "*им", "m.loc": "*ому|*ім",
        "f.nom": "*а", "f.gen": "*ої", "f.dat": "*ій", "f.acc": "*у", "f.ins": "*ою", "f.loc": "*ій",
        "n.nom": "*е", "pl.nom": "*і", "pl.gen": "*их", "pl.dat": "*им", "pl.ins": "*ими", "pl.loc": "*их"})),
    adjective_labels({"m.nom": "цей", "m.gen": "цього", "m.dat": "цьому", "m.ins": "цим", "m.loc": "цьому|цім",
                      "f.nom": "ця", "f.gen": "цієї", "f.dat": "цій", "f.acc": "цю", "f.ins": "цією", "f.loc": "цій",
                      "n.nom": "це", "pl.nom": "ці", "pl.gen": "цих", "pl.dat": "цим", "pl.ins": "цими", "pl.loc": "цих"}),
    adjective_labels({"m.nom": "той", "m.gen": "того", "m.dat": "тому", "m.ins": "тим", "m.loc": "тому|тім",
                      "f.nom": "та", "f.gen": "тієї|тої", "f.dat": "тій", "f.acc": "ту", "f.ins": "тією|тою", "f.loc": "тій",
                      "n.nom": "те", "pl.nom": "ті", "pl.gen": "тих", "pl.dat": "тим", "pl.ins": "тими", "pl.loc": "тих"}),
    adjective_labels({"m.nom": "весь|увесь", "m.gen": "всього|усього", "m.dat": "всьому|усьому", "m.ins": "всім|усім",
                      "m.loc": "всьому|усьому|всім", "f.nom": "вся|уся", "f.gen": "всієї|усієї", "f.dat": "всій|усій",
                      "f.acc": "всю|усю", "f.ins": "всією|усією", "f.loc": "всій|усій", "n.nom": "все|усе",
                      "pl.nom": "всі|усі", "pl.gen": "всіх|усіх", "pl.dat": "всім|усім", "pl.ins": "всіма|усіма",
                      "pl.loc": "всіх|усіх"}),
    nouns({"ім'я": "nom.sg,acc.sg", "імені": "gen.sg,dat.sg,loc.sg", "ім'ям": "ins.sg", "імена": "nom.pl,acc.pl",
           "імен": "gen.pl", "іменам": "dat.pl", "іменами": "ins.pl", "іменах": "loc.pl",
           "люди": "nom.pl", "людей": "gen.pl,acc.pl", "людям": "dat.pl", "людьми": "ins.pl", "людях": "loc.pl",
           "діти": "nom.pl", "дітей": "gen.pl,acc.pl", "дітям": "dat.pl", "дітьми": "ins.pl", "дітях": "loc.pl"}),
    numerals({"один": "m.nom", "одного": "m.gen", "одному": "m.dat|m.loc", "одним": "m.ins|pl.dat",
              "однім": "m.loc", "одна": "f.nom", "однієї|одної": "f.gen", "одній": "f.dat|f.loc", "одну": "f.acc",
              "однією|одною": "f.ins", "одне|одно": "n.nom", "одні": "pl.nom", "одних": "pl.gen|pl.loc",
              "одними": "pl.ins"}),
    pronouns({"два|дві|три|чотири|п'ять|шість|сім|вісім|дев'ять|десять": "nom,acc",
              "двох|трьох|чотирьох": "gen,loc,acc", "двом|трьом|чотирьом": "dat", "двома|трьома|чотирма": "ins",
              "п'яти|шести|семи|восьми|дев'яти|десяти|п'ятьох|шістьох|сімох|вісьмох|дев'ятьох|десятьох": "gen,dat,loc",
              "п'ятьма|шістьма|сьома|вісьма|дев'ятьма|десятьма": "ins",
              "я|ти|він|вона|воно|ми|ви|вони": "nom", "це|те|то": "nom,acc",
              "його|її|їх|їхній": "nom,gen,dat,acc,ins,loc"}),
    pronouns({"мене|тебе|себе": "gen,acc", "мені|тобі|собі": "dat,loc", "мною|тобою|собою": "ins",
              "нього|неї": "gen,acc", "йому|їй": "dat", "ним|нею|ними": "ins", "ньому|ній": "loc",
              "нас|вас|них": "gen,acc,loc", "нам|вам|їм": "dat", "нами|вами": "ins"}),
)

RU_CLOSED = merge(
    declined(["мо", "тво", "сво"], adjective_labels({
        "m.nom": "*й", "m.gen": "*его", "m.dat": "*ему", "m.ins": "*им", "m.loc": "*ем",
        "f.nom": "*я", "f.gen": "*ей", "f.dat": "*ей", "f.acc": "*ю", "f.ins": "*ей|*ею", "f.loc": "*ей",
        "n.nom": "*е", "pl.nom": "*и", "pl.gen": "*их", "pl.dat": "*им", "pl.ins": "*ими", "pl.loc": "*их"})),
    declined(["наш", "ваш"], adjective_labels({
        "m.nom": "*", "m.gen": "*его", "m.dat": "*ему", "m.ins": "*им", "m.loc": "*ем",
        "f.nom": "*а", "f.gen": "*ей", "f.dat": "*ей", "f.acc": "*у", "f.ins": "*ей|*ею", "f.loc": "*ей",
        "n.nom": "*е", "pl.nom": "*и", "pl.gen": "*их", "pl.dat": "*им", "pl.ins": "*ими", "pl.loc": "*их"})),
    adjective_labels({"m.nom": "этот", "m.gen": "этого", "m.dat": "этому", "m.ins": "этим", "m.loc": "этом",
                      "f.nom": "эта", "f.gen": "этой", "f.dat": "этой", "f.acc": "эту", "f.ins": "этой|этою", "f.loc": "этой",
                      "n.nom": "это", "pl.nom": "эти", "pl.gen": "этих", "pl.dat": "этим", "pl.ins": "этими", "pl.loc": "этих"}),
    adjective_labels({"m.nom": "тот", "m.gen": "того", "m.dat": "тому", "m.ins": "тем", "m.loc": "том",
                      "f.nom": "та", "f.gen": "той", "f.dat": "той", "f.acc": "ту", "f.ins": "той|тою", "f.loc": "той",
                      "n.nom": "то", "pl.nom": "те", "pl.gen": "тех", "pl.dat": "тем", "pl.ins": "теми", "pl.loc": "тех"}),
    adjective_labels({"m.nom": "весь", "m.gen": "всего", "m.dat": "всему", "m.ins": "всем", "m.loc": "всем",
                      "f.nom": "вся", "f.gen": "всей", "f.dat": "всей", "f.acc": "всю", "f.ins": "всей|всею", "f.loc": "всей",
                      "n.nom": "все", "pl.nom": "все", "pl.gen": "всех", "pl.dat": "всем", "pl.ins": "всеми", "pl.loc": "всех"}),
    nouns({"имя|время": "nom.sg,acc.sg", "имени|времени": "gen.sg,dat.sg,loc.sg", "именем|временем": "ins.sg",
           "имена|времена": "nom.pl,acc.pl", "имен|времен": "gen.pl", "именам|временам": "dat.pl",
           "именами|временами": "ins.pl", "именах|временах": "loc.pl",
           "люди": "nom.pl", "людей": "gen.pl,acc.pl", "людям": "dat.pl", "людьми": "ins.pl", "людях": "loc.pl",
           "дети": "nom.pl", "детей": "gen.pl,acc.pl", "детям": "dat.pl", "детьми": "ins.pl", "детях": "loc.pl"}),
    numerals({"один": "m.nom", "одного": "m.gen", "одному": "m.dat", "одним": "m.ins|pl.dat", "одном": "m.loc",
              "одна": "f.nom", "одной": "f.gen|f.dat|f.ins|f.loc", "одну": "f.acc", "одною": "f.ins",
              "одно": "n.nom", "одни": "pl.nom", "одних": "pl.gen|pl.loc", "одними": "pl.ins"}),
    pronouns({"два|две|три|четыре|пять|шесть|семь|восемь|девять|десять": "nom,acc",
              "двух|трех|четырех": "gen,loc,acc", "двум|трем|четырем": "dat", "двумя|тремя|четырьмя": "ins",
              "пяти|шести|семи|восьми|девяти|десяти": "gen,dat,loc",
              "пятью|шестью|семью|восемью|девятью|десятью": "ins",
              "я|ты|он|она|оно|мы|вы|они": "nom", "это|то": "nom,acc",
              "его|ее|их": "nom,gen,dat,acc,ins,loc"}),
    pronouns({"меня|тебя|себя": "gen,acc", "мне|тебе|себе": "dat,loc", "мной|мною|тобой|тобою|собой|собою": "ins",
              "него|нее": "gen,acc", "нему": "dat", "ним|ней|нею|ними": "ins", "нем|ней": "loc", "ней": "dat",
              "нас|вас|них": "gen,acc,loc", "нам|вам|ним": "dat", "нами|вами": "ins"}),
)

UK_GOVERNMENT = {
    "до": "gen", "від": "gen", "без": "gen", "для": "gen", "біля": "gen", "після": "gen", "коло": "gen",
    "серед": "gen", "навколо": "gen", "замість": "gen", "крім": "gen", "окрім": "gen", "проти": "gen",
    "протягом": "gen", "щодо": "gen", "із-за": "gen", "з-за": "gen", "з-під": "gen", "посеред": "gen",
    "з": "gen,ins,acc", "із": "gen,ins", "зі": "gen,ins", "зо": "gen,ins",
    "у": "gen,loc,acc", "в": "gen,loc,acc", "уві": "loc,acc", "на": "loc,acc", "по": "loc,acc,dat",
    "о": "loc,acc", "об": "loc,acc", "при": "loc", "про": "acc", "через": "acc", "крізь": "acc",
    "попри": "acc", "за": "ins,acc,gen", "під": "ins,acc", "піді": "ins,acc", "над": "ins", "наді": "ins",
    "перед": "ins", "переді": "ins", "між": "ins,gen", "поміж": "ins,gen", "понад": "acc,ins", "поза": "ins,acc",
}
RU_GOVERNMENT = {
    "без": "gen", "для": "gen", "до": "gen", "из": "gen", "от": "gen", "у": "gen", "около": "gen", "после": "gen",
    "вокруг": "gen", "кроме": "gen", "среди": "gen", "возле": "gen", "против": "gen", "из-за": "gen",
    "из-под": "gen", "мимо": "gen", "вместо": "gen", "изо": "gen", "ото": "gen", "безо": "gen",
    "в": "loc,acc", "во": "loc,acc", "на": "loc,acc", "о": "loc,acc", "об": "loc,acc", "обо": "loc,acc",
    "при": "loc", "с": "gen,ins,acc", "со": "gen,ins", "к": "dat", "ко": "dat", "по": "dat,loc,acc",
    "благодаря": "dat", "согласно": "dat", "навстречу": "dat", "про": "acc", "через": "acc", "сквозь": "acc",
    "за": "ins,acc", "под": "ins,acc", "подо": "ins,acc", "над": "ins", "надо": "ins", "перед": "ins",
    "передо": "ins", "между": "ins",
}
UK_SUBJECTS = {"я": ("1", "sg", ""), "ти": ("2", "sg", ""), "він": ("3", "sg", "m"), "вона": ("3", "sg", "f"),
               "воно": ("3", "sg", "n"), "ми": ("1", "pl", ""), "ви": ("2", "pl", ""), "вони": ("3", "pl", "")}
RU_SUBJECTS = {"я": ("1", "sg", ""), "ты": ("2", "sg", ""), "он": ("3", "sg", "m"), "она": ("3", "sg", "f"),
               "оно": ("3", "sg", "n"), "мы": ("1", "pl", ""), "вы": ("2", "pl", ""), "они": ("3", "pl", "")}
# Neuter/plural demonstratives that usually stand alone («це добре», «все гаразд»): not modifiers.
# Вказівні слова, що зазвичай стоять самостійно: не вважаються означеннями.
UK_STANDALONE = ["це", "те", "все", "усе", "то", "та", "тому", "тим", "того", "одне", "саме"]
RU_STANDALONE = ["это", "то", "все", "те", "та", "тем", "тому", "того", "всего", "одно"]
# Conjunctions and particles never take part in agreement, whatever they resemble.
# Сполучники й частки не беруть участі в узгодженні, хоч би на що вони були схожі.
UK_FUNCTION = ["і", "й", "та", "а", "але", "або", "чи", "що", "як", "ні", "не", "ж", "же", "бо", "ще", "вже",
               "так", "тут", "там", "де", "коли", "якщо", "щоб", "аби", "лише", "тільки", "навіть", "теж", "також"]
RU_FUNCTION = ["и", "а", "но", "или", "что", "как", "не", "ни", "же", "бы", "так", "тут", "там", "где", "когда",
               "если", "чтобы", "чем", "лишь", "только", "даже", "тоже", "также", "уже", "еще"]

LANGUAGE = {
    "uk": (UK_PARADIGMS, UK_CLOSED, UK_GOVERNMENT, UK_SUBJECTS, UK_STANDALONE, UK_FUNCTION),
    "ru": (RU_PARADIGMS, RU_CLOSED, RU_GOVERNMENT, RU_SUBJECTS, RU_STANDALONE, RU_FUNCTION),
}


# Words that count things, with the case and number of the noun counted. Ukrainian «два квитки» is a
# nominative plural, Russian «два билета» a genitive singular; from five on both take the genitive plural.
# An empty number leaves it open (багато часу, багато справ).
# Слова, що рахують, із відмінком і числом іменника: «два квитки» — називний множини, російське
# «два билета» — родовий однини; від п'яти обидві мови беруть родовий множини.
def counted(one: str, few: str, many: str, some: str, few_rule: tuple[str, str]) -> dict[str, list[str]]:
    table = {word: ["nom,acc", "sg"] for word in one.split()}
    table.update({word: list(few_rule) for word in few.split()})
    table.update({word: ["gen", "pl"] for word in many.split()})
    table.update({word: ["gen", ""] for word in some.split()})
    return table


COUNTED = {
    "uk": counted("один одна одне одну", "два дві три чотири обидва обидві",
                  "п'ять шість сім вісім дев'ять десять одинадцять дванадцять тринадцять чотирнадцять п'ятнадцять "
                  "шістнадцять сімнадцять вісімнадцять дев'ятнадцять двадцять тридцять сорок п'ятдесят шістдесят "
                  "сімдесят вісімдесят дев'яносто сто двісті триста тисяча кілька декілька кількох пару десяток",
                  "багато мало скільки стільки чимало безліч більшість трохи немає нема", ("nom,acc", "pl")),
    "ru": counted("один одна одно одну", "два две три четыре оба обе полтора",
                  "пять шесть семь восемь девять десять одиннадцать двенадцать тринадцать четырнадцать пятнадцать "
                  "шестнадцать семнадцать восемнадцать девятнадцать двадцать тридцать сорок пятьдесят шестьдесят "
                  "семьдесят восемьдесят девяносто сто двести триста тысяча несколько пару десяток",
                  "много мало сколько столько немало множество большинство немного нет", ("gen", "sg")),
}

# Words that take a verb in the infinitive (хочу поїхати, треба зробити, буду чекати).
# Слова, після яких дієслово стоїть в інфінітиві.
INFINITIVE_AFTER = {
    "uk": ("треба потрібно можна варто слід необхідно неможливо хочу хочеш хоче хочемо хочете хочуть хотів хотіла "
           "хотіли хотілося хочеться можу можеш може можемо можете можуть міг могла могли зможу зможеш зможе "
           "зможемо зможете зможуть мушу мусиш мусить мусимо мусите мусять повинен повинна повинні маю маєш "
           "буду будеш буде будемо будете будуть вмію вмієш вміє вміємо вмієте вміють люблю любиш любить "
           "збираюся збираюсь збираєшся збирається планую плануєш планує плануємо почав почала почали почну "
           "почнемо встиг встигла встигли встигну спробую спробуй спробуйте намагаюся намагаюсь забув забула "
           "забули пора час готовий готова готові").split(),
    "ru": ("надо нужно можно стоит следует необходимо невозможно нельзя хочу хочешь хочет хотим хотите хотят "
           "хотел хотела хотели хотелось хочется могу можешь может можем можете могут мог могла могли смогу "
           "сможешь сможет сможем сможете смогут должен должна должны буду будешь будет будем будете будут "
           "умею умеешь умеет умеем умеете умеют люблю любишь любит собираюсь собираешься собирается планирую "
           "планируешь планирует планируем начал начала начали начну начнём успел успела успели успею "
           "попробую попробуй попробуйте пытаюсь забыл забыла забыли пора готов готова готовы").split(),
}

# The extension keeps every lemma in memory (about 360 bytes each, measured 2026-12-30), so only the
# lemmas whose forms are used most are kept.
# Розширення тримає кожну лему в пам'яті (близько 360 байтів на лему), тож лишаються найуживаніші.
LEMMA_LIMIT = {"uk": 36_000, "ru": 26_000}
# Russian is induced from its 75,000 most frequent forms, the size of its former list: with more forms
# «друг» lost its noun readings to the adjective «другой» and «пошел» gained a noun reading (gold tests,
# 2026-12-30).
# Російська виводиться з 75 000 найчастіших форм — обсягу колишнього списку: з більшою кількістю форм
# «друг» втрачав розбори іменника, а «пошел» набував розбору іменника.
INDUCTION_FLOOR = {"uk": 1200, "ru": 1200}
INDUCTION_LIMIT = {"ru": 75_000}
UNSEEN_EXCLUDED = {"ru"}


def position(label: str) -> str:
    pos, case, number, _, person, tense = label.split("|")
    return "|".join([case, number, person, tense])


def mutate(stem: str, language: str) -> str:
    if language != "uk" or not stem:
        return stem
    return stem[:-1] + {"г": "з", "к": "ц", "х": "с"}.get(stem[-1], stem[-1])


def nominatives(stem: str, language: str) -> list[str]:
    """Candidate nominative stems for alternations: стол→стіл, ноч→ніч, дн→ден, сн→сон."""
    vowels = VOWELS_UK if language == "uk" else VOWELS_RU
    options = [stem]
    if language == "uk":
        for index in range(len(stem) - 1, -1, -1):
            if stem[index] in vowels:
                if stem[index] in "ое":
                    options.append(stem[:index] + "і" + stem[index + 1:])
                break
    if len(stem) >= 2 and stem[-1] not in vowels and stem[-2] not in vowels:
        options += [stem[:-1] + vowel + stem[-1] for vowel in "ео"]
    return options


def forms_of(paradigm: Paradigm, stem: str, nominative: str, language: str) -> list[tuple[int, str]]:
    result = []
    for index, (variant, ending, _) in enumerate(paradigm.slots):
        base = (nominative if variant == "n" else mutate(stem, language) if variant == "m"
                else stem[:-1] if variant == "d" else stem)
        result.append((index, base + ending))
    return result


def induce(code: str, lexicon: dict[str, int], paradigms: list[Paradigm], closed: dict) -> list[dict]:
    by_ending: dict[str, list[Paradigm]] = collections.defaultdict(list)
    for paradigm in paradigms:
        for variant, ending, _ in paradigm.slots:
            if variant == "" and paradigm not in by_ending[ending]:
                by_ending[ending].append(paradigm)
    longest = max(len(ending) for ending in by_ending)
    claims: set[tuple[str, str]] = set()
    lookup = {paradigm.id: paradigm for paradigm in paradigms}
    for word in lexicon:
        if word in closed or len(word) < 3:
            continue
        for size in range(0, min(longest, len(word) - 2) + 1):
            stem = word[:len(word) - size] if size else word
            for paradigm in by_ending.get(word[len(word) - size:] if size else "", []):
                if paradigm.stem.search(stem):
                    claims.add((stem, paradigm.id))
    accepted = []
    for stem, pid in claims:
        paradigm = lookup[pid]
        best = None
        for nominative in nominatives(stem, code) if any(v == "n" for v, _, _ in paradigm.slots) else [stem]:
            # Vocative forms are rare in the lexicon and mostly homographs: never evidence.
            # Кличні форми рідкісні й здебільшого збігаються з іншими словами: не доказ.
            generated = [(index, form) for index, form in forms_of(paradigm, stem, nominative, code)
                         if "|voc|" not in paradigm.slots[index][2]]
            present = {form for _, form in generated if form in lexicon and form not in closed}
            if best is None or len(present) > len(best[1]):
                best = (nominative, present, generated)
        nominative, present, generated = best
        labels = {paradigm.slots[index][2] for index, form in generated if form in present}
        # Distinct cases (nouns, adjectives) or persons/tenses (verbs) seen in the lexicon.
        # Різні відмінки (іменники, прикметники) чи особи/часи (дієслова), наявні в лексиконі.
        kinds = {label.split("|")[1] or label.split("|")[4] + label.split("|")[5] + label.split("|")[3] for label in labels}
        if len(present) < paradigm.minimum or len(kinds) < 2:
            continue
        # Forms the claim accounts for when judging overlaps, vocatives included (мамо belongs to мама).
        # Форми, які пояснює лема, для порівняння перекриттів — разом із кличними (мамо належить мамі).
        covered = present | {form for index, form in forms_of(paradigm, stem, nominative, code)
                             if form in lexicon and "|voc|" in paradigm.slots[index][2]}
        exceptions = {index: form for index, form in generated
                      if form != stem + paradigm.slots[index][1] and form in present}
        # One form may fill several positions and alternative endings add forms; the smaller of the
        # two counts measures real evidence. Ties go to the paradigm with the more frequent
        # dictionary form (nominative singular / masculine), which is usually the lemma's commonest.
        # Одна форма може займати кілька позицій, а варіанти закінчень додають форм; доказом є менше
        # з двох чисел. За рівності перемагає парадигма з частішою словниковою формою.
        # Grammatical positions (case/person, number, tense) the paradigm predicts but the lexicon lacks.
        # Граматичні позиції, які парадигма передбачає, але яких немає в лексиконі.
        missing = len({position(paradigm.slots[index][2]) for index, _ in generated}
                      - {position(label) for label in labels})
        # The dictionary form (nominative singular, masculine for adjectives) must exist for a noun or
        # adjective reading to be preferred: it rules out phantom paradigms built from another lemma.
        # Словникова форма (називний однини) має існувати, щоб розбір іменника чи прикметника мав
        # перевагу: це відсікає примарні парадигми, складені з форм іншої леми.
        top = max((lexicon[form] for form in present), default=0)
        heads = [lexicon[form] for index, form in generated if form in present and lexicon[form] >= top - 1_500
                 and paradigm.slots[index][2].split("|")[1:4] in (["nom", "sg", "m"], ["nom", "sg", "f"], ["nom", "sg", "n"])
                 and (paradigm.pos == "N" or paradigm.slots[index][2].split("|")[3] == "m")]
        if paradigm.pos in ("N", "A") and not heads:
            continue
        form_labels: dict[str, set[str]] = collections.defaultdict(set)
        for index, form in generated:
            if form in present:
                form_labels[form].add(position(paradigm.slots[index][2]))
        accepted.append(dict(stem=stem, paradigm=pid, present=present, covered=covered, exceptions=exceptions,
                             form_labels=form_labels, positions=len({position(paradigm.slots[index][2])
                                                                     for index, _ in generated}),
                             head=max(heads, default=0), weight=sum(lexicon[form] for form in present)))

    def score(claim, forms):
        """Evidence from `forms`: positions they fill, capped by their count, minus unfilled positions."""
        filled = set().union(*(claim["form_labels"][form] for form in forms)) if forms else set()
        return (2 * min(len(filled), len(forms)) - (claim["positions"] - len(filled)), claim["head"], claim["weight"])

    group = lambda claim: "V" if lookup[claim["paradigm"]].pos == "V" else "NA"
    owners: dict[str, list[int]] = collections.defaultdict(list)
    for index, claim in enumerate(accepted):
        claim["score"] = score(claim, claim["present"])
        for form in claim["covered"]:
            owners[form].append(index)

    def rivals(index):
        claim = accepted[index]
        return {other for form in claim["present"] for other in owners[form]
                if other != index and group(accepted[other]) == group(claim)}

    # Forms that a stronger rival also explains are not evidence (другой belongs to the adjective, so it
    # cannot make «друга» a feminine noun). Then a claim is dropped when stronger rivals explain all of its
    # forms and more. Homonyms (робота/робот, дно/день) and undecidable pairs keep both lemmas: an extra
    # reading only makes the verdict more cautious.
    # Форми, які пояснює сильніша лема, не є доказом («другой» належить прикметнику). Потім лему
    # відкидаємо, якщо сильніші пояснюють усі її форми й ще інші. Омоніми й нерозрізненні пари
    # зберігають обидві леми: зайвий розбір лише робить вердикт обережнішим.
    for index, claim in enumerate(accepted):
        # Only a decisively stronger rival (3+ points) claims shared forms; close rivals compete on equal terms.
        # Спільні форми забирає лише явно сильніша лема (на 3+ бали); близькі конкурують на рівних.
        shared = set().union(*(accepted[other]["covered"] for other in rivals(index)
                               if accepted[other]["score"][0] >= claim["score"][0] + 3)) if rivals(index) else set()
        claim["effective"] = score(claim, claim["present"] - shared)
    def beats(left, right):
        # A one-point lead is noise (one genitive plural can fill two positions); then the more
        # frequent dictionary form decides.
        # Перевага в один бал — шум; тоді вирішує частіша словникова форма.
        if abs(left[0] - right[0]) <= 1:
            return (left[1], left[2]) > (right[1], right[2])
        return left[0] > right[0]

    kept = []
    for index, claim in enumerate(accepted):
        stronger = [other for other in rivals(index) if beats(accepted[other]["effective"], claim["effective"])]
        explained = set().union(*(accepted[other]["covered"] for other in stronger)) if stronger else set()
        if claim["present"] - explained or not explained - claim["present"]:
            kept.append(claim)
    # Across parts of speech a claim falls only when one other lemma covers all of its forms and more
    # (пошло/пошла/пошел are the verb's past, not a neuter noun); стали/сталь keep both.
    # Між частинами мови лему відкидаємо, лише якщо інша покриває всі її форми й ще інші.
    owners = collections.defaultdict(list)
    for index, claim in enumerate(kept):
        for form in claim["covered"]:
            owners[form].append(index)
    survivors = []
    for index, claim in enumerate(kept):
        others = {other for form in claim["present"] for other in owners[form] if other != index}
        if not any(group(kept[other]) != group(claim) and claim["present"] <= kept[other]["covered"]
                   and len(kept[other]["present"]) > len(claim["present"]) for other in others):
            survivors.append(claim)
    return survivors


def build(code: str) -> dict:
    paradigms, closed, government, subjects, standalone, function = LANGUAGE[code]
    # Prepositions and function words are closed with no readings: never analysed as inflections.
    # Прийменники й службові слова — закриті без розборів: їх не розбираємо як форми.
    closed = {**{fold(word): [] for word in list(government) + function}, **closed}
    for word in function:
        closed[fold(word)] = []
    # Lemmas are induced from the frequency list and authored words only. The rare corpus forms and
    # dictionary headwords below Zipf 1.2 complete paradigms that do not exist («мама» read as the
    # genitive of a masculine «мам», measured 2026-12-30).
    # Леми виводяться лише з частотного списку й авторських слів: рідкісні форми корпусу та заголовні
    # слова нижче Zipf 1,2 добудовують парадигми, яких не існує («мама» як родовий від «мам»).
    # Forms the pack builder added with an assumed frequency are not evidence of a paradigm.
    # Форми, які збирач словника додав із припущеною частотою, не є доказом парадигми.
    unseen_path = LEXICONS / f"unseen-forms-{code}.txt"
    # Ukrainian keeps them: they come from the spelling dictionary's own paradigms and complete lemmas
    # («підказка» needs «підказці» for its к→ц forms). Russian drops them: «пошлы» made «пошел» a noun.
    # Українська їх лишає: вони походять із парадигм правописного словника й доповнюють леми
    # («підказка» потребує «підказці» для форм із к→ц). Російська відкидає: «пошлы» робило «пошел» іменником.
    unseen = set(map(fold, unseen_path.read_text().split())) if unseen_path.exists() and code in UNSEEN_EXCLUDED else set()
    lexicon = {word: frequency for word, frequency in read_lexicon(code).items()
               if frequency >= INDUCTION_FLOOR[code] and word not in unseen}
    if code in INDUCTION_LIMIT:
        lexicon = dict(sorted(lexicon.items(), key=lambda pair: (-pair[1], pair[0]))[:INDUCTION_LIMIT[code]])
    lemmas = induce(code, lexicon, paradigms, closed)
    lemmas = sorted(lemmas, key=lambda claim: (-claim["weight"], claim["stem"], claim["paradigm"]))[:LEMMA_LIMIT[code]]
    used = sorted({claim["paradigm"] for claim in lemmas})
    tags = sorted({label for paradigm in paradigms for _, _, label in paradigm.slots}
                  | {label for labels in closed.values() for label in labels})
    tag_index = {label: index for index, label in enumerate(tags)}
    return {
        "version": 1,
        "language": code,
        # Rank adjustment per verdict, chosen on the held-out tenth of the Leipzig corpus: true form in
        # the top two from the stem after a governing word uk .811->.827, ru .807->.837 (weights
        # 400-600 tie, 800+ lower). Revisiting a word: right form among two offered uk .677->.881,
        # ru .747->.900 (statistical sibling search -> lemma forms that fit).
        # Поправка рейтингу на вердикт, обрана на відкладеній десятій частині корпусу Leipzig.
        "weight": 600,
        "tags": tags,
        # Vocative slots are kept as -1 so slot indices (exceptions) stay stable; they are not readings.
        # Кличні позиції позначено -1, щоб індекси винятків не зсувались; розборами вони не є.
        "paradigms": {p.id: [[ending, -1 if "|voc|" in label else tag_index[label]] for _, ending, label in p.slots]
                      for p in paradigms if p.id in used},
        "lemmas": sorted(
            [claim["stem"], claim["paradigm"]] + [[index, form] for index, form in sorted(claim["exceptions"].items())]
            for claim in lemmas),
        "closed": {form: sorted(tag_index[label] for label in labels) for form, labels in sorted(closed.items())},
        "government": {word: cases.split(",") for word, cases in sorted(government.items())},
        "subjects": {word: list(value) for word, value in sorted(subjects.items())},
        "standalone": sorted(standalone),
        "counted": {fold(word): value for word, value in sorted(COUNTED[code].items())},
        "infinitive_after": sorted(fold(word) for word in INFINITIVE_AFTER[code]),
    }


class Analyser:
    """Python twin of KeyboardMorphology.swift, for evaluation and the Swift parity fixture.
    Python-двійник KeyboardMorphology.swift для оцінки й тесту відповідності."""

    def __init__(self, model: dict):
        self.tags = [label.split("|") for label in model["tags"]]
        self.paradigms = model["paradigms"]
        self.endings: dict[str, list[tuple[str, int]]] = collections.defaultdict(list)
        for pid, slots in self.paradigms.items():
            for index, (ending, label) in enumerate(slots):
                if label >= 0:
                    self.endings[ending].append((pid, index))
        self.longest = max(len(ending) for ending in self.endings)
        self.lemmas: dict[tuple[str, str], dict[int, str]] = {}
        self.exceptions: dict[str, list[tuple[tuple[str, str], int]]] = collections.defaultdict(list)
        for entry in model["lemmas"]:
            key, forms = (entry[0], entry[1]), {index: form for index, form in entry[2:]}
            self.lemmas[key] = forms
            for index, form in forms.items():
                if self.paradigms[key[1]][index][1] >= 0:
                    self.exceptions[form].append((key, index))
        self.closed = {form: [self.tags[i] for i in labels] for form, labels in model["closed"].items()}
        self.government = {word: set(cases) for word, cases in model["government"].items()}
        self.subjects, self.standalone = model["subjects"], set(model["standalone"])

    def analyse(self, word: str) -> list[tuple[tuple[str, str] | None, list[str]]]:
        word = fold(word)
        if word in self.closed:
            return [(None, label) for label in self.closed[word]]
        if len(word) < 3:
            return []
        readings = []
        for size in range(0, min(self.longest, len(word) - 2) + 1):
            stem, ending = word[:len(word) - size], word[len(word) - size:]
            for pid, index in self.endings.get(ending, []):
                forms = self.lemmas.get((stem, pid))
                if forms is not None and index not in forms:
                    readings.append(((stem, pid), self.tags[self.paradigms[pid][index][1]]))
        for key, index in self.exceptions.get(word, []):
            readings.append((key, self.tags[self.paradigms[key[1]][index][1]]))
        return readings

    def forms(self, key: tuple[str, str]) -> list[str]:
        stem, pid = key
        return [self.lemmas[key].get(index, stem + ending)
                for index, (ending, label) in enumerate(self.paradigms[pid]) if label >= 0]

    def constraint(self, previous: str):
        previous = fold(previous)
        if previous in self.government:
            return ("case", self.government[previous])
        if previous in self.subjects:
            return ("subject", tuple(self.subjects[previous]))
        if previous in self.standalone:
            return None
        readings = self.analyse(previous)
        if readings and all(label[0] == "A" for _, label in readings):
            return ("modifier", [label for _, label in readings])
        return None

    @staticmethod
    def relevant(constraint, label) -> bool:
        if constraint[0] == "case":
            return label[0] in ("N", "A", "P") and label[1] != ""
        if constraint[0] == "subject":
            return label[0] == "V" and label[5] in ("pres", "fut", "past")
        return label[0] in ("N", "A") and label[1] != ""

    @staticmethod
    def fits(constraint, label) -> bool:
        if constraint[0] == "case":
            return label[1] in constraint[1]
        if constraint[0] == "subject":
            person, number, gender = constraint[1]
            if label[5] == "past":
                return label[2] == number and (number == "pl" or not gender or label[3] == gender)
            return label[4] == person and label[2] == number
        return any(label[1] == m[1] and label[2] == m[2] and
                   (label[0] == "N" or m[2] == "pl" or not label[3] or not m[3] or label[3] == m[3])
                   for m in constraint[1])

    def verdict(self, constraint, word: str) -> int:
        readings = [label for _, label in self.analyse(word)]
        relevant = [label for label in readings if self.relevant(constraint, label)]
        if not relevant:
            return 0
        if any(self.fits(constraint, label) for label in relevant):
            return 1
        return -1 if len(relevant) == len(readings) else 0


def parity_fixture(code: str, model: dict, count: int = 400) -> dict:
    """Readings for a fixed sample of lexicon words; the Swift test must reproduce them exactly.
    Розбори фіксованої вибірки слів; тест Swift має відтворити їх точно."""
    import random
    analyser = Analyser(model)
    words = sorted(read_lexicon(code))
    sample = random.Random(20261204).sample(words, count) + sorted(model["closed"])[:60]
    return {word: sorted({"|".join(label) for _, label in analyser.analyse(word)}) for word in sample}


def main():
    if sys.argv[1:2] == ["--fixture"]:
        for code in sys.argv[2:] or ["uk", "ru"]:
            model = json.loads((LEXICONS / f"morphology-{code}.json").read_text())
            path = ROOT / f"ios/Tests/Fixtures/morphology-parity-{code}.json"
            path.parent.mkdir(exist_ok=True)
            path.write_text(json.dumps(parity_fixture(code, model), ensure_ascii=False, sort_keys=True, indent=0) + "\n")
            print(code, "fixture", path.relative_to(ROOT))
        return
    for code in sys.argv[1:] or ["uk", "ru"]:
        model = build(code)
        data = (json.dumps(model, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n").encode()
        path = LEXICONS / f"morphology-{code}.json"
        path.write_bytes(data)
        manifest_path = LEXICONS / "manifest.json"
        manifest = json.loads(manifest_path.read_text())
        manifest["languages"][code]["morphology"] = {
            "file": path.name, "sha256": hashlib.sha256(data).hexdigest(), "lemmas": len(model["lemmas"]),
            "builder": "scripts/keyboard-morphology.py",
            "source": f"authored paradigms applied to lexicon-{code}.twlx forms; no external morphology data"}
        manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n")
        print(code, "lemmas", len(model["lemmas"]), "bytes", len(data))


if __name__ == "__main__":
    main()
