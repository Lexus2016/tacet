#!/usr/bin/env python3
"""Build the editable localized real-UI film. / Створити редагований мовний ролик зі справжнім інтерфейсом."""
from pathlib import Path
import json, sys
language=sys.argv[1] if len(sys.argv)>1 else 'en'
assert language in ('en','uk')
root=Path(__file__).resolve().parents[1]/'marketing/app-store84/video';(root/'compositions').mkdir(exist_ok=True)
copy={'en':[['One typo.','A local spelling suggestion.'],['One tap. Fixed.','Your words, without the typo.'],['Keep writing.','Word suggestions stay on your iPhone.'],['Your next language.','Switch with the iPhone globe key.'],['Tacet','Type. Speak. Keep going.']], 'uk':[['Одна помилка.','Підказка вже на клавіатурі.'],['Торкніться. Готово.','Ваше слово — без помилки.'],['Пишіть далі.','Підказки працюють на вашому iPhone.'],['Інша мова — поруч.','Перемикайтеся системним глобусом.'],['Tacet','Пишіть. Диктуйте. Продовжуйте.']]}
variables=[{'id':f'title{i}','type':'string','label':f'Beat {i+1} title','default':c[0]} for i,c in enumerate(copy[language])]+[{'id':f'body{i}','type':'string','label':f'Beat {i+1} detail','default':c[1]} for i,c in enumerate(copy[language])]+[{'id':'source','type':'string','label':'Actual UI recording','default':f'assets/practice-{language}.mp4'}]
style='''@font-face{font-family:Manrope;src:url(assets/fonts/manrope.woff2)}*{box-sizing:border-box;margin:0}html,body{width:886px;height:1920px;overflow:hidden;background:#f5f8fc}#main{position:relative;width:886px;height:1920px;font-family:Manrope,sans-serif;color:#142235}.clip{position:absolute;inset:0}.ground{position:absolute;inset:0;background:#f5f8fc}#capture{position:absolute;left:0;top:0;width:886px;height:1920px;object-fit:contain}'''
index='''<!doctype html><html lang="en" data-composition-variables='''+"'"+json.dumps(variables,ensure_ascii=False)+"'"+'''><head><meta charset="utf-8"><script src="assets/gsap.min.js"></script><style>'''+style+'''</style></head><body><div id="main" data-composition-id="main" data-width="886" data-height="1920" data-duration="18" data-start="0"><div class="ground"></div><video id="capture" class="clip" data-start="0" data-duration="18" data-track-index="0" data-media-start="0" data-var-src="source" src="assets/practice-en.mp4" muted playsinline></video>'''
starts=[0,3.7,7,10,15];ends=[3.7,7,10,15,18]
for i,(s,e) in enumerate(zip(starts,ends)):
 index+=f'<div id="beat-{i}" class="clip" data-composition-id="beat{i}" data-composition-src="compositions/beat{i}.html" data-start="{s}" data-duration="{e-s}" data-track-index="1" data-track-kind="graphics" data-width="886" data-height="1920" data-beat="{i+1}"></div>'
 text,detail=copy[language][i]
 scene=f'''<template><style>#root{{position:absolute;inset:0;font-family:Manrope,sans-serif;color:#142235}}@font-face{{font-family:Manrope;src:url(assets/fonts/manrope.woff2)}}.panel{{position:absolute;left:0;top:130px;width:886px;height:315px;padding:42px 54px;background:#fff}}h1{{font-size:{58 if i!=4 else 70}px;line-height:1.15;font-weight:800;letter-spacing:-1.7px;margin-bottom:20px}}p{{font-size:29px;line-height:1.4;font-weight:600;max-width:760px;color:#354b67}}.rule{{height:5px;width:90px;background:#367df5;margin-bottom:22px}}.mark{{width:70px;height:70px;border-radius:16px;margin-bottom:16px}}</style><div id="root" data-composition-id="beat{i}" data-width="886" data-height="1920"><div id="label-{i}" class="clip" data-start="0" data-duration="{e-s}" data-track-index="0" data-layout-allow-occlusion><div class="panel"><div id="panel-{i}">'''
 if i==4:scene+='<img class="mark" src="assets/app-icon.png" alt="Tacet">'
 else:scene+='<div class="rule"></div>'
 scene+=f'''<h1 data-var-text="title{i}">{text}</h1><p data-var-text="body{i}">{detail}</p></div></div></div></div><script>const tl=gsap.timeline({{paused:true}});tl.fromTo('#panel-{i}',{{y:10,opacity:{1 if i==0 else 0}}},{{y:0,opacity:1,duration:0.24,ease:'power2.out'}},0);window.__timelines['beat{i}']=tl;</script></template>'''
 (root/f'compositions/beat{i}.html').write_text(scene)
index+='</div><script>window.__timelines=window.__timelines||{};window.__timelines.main=gsap.timeline({paused:true});</script></body></html>'
index=index.replace('src="assets/practice-en.mp4"',f'src="assets/practice-{language}.mp4"').replace('<html lang="en"',f'<html lang="{language}"')
(root/'index.html').write_text(index)
for lang,lines in copy.items():
 vals={f'title{i}':c[0] for i,c in enumerate(lines)}|{f'body{i}':c[1] for i,c in enumerate(lines)}|{'source':f'assets/practice-{lang}.mp4'}
 (root/f'variables-{lang}.json').write_text(json.dumps(vals,ensure_ascii=False,indent=2)+'\n')
