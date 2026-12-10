# Build the quality runner once from a source tree and keep the binary: qbuild.py <source-root> <out-dir>
import os
import plistlib, shutil, subprocess, sys
from pathlib import Path
root = Path(__file__).resolve().parents[2]
source, out = Path(sys.argv[1]).resolve(), Path(sys.argv[2])
app = out / 'Quality.app/Contents'; resources = app / 'Resources'; exe = app / 'MacOS/Quality'
shutil.rmtree(out, ignore_errors=True); resources.mkdir(parents=True); exe.parent.mkdir()
(app / 'Info.plist').write_bytes(plistlib.dumps({'CFBundleIdentifier': 'ua.rawira.tacet.keyboard-quality',
                                                 'CFBundleExecutable': 'Quality', 'CFBundlePackageType': 'APPL'}))
for p in (source / 'ios/Keyboard/Lexicons').glob('*'):
    if p.suffix in {'.twlx', '.json'}: shutil.copy(p, resources / p.name)
shutil.copy(source / 'ios/Keyboard/Completions/pinyin-zh.txt', resources)
files = [source / 'ios/Shared' / n for n in ['KeyboardTyping.swift', 'KeyboardLayout.swift', 'KeyboardLexiconIndex.swift',
         'KeyboardPersonalDictionary.swift', 'KeyboardSuggestionEngine.swift']]
files += [p for n in ('KeyboardAgreement.swift', 'KeyboardMorphology.swift') if (p := source / 'ios/Shared' / n).exists()]
files.append(source / 'ios/Keyboard/KeyboardCompletionLexicon.swift')
subprocess.run(['swiftc', '-O', '-parse-as-library', *map(str, files), str(root / 'scripts/keyboard-quality/Main.swift'), '-o', str(exe)], check=True)
print('built', exe)
