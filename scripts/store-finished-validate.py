#!/usr/bin/env python3
"""Validate mastered delivery files, video-stream parity and accessible caption words.
Перевірити кінцеві файли,незмінність відеопотоку й слова доступних субтитрів.
"""
from pathlib import Path
import json,hashlib,subprocess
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
 subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-i',str(video),'-vf','select=eq(n\\,30)+eq(n\\,240)+eq(n\\,465)+eq(n\\,660)+eq(n\\,840),scale=360:640,tile=5x1','-frames:v','1','-q:v','2',str(out/'decoded-final.jpg')],check=True,timeout=30)
 receipt.update({'codec_verified':True,'video_stream_matches_source':True,'seconds':float(probe['format']['duration'])});results.append(receipt)
words=json.loads((root/'assets/voice/en-words.json').read_text())['words'];timed=json.loads((root/'assets/voice/en-timed-words.json').read_text())
assert [w['word'] for w in words]==[w['word'] for w in timed]
assert all(0<=w['start']<=w['end']<=30 for w in timed)
result={'videos':len(results),'with_music':len(results),'with_narration':sum(r['narrated'] for r in results),'narration_words_preserved':len(timed),'spent_credits':25,'additional_narration_approval_pending':True,'additional_quote_credits':253,'audio_auditioned_by_human':False,'app_store_uploaded':False,'results':results}
(root/'evidence/finished/final-validation.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps({k:v for k,v in result.items() if k!='results'}))
