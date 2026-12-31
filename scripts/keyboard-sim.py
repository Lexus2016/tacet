#!/usr/bin/env python3
"""Letter-by-letter typing simulation of the real suggestion engine on unseen conversational text.
Посимвольна симуляція набору на справжньому рушії підказок, на незнайомому розмовному тексті.

  keyboard-sim.py build [--source-root DIR] [--tag NAME]   compile the engine + language packs
  keyboard-sim.py gen                                      build the frozen case files
  keyboard-sim.py run [--tag NAME]                         run every case, store what the strip shows
  keyboard-sim.py report [--tag NAME] [--compare NAME] [--split dev|test|all] [--misses METRIC]

Sentences: Tatoeba (CC-BY 2.0 FR), which no language pack is built from. Even sentence ids are the
dev half (tune on it), odd ids the test half (report it). See scripts/keyboard-sim/README.md.
"""
import argparse
import collections
import hashlib
import json
import plistlib
import random
import re
import shutil
import subprocess
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORK = ROOT / '.build/keyboard-sim'
HERE = ROOT / 'scripts/keyboard-sim'
LANGS = ('uk', 'ru')
ROWS = {'uk': ['йцукенгшщзх', 'фівапролджє', 'ячсмитьбю'], 'ru': ['йцукенгшщзх', 'фывапролджэ', 'ячсмитьбю']}
# Letters held on another key since build 133. / Літери, які від збірки 133 на утриманні іншої клавіші.
HELD = {'uk': {'ї': 'і', 'ґ': 'г'}, 'ru': {'ё': 'е', 'ъ': 'ь'}}
TATOEBA = {'uk': 'ukr', 'ru': 'rus'}
ALPHABET = {lang: set(''.join(rows)) | set(HELD[lang]) for lang, rows in ROWS.items()}
JOINERS = "'’ʼ-"
PREPOSITIONS = {
    'uk': set('без біля в від для до з за замість зі із між на над о перед по при про проти під після серед у через щодо'.split()),
    'ru': set('без в во для до за из к ко между на над о об от перед по под после при про против с со среди у через'.split())}
PRONOUNS = {'uk': set('я ти ви ми він вона воно вони'.split()), 'ru': set('я ты вы мы он она оно они'.split())}
NUMERALS = {
    'uk': set("один одна одне два дві три чотири п'ять шість сім вісім дев'ять десять двадцять тридцять сорок сто "
              'кілька декілька багато мало скільки стільки обидва обидві півтора пару'.split()),
    'ru': set('один одна одно два две три четыре пять шесть семь восемь девять десять двадцать тридцать сорок сто '
              'несколько много мало сколько столько оба обе полтора пару'.split())}
MODALS = {
    'uk': set('треба можна хочу хочеш хоче хочемо хочете хочуть можу можеш може можемо можете можуть мушу мусиш мусить '
              'маю маєш має повинен повинна повинні буду будеш буде будемо будете будуть варто слід потрібно люблю '
              'вмію вмієш давай давайте'.split()),
    'ru': set('надо нужно можно хочу хочешь хочет хотим хотите хотят могу можешь может можем можете могут должен '
              'должна должны буду будешь будет будем будете будут стоит следует люблю умею умеешь давай давайте'.split())}


def key(text):
    # «ё» is typed as «е» as often as not; both spellings count as the same word.
    text = unicodedata.normalize('NFC', text.lower())
    return text.replace('’', "'").replace('ʼ', "'").replace('ё', 'е')


def neighbors(lang):
    rows = ROWS[lang]
    width = max(map(len, rows))
    points = {}
    for r, letters in enumerate(rows):
        for c, ch in enumerate(letters):
            points[ch] = (c + (width - len(letters)) / 2, r)
    for held, base in HELD[lang].items():
        points[held] = points[base]
    return {ch: sorted(o for o, q in points.items() if o != ch and (p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 <= 1.7)
            for ch, p in points.items()}


def osa(a, b):
    table = [[0] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i in range(len(a) + 1):
        table[i][0] = i
    for j in range(len(b) + 1):
        table[0][j] = j
    for i in range(1, len(a) + 1):
        for j in range(1, len(b) + 1):
            table[i][j] = min(table[i - 1][j] + 1, table[i][j - 1] + 1, table[i - 1][j - 1] + (a[i - 1] != b[j - 1]))
            if i > 1 and j > 1 and a[i - 1] == b[j - 2] and a[i - 2] == b[j - 1]:
                table[i][j] = min(table[i][j], table[i - 2][j - 2] + 1)
    return table[-1][-1]


def slip(word, near, rnd):
    """One slip of the finger: neighbouring key, dropped letter, swapped pair, extra or doubled letter."""
    t = list(word)
    at = 1 + rnd.randrange(len(t) - 1)
    kind = rnd.randrange(10)
    nb = near.get(t[at], [])
    if kind <= 3 and nb:
        t[at] = rnd.choice(nb)
    elif kind in (4, 5) and len(t) > 3:
        del t[at]
    elif kind in (6, 7) and at < len(t) - 1:
        t[at], t[at + 1] = t[at + 1], t[at]
    elif kind == 8 and nb:
        t.insert(at, rnd.choice(nb))
    else:
        t.insert(at, t[at])
    return ''.join(t)


def typo(word, mistakes, near, rnd):
    for _ in range(80):
        current = word
        for _ in range(mistakes):
            current = slip(current, near, rnd)
        if osa(current, word) == mistakes and all(ch in near or ch in JOINERS for ch in current):
            return current
    return None


TOKEN = re.compile(r"^([^\w]*)([\w'’ʼ-]*?)([^\w]*)$")


def tokens(sentence, lang):
    """[(leading punctuation, word, trailing punctuation, is a plain word of the language)]"""
    result = []
    for raw in sentence.split(' '):
        match = TOKEN.match(raw)
        if not match or not raw:
            return None
        lead, core, trail = match.groups()
        plain = len(core) >= 1 and all(ch in ALPHABET[lang] or ch in JOINERS for ch in core.lower()) \
            and core[0].isalpha() and core[-1].isalpha()
        result.append((lead, core, trail, plain))
    return result


def category(previous, lang):
    if previous is None:
        return 'start'
    previous = key(previous)
    if previous.isdigit():
        return 'digits'
    for name, table in (('prep', PREPOSITIONS), ('pron', PRONOUNS), ('num', NUMERALS), ('modal', MODALS)):
        if previous in table[lang]:
            return name
    return 'other'


def load_sentences(lang):
    path = WORK / 'tatoeba' / f'{TATOEBA[lang]}.tsv'
    if not path.exists():
        sys.exit(f'Missing {path}: download https://downloads.tatoeba.org/exports/per_language/'
                 f'{TATOEBA[lang]}/{TATOEBA[lang]}_sentences.tsv.bz2 and unpack it there.')
    seen, rows = set(), []
    for line in path.open(encoding='utf-8'):
        parts = line.rstrip('\n').split('\t')
        if len(parts) != 3:
            continue
        sentence = unicodedata.normalize('NFC', parts[2].strip())
        words = sentence.split(' ')
        if not 5 <= len(words) <= 14 or sentence in seen or '  ' in sentence:
            continue
        parsed = tokens(sentence, lang)
        # Every token must be a plain word of the language or digits; no Latin, no stray symbols.
        if not parsed or not all(plain or core.isdigit() for _, core, _, plain in parsed):
            continue
        seen.add(sentence)
        rows.append((int(parts[0]), sentence))
    rows.sort()
    random.Random(20261230).shuffle(rows)
    return rows


def parts_of(parsed, index):
    """Field text before the word (with its leading punctuation) and after it (from its trailing punctuation)."""
    before = ' '.join(lead + core + trail for lead, core, trail, _ in parsed[:index])
    lead, core, trail, _ = parsed[index]
    before = (before + ' ' if index else '') + lead
    rest = ' '.join(a + b + c for a, b, c, _ in parsed[index + 1:])
    after = trail + (' ' + rest if rest else '')
    return before, core, after, rest


def previous_word(parsed, index):
    if index == 0:
        return None
    _, core, trail, _ = parsed[index - 1]
    return None if trail else core


def typing_cases(lang, sid, parsed, add, scenario_prefix='', only=None, extra=None):
    for index, (_, core, _, plain) in enumerate(parsed):
        if not plain or len(core) < 2 or (only is not None and index != only):
            continue
        before, core, after, rest = parts_of(parsed, index)
        info = {'sid': sid, 'target': key(core), 'cat': category(previous_word(parsed, index), lang), **(extra or {})}
        for k in range(len(core)):
            if k == 0 and (index == 0 or not before.endswith(' ')):
                continue
            add(f'{scenario_prefix}type', {'before': before + core[:k]}, {**info, 'k': k, 'w': f'{sid}:{index}'})
            if rest:
                add(f'{scenario_prefix}mid', {'before': before + core[:k], 'after': after, 'typing': True},
                    {**info, 'k': k, 'w': f'{sid}:{index}'})


def generate(args):
    for lang in LANGS:
        rows = load_sentences(lang)
        near = neighbors(lang)
        rnd = random.Random(20261231)
        cases, meta = [], {}

        def add(scenario, fields, info):
            cid = f'{lang}-{len(cases)}'
            cases.append({'id': cid, 'lang': lang, **fields})
            meta[cid] = {'s': scenario, **info}

        typing, typos = rows[:args.typing], rows[args.typing:args.typing + args.typos]
        for sid, sentence in typing:
            typing_cases(lang, sid, tokens(sentence, lang), add)
        # Every word typed correctly and whole: a fix forced on it would be a wrong one.
        for sid, sentence in typos:
            parsed = tokens(sentence, lang)
            for index, (_, core, _, plain) in enumerate(parsed):
                if plain and len(core) >= 3:
                    before, core, _, _ = parts_of(parsed, index)
                    add('whole', {'before': before + core}, {'sid': sid, 'target': key(core)})
        for sid, sentence in typos:
            parsed = tokens(sentence, lang)
            usable = [i for i, (_, core, _, plain) in enumerate(parsed) if plain and len(core) >= 4 and i > 0]
            if not usable:
                continue
            index = rnd.choice(usable)
            before, core, after, rest = parts_of(parsed, index)
            follow = ' ' + rest if rest else ''
            mark = rnd.choice('!,?.')
            for mistakes in (1, 2, 3):
                if mistakes == 3 and len(core) < 7:
                    continue
                wrong = typo(key(core), mistakes, near, rnd)
                if not wrong:
                    continue
                if core[0].isupper():
                    wrong = wrong[0].upper() + wrong[1:]
                half = max(1, len(wrong) // 2)
                modes = {
                    'end': {'before': before + wrong},
                    'revisit': {'before': before + wrong, 'after': after or '.'},
                    'after-space': {'before': before + wrong + ' '},
                    'inside': {'before': before + wrong[:half], 'after': wrong[half:] + after},
                    'caret-before-mark': {'before': before + wrong, 'after': mark + follow},
                    'select': {'before': before, 'sel': wrong, 'after': follow or ' '},
                    'select-mark-after': {'before': before, 'sel': wrong, 'after': mark + follow},
                    'select-with-mark': {'before': before, 'sel': wrong + mark, 'after': follow},
                    'select-with-space': {'before': before, 'sel': wrong + ' ', 'after': rest},
                    'select-quoted': {'before': before + '«', 'sel': wrong, 'after': '»' + follow},
                    'select-with-quotes': {'before': before, 'sel': '«' + wrong + '»', 'after': follow},
                    'select-bracket': {'before': before, 'sel': '(' + wrong, 'after': ')' + follow},
                }
                for mode, fields in modes.items():
                    add(f'typo{mistakes}/{mode}', fields, {'sid': sid, 'target': key(core), 'typed': wrong})
        # Two neighbouring words typed without the space between them.
        for sid, sentence in typos:
            parsed = tokens(sentence, lang)
            pairs = [i for i in range(1, len(parsed) - 1)
                     if all(parsed[j][3] and len(parsed[j][1]) >= 2 and not parsed[j][0] for j in (i, i + 1))
                     and not parsed[i][2]]
            if not pairs:
                continue
            index = rnd.choice(pairs)
            before, core, _, _ = parts_of(parsed, index)
            _, second, after, rest = parts_of(parsed, index + 1)
            joined = core + second
            info = {'sid': sid, 'target': key(core + ' ' + second), 'typed': joined}
            add('merged/end', {'before': before + joined}, info)
            add('merged/after-space', {'before': before + joined + ' '}, info)
            add('merged/select', {'before': before, 'sel': joined, 'after': after or ' '}, info)
        # A slip in the first letters of a long word that is still being typed: is the word offered anyway?
        for sid, sentence in typos:
            parsed = tokens(sentence, lang)
            usable = [i for i, (_, core, _, plain) in enumerate(parsed) if plain and len(core) >= 7 and i > 0]
            if not usable:
                continue
            index = rnd.choice(usable)
            before, core, after, rest = parts_of(parsed, index)
            begun = key(core)[:max(4, (len(core) * 3 + 2) // 5)]
            for mistakes in (1, 2):
                wrong = typo(begun, mistakes, near, rnd)
                if not wrong or len(begun) < 4 + mistakes:
                    continue
                info = {'sid': sid, 'target': key(core), 'typed': wrong}
                add(f'begun{mistakes}/end', {'before': before + wrong}, info)
                if rest:
                    add(f'begun{mistakes}/mid', {'before': before + wrong, 'after': after, 'typing': True}, info)
        # Authored grammar sentences: the bracketed word is typed letter by letter, at the end and inside.
        grammar = HERE / f'grammar-{lang}.tsv'
        for number, line in enumerate(grammar.read_text(encoding='utf-8').splitlines() if grammar.exists() else []):
            if not line.strip() or line.startswith('#'):
                continue
            tag, sentence = line.split('\t')
            plain = sentence.replace('[', '').replace(']', '')
            index = next(i for i, part in enumerate(sentence.split(' ')) if '[' in part)
            typing_cases(lang, 1_000_000 + number, tokens(plain, lang), add, 'grammar-', index, {'tag': tag})
        vocabulary = HERE / f'modern-{lang}.txt'
        for word in vocabulary.read_text(encoding='utf-8').split() if vocabulary.exists() else []:
            add('modern', {'before': 'і ' + word}, {'sid': 1, 'target': key(word)})
        target = WORK / 'cases'
        target.mkdir(parents=True, exist_ok=True)
        (target / f'{lang}.jsonl').write_text(''.join(json.dumps(c, ensure_ascii=False) + '\n' for c in cases))
        (target / f'{lang}.meta.json').write_text(json.dumps(meta, ensure_ascii=False))
        print(lang, len(cases), 'cases', dict(collections.Counter(m['s'].split('/')[0] for m in meta.values())))


def build(args):
    source = args.source_root.resolve()
    app = WORK / 'bin' / args.tag / 'Sim.app/Contents'
    resources, executable = app / 'Resources', app / 'MacOS/Sim'
    if app.parent.exists():
        shutil.rmtree(app.parent)
    resources.mkdir(parents=True)
    executable.parent.mkdir()
    (app / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleIdentifier': 'ua.rawira.tacet.keyboard-sim', 'CFBundleExecutable': 'Sim', 'CFBundlePackageType': 'APPL'}))
    for path in (source / 'ios/Keyboard/Lexicons').glob('*'):
        if path.name == 'overrides.json' or any(path.name.endswith(f'-{lang}{path.suffix}') for lang in LANGS):
            shutil.copy(path, resources / path.name)
    files = [source / 'ios/Shared' / name for name in (
        'KeyboardTyping.swift', 'KeyboardLayout.swift', 'KeyboardLexiconIndex.swift', 'KeyboardPersonalDictionary.swift',
        'KeyboardSuggestionEngine.swift', 'KeyboardAgreement.swift', 'KeyboardMorphology.swift', 'KeyboardGlide.swift') if (source / 'ios/Shared' / name).exists()]
    files += sorted((source / 'ios/Shared').glob('KeyboardContext*.swift'))
    files.append(source / 'ios/Keyboard/KeyboardCompletionLexicon.swift')
    if 'typing: Bool = false' not in (source / 'ios/Shared/KeyboardTyping.swift').read_text():
        # Sources from before the engine knew a word is being typed: the flag is ignored.
        shim = WORK / 'bin' / args.tag / 'Compatibility.swift'
        shim.write_text('extension KeyboardWord {\n    init?(before: String?, after: String?, selection: String?, typing: Bool) {\n'
                        '        self.init(before: before, after: after, selection: selection)\n    }\n}\n')
        files.append(shim)
    subprocess.run(['swiftc', '-O', '-parse-as-library', *map(str, files), str(HERE / 'Main.swift'),
                    '-o', str(executable)], check=True)
    digest = hashlib.sha256(b''.join(p.read_bytes() for p in files)).hexdigest()[:12]
    print('built', args.tag, 'sources', digest)


def run(args):
    executable = WORK / 'bin' / args.tag / 'Sim.app/Contents/MacOS/Sim'
    out = WORK / 'results' / args.tag
    out.mkdir(parents=True, exist_ok=True)
    jobs = [(lang, subprocess.Popen([str(executable), str(WORK / 'cases' / f'{lang}.jsonl')], stdout=subprocess.PIPE))
            for lang in LANGS]
    for lang, job in jobs:
        data, _ = job.communicate()
        if job.returncode:
            sys.exit(f'{lang}: simulator failed')
        (out / f'{lang}.jsonl').write_bytes(data)
        print(lang, data.count(b'\n'), 'results')


def similar(candidate, target):
    """The same word in another form: a long shared beginning and a short differing ending."""
    shared = 0
    for a, b in zip(candidate, target):
        if a != b:
            break
        shared += 1
    return shared >= max(3, len(target) - 3) and abs(len(candidate) - len(target)) <= 3


def metrics(tag, split):
    table = collections.OrderedDict()
    misses = collections.defaultdict(list)

    def note(name, hit, detail=None):
        cell = table.setdefault(name, [0, 0])
        cell[1] += 1
        cell[0] += bool(hit)
        if not hit and detail is not None and len(misses[name]) < 400:
            misses[name].append(detail)

    for lang in LANGS:
        meta = json.loads((WORK / 'cases' / f'{lang}.meta.json').read_text())
        fields = {}
        for line in (WORK / 'cases' / f'{lang}.jsonl').open():
            case = json.loads(line)
            fields[case['id']] = case
        words = collections.defaultdict(dict)
        for line in (WORK / 'results' / tag / f'{lang}.jsonl').open():
            row = json.loads(line)
            info = meta[row['id']]
            if split != 'all' and (info['sid'] % 2 == 0) != (split == 'dev'):
                continue
            scenario = info['s']
            shown = [key(c) for c in row['shown']]
            target = info['target']
            if 'w' in info:
                words[(scenario, info['w'])][info['k']] = (shown, info, fields[row['id']])
            elif scenario.split('/')[0] in ('typo1', 'typo2', 'typo3', 'begun1', 'begun2', 'merged'):
                detail = f"{fields[row['id']]} → {target}; strip {row['choices']}"
                note(f'{lang} {scenario} strip', row['valid'])
                note(f'{lang} {scenario} visible', target in shown, detail)
                note(f'{lang} {scenario} first', shown[:1] == [target])
            elif scenario == 'modern':
                note(f'{lang} modern known', row['known'], target)
        for (scenario, _), states in words.items():
            sample = next(iter(states.values()))
            info, target = sample[1], sample[1]['target']
            name = f'{lang} {scenario}'
            if 0 in states:
                note(f'{name} next-word', target in states[0][0])
            for k in (1, 2, 3):
                if k in states and len(target) > k:
                    note(f'{name} after-{k}', target in states[k][0],
                         f"{states[k][2]} → {target}; strip {states[k][0]}")
                    note(f'{name} after-{k} first', states[k][0][:1] == [target])
            cost = next((k for k in sorted(states) if target in states[k][0]), None)
            keys = table.setdefault(f'{name} keystrokes-saved', [0, 0])
            keys[0] += len(target) - cost if cost is not None else 0
            keys[1] += len(target) + 1
            # The first moment the strip shows this word or another form of it: is it the right form?
            for k in sorted(states):
                if k == 0:
                    continue
                related = [c for c in states[k][0] if c == target or similar(c, target)]
                if related:
                    label = info.get('tag') or info['cat']
                    detail = f"{states[k][2]} → {target}; strip {states[k][0]}"
                    note(f'{name} form-visible', target in states[k][0], detail)
                    note(f'{name} form-first', related[0] == target)
                    note(f'{name} form-visible [{label}]', target in states[k][0], detail)
                    break
            if scenario.startswith('grammar'):
                reached = any(target in states[k][0] for k in states if 0 < k <= max(3, len(target) // 2))
                note(f'{name} by-half [{info["tag"]}]', reached, f"{sample[2]['before'][:60]}… → {target}")
                note(f'{name} by-half', reached)
    return table, misses


def report(args):
    table, misses = metrics(args.tag, args.split)
    old = metrics(args.compare, args.split)[0] if args.compare else {}
    for name, (hits, total) in table.items():
        if args.only and not re.search(args.only, name):
            continue
        line = f'{name:58} {hits:6}/{total:<6} {100 * hits / max(1, total):5.1f}%'
        if name in old:
            before = 100 * old[name][0] / max(1, old[name][1])
            line += f'   was {before:5.1f}%  {100 * hits / max(1, total) - before:+5.1f}'
        print(line)
    if args.misses:
        for name, rows in misses.items():
            if re.search(args.misses, name):
                print('\n##', name)
                for row in rows[:args.limit]:
                    print('  ', row)


parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
commands = parser.add_subparsers(dest='command', required=True)
sub = commands.add_parser('build')
sub.add_argument('--source-root', type=Path, default=ROOT)
sub.add_argument('--tag', default='current')
sub.set_defaults(action=build)
sub = commands.add_parser('gen')
sub.add_argument('--typing', type=int, default=400, help='sentences typed letter by letter')
sub.add_argument('--typos', type=int, default=1500, help='sentences with one misspelled word')
sub.set_defaults(action=generate)
sub = commands.add_parser('run')
sub.add_argument('--tag', default='current')
sub.set_defaults(action=run)
sub = commands.add_parser('report')
sub.add_argument('--tag', default='current')
sub.add_argument('--compare')
sub.add_argument('--split', choices=('dev', 'test', 'all'), default='all')
sub.add_argument('--only', help='regular expression over metric names')
sub.add_argument('--misses', help='print failed cases of metrics matching this regular expression')
sub.add_argument('--limit', type=int, default=40)
sub.set_defaults(action=report)
arguments = parser.parse_args()
arguments.action(arguments)
