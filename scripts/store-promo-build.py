#!/usr/bin/env python3
"""Build a benefit-led, editable product explainer using actual keyboard captures.
Створити редагований рекламний ролик про користь зі справжніми знімками клавіатури.
"""
from pathlib import Path
import json,sys,html,shutil,argparse
master=Path(__file__).resolve().parents[1]/'marketing/app-store84/promo-v2'
parser=argparse.ArgumentParser();parser.add_argument('language',nargs='?',default='en');parser.add_argument('--output',type=Path);args=parser.parse_args();lang=args.language
root=args.output or master;root.mkdir(parents=True,exist_ok=True)
if root!=master:
 if (root/'assets').is_symlink():(root/'assets').unlink()
 shutil.copytree(master/'assets',root/'assets',dirs_exist_ok=True)
 shutil.copy(master/'hyperframes.json',root/'hyperframes.json')
 (root/'meta.json').write_text(json.dumps({'id':'tacet-promo-'+lang,'name':'Tacet '+lang}))
c=json.loads((master/'copy.json').read_text())[lang];(root/'compositions').mkdir(exist_ok=True)
starts=[0,5,12,19,25];durations=[5,7,7,6,5]
variables=[]
for i in range(5):
 for field,value in [('title',c['titles'][i]),('detail',c['details'][i])]:variables.append({'id':f'{field}{i}','type':'string','label':f'{field} {i+1}','default':value})
for field in ['commandShort','commandTranslate','example','cta','legal']:variables.append({'id':field,'type':'string','label':field,'default':c[field]})
index='<!doctype html><html lang="'+lang+'" data-composition-variables=\''+html.escape(json.dumps(variables,ensure_ascii=False),quote=True)+'\'><head><meta charset="utf-8"><script src="assets/gsap.min.js"></script><style>*{box-sizing:border-box;margin:0}html,body{width:1080px;height:1920px;overflow:hidden;background:#f5f8fc}.clip{position:absolute;inset:0}#main{position:relative;width:1080px;height:1920px}</style></head><body><div id="main" data-composition-id="main" data-width="1080" data-height="1920" data-duration="30" data-start="0">'
css='''@font-face{font-family:Manrope;src:url(assets/fonts/manrope.woff2);font-weight:200 800}*{box-sizing:border-box;margin:0}#root{position:absolute;inset:0;font-family:Manrope,sans-serif;color:#142235;background:#f5f8fc}.ground{position:absolute;inset:0;background:#f5f8fc}.copy{position:absolute;left:120px;top:260px;width:760px}h1{font-size:76px;font-weight:800;line-height:1.08;letter-spacing:-3px;white-space:pre-line;max-width:760px}p{font-size:40px;font-weight:500;line-height:1.35;margin-top:32px;max-width:760px;color:#3a506b}.rule{width:100px;height:7px;background:#367df5;margin-bottom:34px}.stage{position:absolute;left:90px;top:790px;width:900px;height:1000px;border:2px solid #d6e1ef;border-radius:40px;background:#fff;overflow:hidden}.message{position:absolute;left:0;right:0;top:0;height:320px;overflow:hidden}.message img{position:absolute;width:100%;left:0;top:-128px}.keyboard{background-size:100% auto;background-position:bottom center;background-repeat:no-repeat;position:absolute;left:0;right:0;bottom:0;height:680px;overflow:hidden}.keyboard img{position:absolute;left:0;bottom:0;width:100%}.example{position:absolute;left:120px;top:735px;width:760px;font-size:30px;line-height:1.35;color:#52657e}.command{position:absolute;left:120px;top:630px;max-width:760px;padding:18px 26px;background:#dceaff;border-left:6px solid #367df5;font-size:36px;font-weight:800;line-height:1.2}.stageLayer{position:absolute;inset:0}.brand{color:#fff;position:absolute;left:120px;top:320px;display:flex;gap:28px;align-items:center;font-size:64px;font-weight:800}.brand img{width:106px;height:106px;border-radius:24px}.endcopy{position:absolute;left:120px;top:450px;width:760px}.endcopy h1{font-size:88px;color:#fff}.endcopy p{color:#d4e2f4}.cta{position:absolute;left:120px;top:800px;font-size:44px;font-weight:800;color:#a8ceff}.legal{position:absolute;left:120px;top:900px;font-size:30px;line-height:1.35;max-width:680px;color:#d4e2f4}.dark{background:#142235}.endstage{top:1050px;height:620px}.endstage .keyboard{height:620px}.mic-ring{position:absolute;left:25px;top:340px;width:64px;height:64px;border:5px solid #367df5;border-radius:50%;pointer-events:none}.clip{position:absolute;inset:0}'''
def stage_layer(kind,identity,keyboard_only=False):
 source=f'assets/raw/{lang}-{kind}.png'
 return '<div class="stageLayer" id="'+identity+'">'+('' if keyboard_only else f'<div class="message"><img src="{source}" alt="Illustrative message in actual text field"></div>')+f'<div class="keyboard" style="background-image:url({source})" role="img" aria-label="Actual Tacet keyboard"></div></div>'
for i,(start,duration) in enumerate(zip(starts,durations)):
 index+=f'<div id="scene-{i}" class="clip" data-composition-id="scene{i}" data-composition-src="compositions/scene{i}.html" data-width="1080" data-height="1920" data-start="{start}" data-duration="{duration}" data-track-index="0" data-track-kind="graphics" data-beat="scene{i}"></div>'
 body='<div id="root" data-composition-id="scene'+str(i)+'" data-width="1080" data-height="1920">'
 if i<4:
  body+='<div class="ground"></div><div id="copy-'+str(i)+'" class="copy"><div class="rule"></div><h1 data-var-text="title'+str(i)+'">'+html.escape(c['titles'][i])+'</h1><p data-var-text="detail'+str(i)+'">'+html.escape(c['details'][i])+'</p></div>'
  if i in (2,3):
   key='commandShort' if i==2 else 'commandTranslate';body+=f'<div class="command" id="command-{i}" data-var-text="{key}">{html.escape(c[key])}</div>'
  body+='<div class="stage" data-layout-allow-overflow>'
  if i==2:body+=stage_layer('selected','original-2')+stage_layer('short','result-2')
  elif i==3:body+=stage_layer('translate-selected','original-3')+stage_layer('translated','result-3')
  else:body+=stage_layer('raw' if i==0 else 'long',f'original-{i}')
  body+=('<div class="mic-ring" id="mic-ring-'+str(i)+'"></div>' if i in (2,3) else '')+' </div><div class="example" data-var-text="example">'+html.escape(c['example'])+'</div>'
 else:
  body+='<div class="ground dark"></div><div class="brand" id="brand"><img src="assets/app-icon.png" alt="Tacet"><span>Tacet</span></div><div class="endcopy"><h1 data-var-text="title4">'+html.escape(c['titles'][4])+'</h1><p data-var-text="detail4">'+html.escape(c['details'][4])+'</p></div><div class="cta" id="invitation" data-var-text="cta">'+html.escape(c['cta'])+'</div><div class="stage endstage" data-layout-allow-overflow>'+stage_layer('short','final-keyboard',True)+'</div><div class="legal" data-var-text="legal">'+html.escape(c['legal'])+'</div>'
 body+='</div>'
 tl="const tl=gsap.timeline({paused:true});"
 if i<4:
  tl+=f"tl.fromTo('#copy-{i}',{{y:14,opacity:{1 if i==0 else 0}}},{{y:0,opacity:1,duration:.24,ease:'power2.out'}},0);"
 if i in (2,3):
  tl+=f"tl.fromTo('#command-{i}',{{x:-18,opacity:0}},{{x:0,opacity:1,duration:.24,ease:'power2.out'}},.3);tl.fromTo('#result-{i}',{{opacity:0}},{{opacity:1,duration:.2}},2.2);"
 if i==4:tl+="tl.fromTo('#brand',{y:12,opacity:0},{y:0,opacity:1,duration:.3,ease:'power2.out'},.15);tl.fromTo('#invitation',{x:-20,opacity:0},{x:0,opacity:1,duration:.3,ease:'power2.out'},2);"
 tl+=f"window.__timelines['scene{i}']=tl;"
 family='NotoDevanagari' if lang=='hi' else 'NotoSC' if lang=='zh' else 'Manrope'
 fontcss='@font-face{font-family:NotoDevanagari;src:url(assets/fonts/noto-devanagari.ttf);font-weight:100 900}@font-face{font-family:NotoSC;src:url(assets/fonts/noto-sc.ttf);font-weight:100 900}'
 localcss=css.replace('font-family:Manrope,sans-serif','font-family:'+family+',Manrope,sans-serif')
 if lang in ('hi','zh'):localcss=localcss.replace('font-size:76px','font-size:72px').replace('line-height:1.08','line-height:1.18')
 if lang in ('de','fr','cs'):localcss=localcss.replace('font-size:76px','font-size:70px')
 (root/f'compositions/scene{i}.html').write_text('<template><style>'+fontcss+localcss+'</style>'+body+'<script>'+tl+'</script></template>')
index+='</div><script>window.__timelines=window.__timelines||{};window.__timelines.main=gsap.timeline({paused:true});</script></body></html>'
(root/'index.html').write_text(index)
print('Built promo source / Створено джерело:',lang)
