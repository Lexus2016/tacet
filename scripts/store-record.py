#!/usr/bin/env python3
"""Record real shipping practice UI with native actions; no fake recognition.
Запис справжнього тренувального інтерфейсу нативними діями; без підставленого розпізнавання.
"""
from pathlib import Path
import sys, subprocess, time, signal, json
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'marketing/app-store84/capture'))
import ui
language=sys.argv[1];root=Path(__file__).resolve().parents[1]/'marketing/app-store84/video'
assert language in ('en','uk')
assert any(e.get('identifier')=='tacet-dictation' for e in ui.elements()),'Tacet keyboard required'
source=root/'assets'/f'practice-{language}.mov'
p=subprocess.Popen(['xcrun','simctl','io',ui.SIM,'recordVideo','--codec=h264','--force',str(source)],stdout=subprocess.DEVNULL,stderr=open(f'/tmp/tacet-record-{language}.log','w'))
t=time.monotonic();events=[]
def at(second,label,action):
 time.sleep(max(0,second-(time.monotonic()-t)));events.append({'seconds':round(time.monotonic()-t,3),'action':label});action()
try:
 at(3,'Choose actual spelling suggestion',lambda:ui.tap_label('tacet-suggestion-1'))
 at(6,'Open corrected practice text',lambda:ui.tap_label('tour-practice-field'))
 at(8,'Double-tap corrected word',lambda:ui.device('io','doubletap','86,423'))
 at(11,'Dismiss selection menu',lambda:ui.device('io','tap','310,490'))
 at(12,'Open system language menu',lambda:ui.device('io','longpress','42,916','--duration','500'))
 at(15,'Choose another Tacet language',lambda:ui.tap_label('Українська — Tacet, Ukrainian' if language=='en' else 'English — Tacet, English'))
 at(21,'End capture',lambda:None)
finally:
 p.send_signal(signal.SIGINT);p.wait(timeout=30)
(root/f'source-{language}.json').write_text(json.dumps({'language':language,'source':str(source.relative_to(root)),'shipping_view':'MobileOnboardingView.typing','source_build':'a359abe1 / 1.0(84)','simulator':ui.SIM,'actions':events,'no_synthetic_recognition':True},ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'source':str(source),'exit':p.returncode,'actions':events}))
