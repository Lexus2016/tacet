#!/usr/bin/env python3
"""Inspect built language extensions. / Перевірити зібрані мовні розширення."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('app', type=Path)
args = parser.parse_args()
app = args.app
root = Path(__file__).resolve().parent.parent
manifest = json.loads((root / 'ios/Keyboard/Lexicons/manifest.json').read_text())
languages = set(manifest['languages']) | {'zh'}
info = plistlib.loads((app / 'Info.plist').read_bytes())
extensions = sorted((app / 'PlugIns').glob('*.appex'))
assert len(extensions) == len(languages) == 14
seen = set()
records = []
for extension in extensions:
    item = plistlib.loads((extension / 'Info.plist').read_bytes())
    attributes = item['NSExtension']['NSExtensionAttributes']
    language = attributes['PrimaryLanguage'].split('-')[0]
    assert language in languages and language not in seen
    seen.add(language)
    expected_name = 'TacetKeyboard' + ('' if language == 'en' else language.upper())
    expected_id = 'ua.rawira.tacet.ios.keyboard' + ('' if language == 'en' else '-' + language)
    assert extension.name == expected_name + '.appex'
    # Apple permits exactly one bundle component after the parent application's identifier.
    # Apple дозволяє лише один компонент після ідентифікатора батьківського застосунку.
    parent_prefix = info['CFBundleIdentifier'] + '.'
    assert item['CFBundleIdentifier'].startswith(parent_prefix)
    suffix = item['CFBundleIdentifier'][len(parent_prefix):]
    assert suffix and '.' not in suffix, 'Invalid extension bundle suffix / Хибний суфікс розширення'
    assert item['CFBundleIdentifier'] == expected_id
    assert item['CFBundleDisplayName'].strip() and 'Tacet' not in item['CFBundleDisplayName']
    assert item['CFBundleVersion'] == info['CFBundleVersion']
    assert attributes['IsASCIICapable'] is (language not in {'uk', 'ru', 'hi'})
    assert item['TacetDictationAccessGroup'] == info['TacetDictationAccessGroup']
    packs = list(extension.glob('*.twlx'))
    if language == 'zh':
        assert not packs and (extension / 'pinyin-zh.txt').is_file()
    else:
        assert [pack.name for pack in packs] == [f'lexicon-{language}.twlx']
        assert hashlib.sha256(packs[0].read_bytes()).hexdigest() == manifest['languages'][language]['sha256']
        assert (extension / f'context-{language}.json').is_file()
        assert (extension / f'completion-{language}.txt').is_file()
    assert not (extension / 'Info-NonASCII.plist').exists()
    subprocess.run(['codesign', '--verify', '--strict', str(extension)], check=True)
    records.append({'id': expected_id, 'language': attributes['PrimaryLanguage'],
                    'name': item['CFBundleDisplayName'], 'ascii': attributes['IsASCIICapable']})
counts = Counter(pack.name for pack in app.rglob('*.twlx'))
assert len(counts) == len(manifest['languages']) and set(counts.values()) == {1}
assert len(list(app.rglob('pinyin-zh.txt'))) == 1
assert (app / 'LICENSES').is_dir() and (app / 'manifest.json').is_file()
subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True)
print(json.dumps({'build': info['CFBundleVersion'], 'extensions': records,
                  'pack_copies': dict(counts), 'pinyin_copies': 1, 'codesign': 'passed'},
                 ensure_ascii=False, indent=2))
