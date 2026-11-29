#!/usr/bin/env python3
"""Capture the actual keyboard; reject stock-keyboard or missing-layout frames.
Знімати справжню клавіатуру; відхиляти кадри системної чи хибної розкладки.
"""
from pathlib import Path
import subprocess
import time
import json
import sys
import hashlib

ROOT=Path(__file__).resolve().parents[1]
ASSETS=ROOT/'marketing/app-store84'
sys.path.insert(0,str(ASSETS/'capture'))
import ui

copy=json.loads((ASSETS/'locales.json').read_text())
languages=sys.argv[1:] or list(copy)
scenes=['voice','words','edit','translate','languages','offline']
manifest_path=ASSETS/'evidence/raw-captures.json'
manifest=json.loads(manifest_path.read_text()) if manifest_path.exists() else []
for language in languages:
    manifest=[v for v in manifest if v['language']!=language]
    value=copy[language]
    for index,scene in enumerate(scenes):
        text=value['sample']
        if scene=='words':text=value['sample'] if language=='zh' else value['typo']
        if scene=='edit':text=value['editing']
        if scene=='languages':text=value['prefix']
        if scene=='offline':text=value['offline']
        args=['--language',language,'--mode',scene,'--text',text]
        if scene=='edit':args+=['--select',value['selection']]
        subprocess.run(['xcrun','simctl','terminate',ui.SIM,'ua.rawira.tacet.StoreCapture84'],capture_output=True)
        subprocess.run(['xcrun','simctl','launch',ui.SIM,'ua.rawira.tacet.StoreCapture84',*args],check=True,capture_output=True,text=True)
        deadline=time.monotonic()+30
        es=[]
        selected_native = False
        while time.monotonic()<deadline:
            es=ui.elements()
            if any(e.get('identifier')=='tacet-dictation' for e in es):break
            # iOS can substitute its stock Pinyin mode for a programmatic zh request.
            # iOS може підставити системний піньїнь; обираємо Tacet справжнім глобусом.
            if language=='zh' and not selected_native:
                globes=[e for e in es if e.get('label')=='Next keyboard']
                if globes:
                    r=globes[0]['rect']
                    ui.device('io','longpress',f"{round(r['x']+r['width']/2)},{round(r['y']+r['height']/2)}")
                    ui.tap_label('简体中文 · 拼音 — Tacet, Chinese')
                    selected_native=True
            time.sleep(.35)
        else:raise RuntimeError('Actual Tacet keyboard not observed: '+language+'/'+scene)
        # Capture actual Pinyin composition, never a drawn candidate strip.
        # Знімаємо справжню композицію піньїнь, без намальованої смуги.
        if language=='zh' and scene=='words':
            for letter in 'nihao':ui.tap_label(letter)
            es=ui.elements()
        time.sleep(.6)
        folder=ASSETS/'raw'/language;folder.mkdir(parents=True,exist_ok=True)
        destination=folder/f'{index+1:02d}-{scene}.png'
        subprocess.run(['xcrun','simctl','io',ui.SIM,'screenshot',str(destination)],check=True,capture_output=True,text=True)
        keyboard=[{'label':e.get('label'),'id':e.get('identifier'),'rect':e.get('rect')} for e in es if e.get('identifier')=='tacet-dictation']
        manifest.append({'language':language,'scene':scene,'file':str(destination.relative_to(ASSETS)), 'sha256':hashlib.sha256(destination.read_bytes()).hexdigest(),'build':'84','actual_extension_seen':True,'native_mic':keyboard,'source':'actual compiled extension inside neutral UITextView capture canvas','example':'fictional text; no synthetic recognition or bridge response','screenshot_only_host':True})
        manifest_path.write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')
        print('Captured',language,scene,flush=True)
print(json.dumps({'raw_captures':len(manifest),'languages':len({v['language'] for v in manifest})}))
