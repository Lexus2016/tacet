"""Serial native simulator control; every command completes before the next.
Послідовне керування симулятором; кожна команда завершується до наступної.
"""
from pathlib import Path
import subprocess
import json
import time
import os

SIM = os.environ.get('TACET_STORE_SIMULATOR', '641A0F38-A5DA-4CD2-B5FF-BBAD5351D9F7')
CLI = Path.home()/'.local/share/phone-center/mobile-mcp/node_modules/@mobilenext/mobilecli-darwin-arm64/mobilecli-darwin-arm64'

def device(*args):
    return subprocess.check_output([str(CLI), '--device', SIM, *args], text=True, timeout=120)

def flat(items):
    return [v for item in items for v in [item, *flat(item.get('children', []))]]

def elements():
    return flat(json.loads(device('dump', 'ui'))['data']['elements'])

def tap_label(label):
    matches = [e for e in elements() if (e.get('label') == label or e.get('identifier') == label)
               and e.get('type') in ['Button', 'Cell', 'StaticText', 'SearchField', 'TextView', 'Key']
               and 60 <= e.get('rect', {}).get('y', -1) < 875]
    if not matches:
        raise RuntimeError('Native element not found: '+label)
    # Prefer the smallest visible matching target. / Обираємо найменшу видиму ціль.
    e = min(matches, key=lambda e: e['rect']['width']*e['rect']['height'])
    rect=e['rect'];device('io','tap',f"{round(rect['x']+rect['width']/2)},{round(rect['y']+rect['height']/2)}")
    time.sleep(.5)

def describe():
    return [{'type':e.get('type'),'id':e.get('identifier'),'label':e.get('label'),'value':e.get('value'),'rect':e.get('rect')}
            for e in elements() if e.get('type') in ['Button','Cell','SearchField','Switch','TextView','Key','NavigationBar'] and 0 <= e.get('rect',{}).get('y',-1) < 950]

if __name__=='__main__':
    import sys
    for label in sys.argv[1:]: tap_label(label)
    print(json.dumps(describe(),ensure_ascii=False))
