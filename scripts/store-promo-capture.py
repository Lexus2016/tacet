#!/usr/bin/env python3
"""Capture real keyboard with clearly staged message examples for a promo, not App Preview.
Знімання справжньої клавіатури з постановочними прикладами для реклами, не для відео App Store.
"""
from pathlib import Path
import json, subprocess, sys, time, hashlib
repo=Path(__file__).resolve().parents[1];sys.path.insert(0,str(repo/'marketing/app-store84/capture'));import ui
root=repo/'marketing/app-store84/promo-v2';(root/'assets/raw').mkdir(parents=True,exist_ok=True)
examples=json.loads((root/'examples.json').read_text())
languages=[a for a in sys.argv[1:] if not a.startswith('--')] or list(examples)
manifest=json.loads((root/'capture-provenance.json').read_text()) if (root/'capture-provenance.json').exists() else []
manifest=[v for v in manifest if v['language'] not in languages or ('--raw-only' in sys.argv and v['example']!='raw')]
for lang in languages:
 values=examples[lang]
 for kind in (['raw'] if '--raw-only' in sys.argv else ['raw','long','selected','short','translate-selected','translated']):
  text=values['long' if kind=='selected' else 'short' if kind=='translate-selected' else kind];layout=('es' if lang=='en' else 'en') if kind=='translated' else lang
  subprocess.run(['xcrun','simctl','terminate',ui.SIM,'ua.rawira.tacet.StoreCapture84'],capture_output=True)
  args=['xcrun','simctl','launch',ui.SIM,'ua.rawira.tacet.StoreCapture84','--language',layout,'--mode','promo-example','--text',text]
  if kind in ['selected','translate-selected']:args+=['--select',text]
  subprocess.run(args,check=True,capture_output=True)
  selected_native=False
  labels={'en':'English — Tacet, English','uk':'Українська — Tacet, Ukrainian','de':'Deutsch — Tacet, German','es':'Español — Tacet, Spanish','fr':'Français — Tacet, French','it':'Italiano — Tacet, Italian','pl':'Polski — Tacet, Polish','pt':'Português — Tacet, Portuguese','ru':'Русский — Tacet, Russian','cs':'Čeština — Tacet, Czech','hi':'हिन्दी — Tacet, Hindi','zh':'简体中文 · 拼音 — Tacet, Chinese'}
  for _ in range(60):
   es=ui.elements();field=next((e for e in es if e.get('identifier')=='store-capture-text'),None)
   if field and field.get('value')==text and not selected_native:
    globes=[e for e in es if e.get('label')=='Next keyboard']
    if globes:
     q=globes[0]['rect'];ui.device('io','longpress',f"{round(q['x']+q['width']/2)},{round(q['y']+q['height']/2)}",'--duration','500');ui.tap_label(labels[layout]);selected_native=True
     continue
   if selected_native and any(e.get('identifier')=='tacet-dictation' for e in es) and field and field.get('value')==text:break
   time.sleep(.25)
  else:raise RuntimeError('Wrong/missing actual keyboard '+lang+'/'+kind)
  time.sleep(1.8)
  p=root/f'assets/raw/{lang}-{kind}.png';subprocess.run(['xcrun','simctl','io',ui.SIM,'screenshot',str(p)],check=True,capture_output=True)
  manifest.append({'file':str(p.relative_to(root)),'language':lang,'layout':layout,'example':kind,'text':text,'real_extension_seen':True,'sha256':hashlib.sha256(p.read_bytes()).hexdigest(),'source':'Actual84 keyboard in neutral UITextView; text staged by capture arguments; illustrative example, NOT live voice recognition or App Store Preview footage'})
  (root/'capture-provenance.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')
  print('Captured',lang,kind,flush=True)
(root/'capture-provenance.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')
