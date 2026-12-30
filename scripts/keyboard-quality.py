#!/usr/bin/env python3
"""Evaluate real visible suggestions with synthetic storage. / Оцінка реальних видимих підказок на тестових даних."""
import argparse
import collections
import hashlib
import math
import os
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--source-root', type=Path, default=root)
parser.add_argument('--cases', type=Path, default=root / 'scripts/keyboard-quality/cases.json')
parser.add_argument('--output', type=Path, default=root / '.build/keyboard-quality/current.json')
parser.add_argument('--compare', type=Path)
parser.add_argument('--timings', action='store_true', help='Measure 20 warm input-to-choice passes / Виміряти 20 повторів після прогріву')
args = parser.parse_args()
source = args.source_root.resolve()
case_bytes = args.cases.read_bytes()
with tempfile.TemporaryDirectory(prefix='tacet-keyboard-quality-') as temporary:
    app = Path(temporary) / 'Quality.app/Contents'
    resources = app / 'Resources'
    executable = app / 'MacOS/Quality'
    resources.mkdir(parents=True)
    executable.parent.mkdir()
    (app / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleIdentifier': 'ua.rawira.tacet.keyboard-quality',
        'CFBundleExecutable': 'Quality', 'CFBundlePackageType': 'APPL'}))
    for path in (source / 'ios/Keyboard/Lexicons').glob('*'):
        if path.suffix in {'.twlx', '.json'}:
            shutil.copy(path, resources / path.name)
    shutil.copy(source / 'ios/Keyboard/Completions/pinyin-zh.txt', resources)
    files = [source / 'ios/Shared' / name for name in [
        'KeyboardTyping.swift', 'KeyboardLayout.swift', 'KeyboardLexiconIndex.swift',
        'KeyboardPersonalDictionary.swift', 'KeyboardSuggestionEngine.swift']]
    files += [path for path in [source / 'ios/Shared/KeyboardContext.swift'] if path.exists()]
    # Agreement and morphology joined the engine later; older checkouts simply lack them.
    # Узгодження й морфологія з'явилися в рушії пізніше; у старих версіях їх немає.
    files += [path for name in ('KeyboardAgreement.swift', 'KeyboardMorphology.swift')
              if (path := source / 'ios/Shared' / name).exists()]
    files.append(source / 'ios/Keyboard/KeyboardCompletionLexicon.swift')
    # Compile a frozen snapshot even if an editor changes the working tree during a run.
    # Складаємо незмінний знімок, навіть якщо робочі файли редагуються під час запуску.
    frozen = Path(temporary) / 'Sources'
    frozen.mkdir()
    source_hashes = {}
    for path in files:
        data = path.read_bytes()
        (frozen / path.name).write_bytes(data)
        source_hashes[path.name] = hashlib.sha256(data).hexdigest()
    frozen_cases = Path(temporary) / 'cases.json'
    frozen_cases.write_bytes(case_bytes)
    subprocess.run(['swiftc', '-O', '-parse-as-library', *map(str, sorted(frozen.glob('*.swift'))),
                    str(root / 'scripts/keyboard-quality/Main.swift'), '-o', str(executable)], check=True)
    timings = Path(temporary) / 'timings.json'
    environment = dict(os.environ)
    if args.timings:
        environment['TACET_KEYBOARD_TIMINGS'] = str(timings)
    result = subprocess.run([str(executable), str(frozen_cases)],
                            text=True, capture_output=True, check=True, env=environment)
    observations = json.loads(result.stdout)
    buckets = collections.defaultdict(list)
    for row in observations:
        buckets['all'].append(row)
        buckets[row['test']['kind']].append(row)
        buckets['language-' + row['test']['language']].append(row)
    summary = {key: {'cases': len(rows), 'first': sum(r['first'] for r in rows),
                     'visible': sum(r['visible'] for r in rows)} for key, rows in buckets.items()}
    output = {'cases_sha256': hashlib.sha256(case_bytes).hexdigest(), 'source_sha256': source_hashes,
              'summary': summary, 'observations': observations}
    if args.timings:
        output['warm_input_to_choices_ms'] = {}
        for language, values in json.loads(timings.read_text()).items():
            values.sort()
            output['warm_input_to_choices_ms'][language] = {
                'count': len(values), **{f'p{percent}': values[math.ceil(len(values) * percent / 100) - 1]
                                         for percent in (50, 95, 99)}}
    if args.compare:
        previous = json.loads(args.compare.read_text())
        assert previous['cases_sha256'] == output['cases_sha256'], 'Case set changed / Змінено набір прикладів'
        old = {r['test']['id']: r for r in previous['observations']}
        output['changes'] = {metric: {
            'improved': [r['test']['id'] for r in observations if r[metric] and not old[r['test']['id']][metric]],
            'regressed': [r['test']['id'] for r in observations if not r[metric] and old[r['test']['id']][metric]]
        } for metric in ['first', 'visible']}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(output, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({'output': str(args.output), 'summary': summary,
                      'changes': output.get('changes')}, ensure_ascii=False, indent=2))
