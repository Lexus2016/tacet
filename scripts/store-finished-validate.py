#!/usr/bin/env python3
"""Validate mastered delivery files, video-stream parity and accessible caption words.
Перевірити кінцеві файли,незмінність відеопотоку й слова доступних субтитрів.
"""
from pathlib import Path
import json,hashlib,subprocess,re,unicodedata
root=Path(__file__).resolve().parents[1]/'marketing/app-store84/promo-v2'
def video_hash(path):
 return subprocess.check_output(['ffmpeg','-hide_banner','-loglevel','error','-i',str(path),'-map','0:v:0','-c','copy','-f','hash','-hash','sha256','-'],text=True).strip()
results=[]
for lang in json.loads((root/'copy.json').read_text()):
 out=root/'evidence/finished'/lang
 receipt=json.loads((out/'master.json').read_text());video=root/receipt['file']
 assert hashlib.sha256(video.read_bytes()).hexdigest()==receipt['sha256']
 probe=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-show_format','-of','json',str(video)],text=True))
 v=next(x for x in probe['streams'] if x['codec_type']=='video');a=next(x for x in probe['streams'] if x['codec_type']=='audio')
 assert (v['width'],v['height'],v['codec_name'],v['r_frame_rate'],v['pix_fmt'])==(1080,1920,'h264','30/1','yuv420p')
 assert a['codec_name']=='aac' and abs(float(probe['format']['duration'])-30)<.05
 assert -16.5<=float(receipt['loudness_lufs'])<=-13 and float(receipt['true_peak_db'])<=-1.4
 source=root/'renders'/f'tacet-{lang}-timed.mp4' if receipt['narrated'] else root/'renders'/f'tacet-{lang}-promo-v2.mp4'
 assert video_hash(source)==video_hash(video),'Video changed during audio master: '+lang
 plan=json.loads((root/f'finish/{lang}.json').read_text()) if receipt['narrated'] else {'starts':[0,5,12,19,25],'resultDelays':{'2':2.2,'3':2.2}}
 sample_times=[1,(plan['starts'][1]+plan['starts'][2])/2,plan['starts'][2]+plan['resultDelays']['2']+.4,plan['starts'][3]+plan['resultDelays']['3']+.4,28]
 select='+'.join(f'eq(n\\,{round(t*30)})' for t in sample_times)
 subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-i',str(video),'-vf',f'select={select},scale=360:640,tile=5x1','-frames:v','1','-q:v','2',str(out/'decoded-final.jpg')],check=True,timeout=30)
 receipt.update({'codec_verified':True,'video_stream_matches_source':True,'seconds':float(probe['format']['duration'])});results.append(receipt)
word_counts={}
for receipt in results:
 if not receipt['narrated']:continue
 lang=receipt['language']
 data=json.loads((root/f'assets/voice/{lang}-words.json').read_text());words=data['words']
 assert hashlib.sha256((root/f'assets/voice/{lang}-source.mp3').read_bytes()).hexdigest()==data['source_sha256'],lang+' source audio mismatch'
 def letters(text):return ''.join(c for c in unicodedata.normalize('NFKC',text).casefold() if c.isalnum())
 assert letters(' '.join(w['word'] for w in words))==letters(json.loads((root/'copy.json').read_text())[lang]['narration']),lang+' source transcript mismatch'
 timed=json.loads((root/f'assets/voice/{lang}-timed-words.json').read_text())
 assert [w['word'] for w in words]==[w['word'] for w in timed],lang+' missing narration words'
 assert all(0<=w['start']<=w['end']<30 for w in timed),lang+' invalid word timing'
 assert all(a['end']<=b['start']+.001 for a,b in zip(timed,timed[1:])),lang+' overlapping words'
 srt=(root/f'renders/tacet-{lang}-final.srt').read_text()
 captions=[]
 for block in srt.strip().split('\n\n'):
  lines=block.splitlines();assert re.fullmatch(r'\d+',lines[0]) and ' --> ' in lines[1]
  captions.extend(' '.join(lines[2:]).split())
 assert captions==' '.join(w['word'] for w in words).split(),lang+' caption text mismatch'
 plan=json.loads((root/f'finish/{lang}.json').read_text())
 for scene in (2,3):
  delay=plan['resultDelays'][str(scene)]
  assert plan['durations'][scene]-delay-.2>=1.5,lang+' result hold too short'
  if 'sourceBoundaryWordIndices' in plan:
   end_index=plan['sourceBoundaryWordIndices'][scene-1]-1
   assert timed[end_index]['end']<=plan['starts'][scene]+delay+.001,lang+' result precedes instruction'
 word_counts[lang]=len(timed)
spend=json.loads((root/'evidence/narration-spend.json').read_text())
assert spend['batch_spent_credits']<=253 and spend['batch_spent_credits']==sum(x['settled_credits'] for x in spend['jobs'])
result={'videos':len(results),'with_music':len(results),'with_narration':sum(r['narrated'] for r in results),'narration_words_preserved':word_counts,'spent_credits':spend['total_narration_spent_credits'],'additional_narration_approval_pending':False,'approved_additional_cap':253,'audio_auditioned_by_human':False,'app_store_uploaded':False,'results':results}
assert result['videos']==12 and result['with_narration']==11
(root/'evidence/finished/final-validation.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps({k:v for k,v in result.items() if k!='results'}))
