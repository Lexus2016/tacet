#!/usr/bin/env python3
"""Build a voice-timed delivery composition from the reviewed visual source.
Створити кінцеву композицію, узгоджену з голосом, із перевіреного джерела.
"""
from pathlib import Path
import argparse, json, subprocess, re
repo = Path(__file__).resolve().parents[1]
root = repo / 'marketing/app-store84/promo-v2'
parser = argparse.ArgumentParser()
parser.add_argument('language')
args = parser.parse_args()
lang = args.language
plan = json.loads((root / f'finish/{lang}.json').read_text())
voice = root / f'assets/voice/{lang}-source.mp3'
words = json.loads((root / f'assets/voice/{lang}-words.json').read_text())['words']
assert voice.is_file() and len(plan['starts']) == 5
segments = plan['voiceSegments']
# Render chunks independently to avoid shared decoder timestamp scheduling. / Окремі фрагменти уникають спільних часових позначок декодера.
chunks=[]
for i,segment in enumerate(segments):
    chunk=Path('/tmp')/f'tacet-{lang}-voice-{i}.wav'
    subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-i',str(voice),'-af',f"atrim=start={segment['in']}:end={segment['out']},asetpts=PTS-STARTPTS,atempo={plan['tempo']}",str(chunk)],check=True,timeout=30)
    chunks.append(chunk)
filters=[f"[{i}:a]adelay={round(segment['start']*1000)}:all=1[a{i}]" for i,segment in enumerate(segments)]
filters.append(''.join(f'[a{i}]' for i in range(len(segments)))+f'amix=inputs={len(segments)}:duration=longest:normalize=0,apad=whole_dur=30[out]')
finished_voice=root/f'assets/voice/{lang}-timed.wav'
command=['ffmpeg','-hide_banner','-loglevel','error','-y']
for chunk in chunks:command+=['-i',str(chunk)]
subprocess.run(command+['-filter_complex',';'.join(filters),'-map','[out]','-ar','48000','-t','30',str(finished_voice)],check=True,timeout=30)
probe=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_format','-of','json',str(finished_voice)],text=True))
assert abs(float(probe['format']['duration'])-30)<.01 and 2_000_000<finished_voice.stat().st_size<6_000_000
# Preserve all words and emit accessible sidecar captions. / Зберегти всі слова й окремі доступні субтитри.
retimed = []
for word in words:
    midpoint = (word['start'] + word['end']) / 2
    segment = next(s for s in segments if s['in'] <= midpoint < s['out'])
    begin = segment['start'] + (word['start'] - segment['in']) / plan['tempo']
    end = segment['start'] + (min(word['end'], segment['out']) - segment['in']) / plan['tempo']
    retimed.append({'word': word['word'], 'start': max(0,begin), 'end': min(30,end)})
assert len(retimed) == len(words) and retimed[-1]['end'] < 30
assert all(0 <= word['start'] <= word['end'] < 30 for word in retimed)
assert all(a['end'] <= b['start'] + .001 for a,b in zip(retimed,retimed[1:]))
(root / f'assets/voice/{lang}-timed-words.json').write_text(json.dumps(retimed,ensure_ascii=False,indent=2)+'\n')
def stamp(seconds):
    ms = round(seconds * 1000)
    return f'{ms//3600000:02}:{ms//60000%60:02}:{ms//1000%60:02},{ms%1000:03}'
groups=[]; group=[]
for word in retimed:
    if group and (len(group)>=6 or word['start']-group[-1]['end']>.6):groups.append(group);group=[]
    group.append(word)
    if re.search(r'[.!?。！？]$',word['word']):groups.append(group);group=[]
if group:groups.append(group)
(root / 'renders' / f'tacet-{lang}-final.srt').write_text('\n\n'.join(f"{i+1}\n{stamp(g[0]['start'])} --> {stamp(g[-1]['end'])}\n"+' '.join(w['word'] for w in g) for i,g in enumerate(groups))+'\n')
work = Path('/tmp') / f'tacet-premium-{lang}'
subprocess.run(['python3',str(repo/'scripts/store-promo-build.py'),lang,'--output',str(work)],check=True)
index = (work/'index.html').read_text()
old_starts=[0,5,12,19,25]; old_durations=[5,7,7,6,5]
for i,(start,duration) in enumerate(zip(plan['starts'],plan['durations'])):
    old=f'data-start="{old_starts[i]}" data-duration="{old_durations[i]}"'
    index=index.replace(old,f'data-start="{start}" data-duration="{duration}"')
index=index.replace('</div><script>window.__timelines', f'<audio id="narration" class="clip" data-start="0" data-duration="30" data-track-index="1" data-track-kind="audio" src="assets/voice/{lang}-timed.wav"></audio></div><script>window.__timelines')
(work/'index.html').write_text(index)
for i in (2,3):
    path=work/f'compositions/scene{i}.html'
    text=path.read_text().replace("duration:.2},2.2)","duration:.2},"+str(plan['resultDelays'][str(i)])+")")
    assert text != path.read_text(), 'Result timing replacement missing'
    path.write_text(text)
print(json.dumps({'language':lang,'project':str(work),'timed_words':len(retimed),'last_word_end':retimed[-1]['end']}))
