#!/usr/bin/env python3
"""Encode the multilingual store previews from actual screen recordings.
Скласти мовні ролики магазину зі справжніх записів екрана.
"""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]/'marketing/app-store84'
source = root/'preview85'
def ffmpeg(*args):
    subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-nostdin','-y',*map(str,args)],check=True)
def read(path):
    return json.loads(path.read_text())
def duration(path):
    return float(subprocess.check_output(['ffprobe','-v','error','-show_entries','format=duration',
                                         '-of','csv=p=0',str(path)],text=True))

def chinese_sound(destination):
    starts = [0.25,5.2,12.2,19.2,25.2]
    args = ['-i',root/'promo-v2/assets/audio/music-bed.wav']
    filters = []
    for index,start in enumerate(starts):
        audio = source/f'audio/zh-{index}.wav'
        assert start+duration(audio)<30
        args.extend(['-i',audio])
        filters.append(f'[{index+1}:a]adelay={round(start*1000)}:all=1[v{index}]')
    filters.append('[0:a]' + ''.join(f'[v{i}]' for i in range(5)) +
                   'amix=inputs=6:normalize=0,loudnorm=I=-16:TP=-1.8:LRA=8[a]')
    ffmpeg(*args,'-filter_complex',';'.join(filters),'-map','[a]','-t','30','-ar','48000','-ac','2',
           '-c:a','aac','-b:a','256k',destination)

def encode(locale,headings,work):
    manifest=read(source/'sources.json')
    actual=manifest[locale]
    shots=read(source/'clips'/f'{actual}.json')['stages']
    starts=read(root/f'promo-v2/finish/{locale}.json')['starts'] if locale!='zh' else [0,5,12,19,25]
    frames=[round(s*30) for s in starts]+[900]
    assets=['dictate','dictate','edit','translate','dictate']
    args=[]
    filters=[]
    for index,scene in enumerate(assets):
        info=shots[scene]
        video=source/'clips'/info['file']
        mark=info['result_at']
        # Lead with the actual insertion, then hold the readable result.
        # Починаємо зі справжнього вставлення, потім залишаємо час прочитати.
        if index==0: seek=max(0,mark-1.65)
        elif index in (1,4): seek=min(mark+.25,duration(video)-.65)
        else: seek=0
        args.extend(['-ss',f'{seek:.3f}','-i',video,'-i',headings/f'{locale}-{index}.png'])
        n=frames[index+1]-frames[index]
        # Two unchanged crops of one screen keep the exercise field and keyboard legible.
        # Два фрагменти одного кадру зберігають читабельними поле вправи й клавіатуру.
        upper = ('crop=1320:424:0:1032,scale=886:284,pad=886:554:0:110:white'
                 if scene=='dictate' else 'crop=1320:826:0:674,scale=886:554')
        filters.extend([
            f'[{2*index}:v]fps=30,tpad=stop_mode=clone:stop_duration=30,trim=end_frame={n},setpts=PTS-STARTPTS,split=2[up{index}][down{index}]',
            f'[up{index}]{upper},setsar=1[u{index}]',
            f'[down{index}]crop=1320:1052:0:1816,scale=886:706,setsar=1[d{index}]',
            f'[{2*index+1}:v]format=yuv420p,setsar=1,tpad=stop_mode=clone:stop_duration=30,fps=30,trim=end_frame={n},setpts=PTS-STARTPTS[h{index}]',
            f'[h{index}][u{index}][d{index}]vstack=inputs=3:shortest=1,format=yuv420p[v{index}]'])
    filters.append(''.join(f'[v{i}]' for i in range(5))+'concat=n=5:v=1:a=0[out]')
    audio=root/f'promo-v2/renders/tacet-{locale}-final.mp4'
    if locale=='zh':
        audio=work/'zh.m4a'
        chinese_sound(audio)
        promo=source/'tacet-zh-promo-voiced.mp4'
        ffmpeg('-i',root/'promo-v2/renders/tacet-zh-final.mp4','-i',audio,'-map','0:v:0','-map','1:a:0',
               '-c','copy','-movflags','+faststart',promo)
    out=work/f'{locale}.mp4'
    ffmpeg(*args,'-i',audio,'-filter_complex_threads','3','-filter_complex',';'.join(filters),
           '-map','[out]','-map','10:a:0','-t','30','-r','30','-c:v','libx264','-threads','6',
           '-preset','veryfast','-profile:v','high','-level:v','4.0','-pix_fmt','yuv420p',
           '-b:v','11M','-minrate','11M','-maxrate','11M','-bufsize','11M','-x264-params','nal-hrd=cbr',
           '-ar','48000','-ac','2','-c:a','aac','-b:a','256k','-movflags','+faststart',out)
    assert abs(duration(out)-30)<.05,locale
    out.replace(root/f'upload/tacet-{locale}-preview.mp4')
    print(locale,flush=True)

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('locales',nargs='*')
args=parser.parse_args()
(root/'upload').mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(dir=root/'upload') as temp:
    work=Path(temp)
    headings=work/'headings'
    subprocess.run(['node',str(root.parents[1]/'scripts/store-preview-headings.mjs'),str(headings)],check=True)
    for key in args.locales or read(source/'copy.json'): encode(key,headings,work)
