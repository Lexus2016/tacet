#!/usr/bin/env python3
"""Mix licensed music and available narration, normalize delivery audio, retain source files.
Змішати ліцензовану музику й наявну начитку, вирівняти звук, зберегти джерела.
"""
from pathlib import Path
import json, subprocess, re, argparse, hashlib
root=Path(__file__).resolve().parents[1]/'marketing/app-store84/promo-v2'
parser=argparse.ArgumentParser();parser.add_argument('languages',nargs='*');args=parser.parse_args()
languages=args.languages or list(json.loads((root/'copy.json').read_text()))
def normalize(source,target,level,voice_mode=False):
    prepare="highpass=f=80,acompressor=threshold=0.063:ratio=3:attack=10:release=140:makeup=2," if voice_mode else ""
    common=['ffmpeg','-hide_banner','-y','-i',str(source)]
    probe=subprocess.run(common+['-af',prepare+f'loudnorm=I={level}:TP=-2:LRA=11:print_format=json','-f','null','-'],capture_output=True,text=True,check=True,timeout=60)
    data=json.loads(re.findall(r'\{[^{}]*"input_i"[^{}]*\}',probe.stderr)[-1])
    filt=prepare+f"loudnorm=I={level}:TP=-2:LRA=11:measured_I={data['input_i']}:measured_TP={data['input_tp']}:measured_LRA={data['input_lra']}:measured_thresh={data['input_thresh']}:offset={data['target_offset']}:linear=true"
    subprocess.run(common+['-loglevel','error','-af',filt,'-ar','48000',str(target)],check=True,timeout=60)
    return data
for lang in languages:
    out=root/'evidence/finished'/lang;out.mkdir(parents=True,exist_ok=True)
    voice=root/f'assets/voice/{lang}-timed.wav'
    narrated=voice.exists()
    video=root/'renders'/f'tacet-{lang}-timed.mp4' if narrated else root/'renders'/f'tacet-{lang}-promo-v2.mp4'
    assert video.exists(),str(video)
    bed=root/'assets/audio/music-bed.wav'
    mix=Path('/tmp')/f'tacet-{lang}-mix.wav'
    if narrated:
        normalized=Path('/tmp')/f'tacet-{lang}-normalized-voice.wav'
        normalize(voice,normalized,-16,True)
        subprocess.run(['ffmpeg','-hide_banner','-loglevel','error','-y','-i',str(normalized),'-i',str(bed),'-filter_complex','[1:a]volume=0.5[m];[0:a][m]amix=inputs=2:normalize=0[out]','-map','[out]','-t','30',str(mix)],check=True,timeout=30)
    else:
        mix=bed
    master=Path('/tmp')/f'tacet-{lang}-master.wav'
    measured=normalize(mix,master,-14)
    final=root/'renders'/f'tacet-{lang}-final.mp4'
    def mux(gain=0):
        command=['ffmpeg','-hide_banner','-loglevel','error','-y','-i',str(video),'-i',str(master),'-map','0:v:0','-map','1:a:0','-c:v','copy']
        if gain:command+=['-af',f'volume={gain}dB']
        subprocess.run(command+['-c:a','aac','-b:a','192k','-t','30','-movflags','+faststart',str(final)],check=True,timeout=60)
    mux()
    verify=subprocess.run(['ffmpeg','-hide_banner','-i',str(final),'-af','loudnorm=I=-14:TP=-2:LRA=7:print_format=json','-f','null','-'],capture_output=True,text=True,check=True,timeout=60)
    actual=json.loads(re.findall(r'\{[^{}]*"input_i"[^{}]*\}',verify.stderr)[-1])
    gain=0
    # A small gain correction uses measured peak headroom, without extra compression. / Невелике підсилення використовує виміряний запас піків без додаткового стискання.
    if float(actual['input_i']) < -16.5:
        gain=round(min(-16.25-float(actual['input_i']),-1.65-float(actual['input_tp'])),2)
        assert gain>0,'Insufficient peak headroom: '+lang
        mux(gain)
        verify=subprocess.run(['ffmpeg','-hide_banner','-i',str(final),'-af','loudnorm=I=-14:TP=-2:LRA=7:print_format=json','-f','null','-'],capture_output=True,text=True,check=True,timeout=60)
        actual=json.loads(re.findall(r'\{[^{}]*"input_i"[^{}]*\}',verify.stderr)[-1])
    assert -16.5<=float(actual['input_i'])<=-13 and float(actual['input_tp'])<=-1.4,actual
    probe=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_streams','-show_format','-of','json',str(final)],text=True))
    assert abs(float(probe['format']['duration'])-30)<.05
    assert any(s['codec_type']=='audio' and s['codec_name']=='aac' for s in probe['streams'])
    result={'language':lang,'file':str(final.relative_to(root)),'narrated':narrated,'music':'Clouds / HoliznaCC0 / CC0','loudness_lufs':actual['input_i'],'true_peak_db':actual['input_tp'],'final_gain_db':gain,'bytes':final.stat().st_size,'sha256':hashlib.sha256(final.read_bytes()).hexdigest(),'voice_words_preserved':narrated,'apple_uploaded':False}
    (out/'master.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps(result),flush=True)
