#!/usr/bin/env python3
"""Validate delivered store assets, provenance hashes and video specifications.
Перевірити матеріали магазину, контрольні суми походження й параметри відео.
"""
from pathlib import Path
import json, hashlib, struct, subprocess
root=Path(__file__).resolve().parents[1]/'marketing/app-store84'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def png_size(p):
 data=p.read_bytes();assert data[:8]==b'\x89PNG\r\n\x1a\n',str(p)
 return struct.unpack('>II',data[16:24])
locales=json.loads((root/'locales.json').read_text());assert len(locales)==12
shots=json.loads((root/'evidence/screenshots.json').read_text());assert len(shots)==144
raw=json.loads((root/'evidence/raw-captures.json').read_text());assert len(raw)==72
for item in raw:
 p=root/item['file'];assert sha(p)==item['sha256'],str(p)
 assert item['actual_extension_seen'] and item['native_mic'],str(p)
for key,copy in locales.items():
 for size in [(1320,2868),(1206,2622)]:
  files=list((root/'screenshots'/copy['storeLocale']/f'{size[0]}x{size[1]}').glob('*.png'));assert len(files)==6
  for p in files:assert png_size(p)==size,str(p)
 fields={'subtitle':'subtitle.txt','keywords':'keywords.txt','promo':'promotional-text.txt','description':'description.txt'}
 for field,file in fields.items():assert (root/'metadata'/copy['storeLocale']/file).read_text()==copy[field]+'\n'
for item in shots:assert item['text_fit']
video=[]
for language in ['en','uk']:
 for kind,width in [('app-store',886),('social',1080)]:
  p=root/'video/renders'/f'tacet-{language}-{kind}.mp4'
  probe=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-show_format','-of','json',str(p)],text=True))
  streams=probe['streams'];v=next(s for s in streams if s['codec_type']=='video')
  assert (v['width'],v['height'])==(width,1920),str(p)
  assert v['codec_name']=='h264' and v['pix_fmt']=='yuv420p',str(p)
  assert v['r_frame_rate']=='30/1' and abs(float(probe['format']['duration'])-18)<.04,str(p)
  assert p.stat().st_size<500_000_000 and not any(s['codec_type']=='audio' for s in streams)
  video.append({'file':str(p.relative_to(root)),'width':width,'height':1920,'duration':float(probe['format']['duration']),'fps':30,'codec':'h264','pixel_format':v['pix_fmt'],'silent_by_design':True,'bytes':p.stat().st_size,'sha256':sha(p)})
(root/'evidence/videos.json').write_text(json.dumps(video,indent=2)+'\n')
result={'locales':12,'metadata_fields':len(list((root/'metadata').rglob('*.txt'))),'raw_captures':len(raw),'screenshots':len(shots),'videos':len(video),'metadata_exact_match':True,'raw_hashes_match':True,'png_dimensions_match':True,'text_fit_passed':True,'video_specs_passed':True,'apple_fields_applied':False,'app_review_submitted84':False,'sandbox_purchase_verified':False,'reviewer_fresh_login_verified':False}
assert result['metadata_fields']==60
(root/'evidence/final-validation.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps(result))
