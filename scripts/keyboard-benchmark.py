#!/usr/bin/env python3
"""Measure the real actor with synthetic storage. / Вимір рушія з тестовим сховищем."""
import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
fixture = root / 'scripts/keyboard-benchmark'
output = root / '.build/keyboard-benchmark'
output.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(prefix='tacet-keyboard-benchmark-') as temporary:
    app = Path(temporary) / 'Benchmark.app/Contents'
    resources = app / 'Resources'
    executable = app / 'MacOS/Benchmark'
    resources.mkdir(parents=True)
    executable.parent.mkdir()
    (app / 'Info.plist').write_bytes(plistlib.dumps({
        'CFBundleIdentifier': 'ua.rawira.tacet.keyboard-benchmark',
        'CFBundleExecutable': 'Benchmark', 'CFBundlePackageType': 'APPL'}))
    for language in ['en', 'uk', 'ru']:
        for name in [f'lexicon-{language}.twlx', f'context-{language}.json']:
            shutil.copy(root / 'ios/Keyboard/Lexicons' / name, resources / name)
    shutil.copy(root / 'ios/Keyboard/Lexicons/overrides.json', resources)
    sources = [root / 'ios/Shared' / name for name in [
        'KeyboardTyping.swift', 'KeyboardLayout.swift', 'KeyboardLexiconIndex.swift',
        'KeyboardPersonalDictionary.swift', 'KeyboardSuggestionEngine.swift']]
    subprocess.run(['swiftc', '-O', '-parse-as-library', *map(str, sources),
                    str(fixture / 'Main.swift'), '-o', str(executable)], check=True)
    environment = dict(os.environ, KEYBOARD_BENCHMARK_FIXTURE=str(fixture / 'fixture.json'),
                       KEYBOARD_BENCHMARK_QUERIES=str(fixture / 'queries.json'),
                       KEYBOARD_BENCHMARK_OBSERVATIONS=str(output / 'observations.json'))
    result = subprocess.run([str(executable), 'all', '20'], env=environment,
                            text=True, capture_output=True, check=True)
    summary = json.loads(result.stdout)
    assert summary['en_pack_present'] and summary['uk_pack_present']
    assert summary['timed_queries'] == 2080
    assert all(value == 0 for value in summary['warm_storage_calls'].values())
    (output / 'summary.json').write_text(result.stdout)
    print(json.dumps({'output': str(output), 'warm': summary['warm_match']['all'],
                      'choice_ms': summary['record_choice_cpu_ms'],
                      'next_match_ms': summary['first_match_after_choice_ms']}, indent=2))
