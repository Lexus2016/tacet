#!/usr/bin/env python3
"""Validate delivered store assets, provenance hashes and video specifications.
Перевірити матеріали магазину, контрольні суми походження й параметри відео.
"""
from pathlib import Path
import json, hashlib, struct, subprocess
root=Path(__file__).resolve().parents[1]/'marketing/app-store84'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def png_size(p):
 with p.open('rb') as stream: data=stream.read(26)
 assert data[:8]==b'\x89PNG\r\n\x1a\n',str(p)
 assert data[25] == 2, 'Expected RGB screenshot: ' + str(p)
 return struct.unpack('>II',data[16:24])
locales=json.loads((root/'locales.json').read_text());assert len(locales)==12
shots=json.loads((root/'evidence/screenshots.json').read_text());assert len(shots)==144
raw=json.loads((root/'evidence/raw-captures.json').read_text());assert len(raw)==72
for item in raw:
 p=root/item['file'];assert sha(p)==item['sha256'],str(p)
 assert item['actual_extension_seen'] and item['native_mic'],str(p)
for key,copy in locales.items():
 assert len(copy['keywords'].encode('utf-8')) <= 100, key
 assert all(term == term.strip() and len(term) >= 3 for term in copy['keywords'].split(',')), key
 assert (root/'metadata'/copy['storeLocale']/'name.txt').read_text() == 'Tacet\n'
 for size in [(1320,2868),(1206,2622)]:
  files=list((root/'screenshots'/copy['storeLocale']/f'{size[0]}x{size[1]}').glob('*.png'));assert len(files)==6
  for p in files:assert png_size(p)==size,str(p)
 fields={'subtitle':'subtitle.txt','keywords':'keywords.txt','promo':'promotional-text.txt','description':'description.txt'}
 for field,file in fields.items():assert (root/'metadata'/copy['storeLocale']/file).read_text()==copy[field]+'\n'
for item in shots:
 assert item['text_fit']
 boxes = {metric['tag']: metric['box'] for metric in item['metrics']}
 assert boxes['caption']['bottom'] < 860 and boxes['foot']['top'] > 2430, item['file']
video=[]
for language in locales:
 formats = [('app-store',886)]
 if language in ('en','uk'): formats.append(('social',1080))
 for kind,width in formats:
  p=root/'video/renders'/f'tacet-{language}-{kind}.mp4'
  if kind == 'app-store': p = root/'upload'/f'tacet-{language}-preview.mp4'
  probe=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-show_format','-of','json',str(p)],text=True))
  streams=probe['streams'];v=next(s for s in streams if s['codec_type']=='video')
  assert (v['width'],v['height'])==(width,1920),str(p)
  assert v['codec_name']=='h264' and v['pix_fmt']=='yuv420p',str(p)
  assert v['r_frame_rate']=='30/1' and abs(float(probe['format']['duration'])-(30 if kind=='app-store' else 18))<.04,str(p)
  assert p.stat().st_size<500_000_000
  audio = [stream for stream in streams if stream['codec_type'] == 'audio']
  if kind == 'app-store':
   assert v['level'] <= 40 and 10_000_000 <= int(v['bit_rate']) <= 12_000_000, p
   assert len(audio) == 1 and audio[0]['codec_name'] == 'aac' and audio[0]['channels'] == 2, p
   assert audio[0]['sample_rate'] in ('44100','48000') and abs(int(audio[0]['bit_rate'])-256_000) < 8000, p
  else:
   assert not audio, p
  video.append({'file':str(p.relative_to(root)),'width':width,'height':1920,'duration':float(probe['format']['duration']),'fps':30,'codec':'h264','pixel_format':v['pix_fmt'],'stereo_audio':bool(audio),'video_bps':int(v['bit_rate']),'bytes':p.stat().st_size,'sha256':sha(p)})
(root/'evidence/videos.json').write_text(json.dumps(video,indent=2)+'\n')
result={'locales':12,'metadata_fields':len(list((root/'metadata').rglob('*.txt'))),'raw_captures':len(raw),'screenshots':len(shots),'videos':len(video),'metadata_exact_match':True,'raw_hashes_match':True,'png_dimensions_match':True,'text_fit_passed':True,'video_specs_passed':True,'candidate_build':85,'screenshot_capture_build':84,'preview_capture_build':85,'apple_previews':len(locales),'apple_fields_applied':False,'candidate_submitted_by_this_check':False,'sandbox_purchase_verified':False,'reviewer_fresh_login_verified':False}
assert result['metadata_fields']==60
(root/'evidence/final-validation.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps(result))
