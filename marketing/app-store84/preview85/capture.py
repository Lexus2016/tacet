"""Record the shipping practice UI using a local audio fixture and Solo.
Запис справжньої вправи з локальним аудіоприкладом і Solo.
"""
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

root = Path(__file__).resolve().parent
sim = os.environ['TACET_STORE_SIMULATOR']
bundle = 'ua.rawira.tacet.ios'
docs = Path(subprocess.check_output(['xcrun','simctl','get_app_container',sim,bundle,'data'],text=True).strip())/'Documents'
clips = root/'clips'
clips.mkdir(exist_ok=True)
samples = {
    'en': ('Samantha','I will send the report on Friday morning.'),
    'uk': ('Lesya','Наступне повідомлення можна не набирати.'),
    'de': ('Anna','Ich schicke den Bericht am Freitagmorgen.'),
    'es': ('Mónica','Enviaré el informe el viernes por la mañana.'),
    'fr': ('Thomas','Je vous enverrai le rapport vendredi matin.'),
    'it': ('Alice','Invierò il rapporto venerdì mattina.'),
    'pl': ('Zosia','Wyślę raport w piątek rano.'),
    'pt': ('Joana','Vou enviar o relatório na sexta-feira de manhã.'),
    'ru': ('Milena','Я отправлю отчёт в пятницу утром.'),
    'cs': ('Zuzana','Pošlu vám zprávu zítra ráno.'),
    'hi': ('Lekha','मैं शुक्रवार सुबह रिपोर्ट भेजूँगा।'),
    'zh': ('Tingting','我会在星期五早上发送报告。'),
}

def wait_marker(name, seconds=35):
    limit = time.monotonic()+seconds
    while time.monotonic()<limit:
        if (docs/'failure').exists(): raise RuntimeError((docs/'failure').read_text())
        if (docs/name).exists(): return (docs/name).read_text()
        time.sleep(.1)
    raise TimeoutError(name)

def run(key):
    voice, sentence = samples[key]
    locale = 'uk' if key == 'uk' else 'en'
    if key == 'uk':
        source = root.parent/'promo-v2/assets/voice/uk-source.mp3'
        subprocess.run(['ffmpeg','-v','error','-y','-i',str(source),'-t','2.75','-ar','16000','-ac','1',str(docs/'input.wav')],check=True)
    elif key == 'zh':
        subprocess.run(['ffmpeg','-v','error','-y','-i',str(root/'audio/zh-sample.wav'),'-ar','16000','-ac','1',str(docs/'input.wav')],check=True)
    else:
        subprocess.run(['say','-v',voice,'-r','155','-o',str(docs/'fixture.aiff'),sentence],check=True)
        subprocess.run(['ffmpeg','-v','error','-y','-i',str(docs/'fixture.aiff'),'-ac','1','-ar',('48000' if key=='hi' else '16000'),str(docs/'input.wav')],check=True)
    receipt = {'language':key,'app_ui':locale,'input':sentence,'build':85,'stages':{}}
    for step,scene in [(2,'dictate'),(6,'edit'),(7,'translate')]:
        subprocess.run(['xcrun','simctl','terminate',sim,bundle],capture_output=True)
        for marker in ('failure','recognized','start','selected','model-path','field-ready'):
            (docs/marker).unlink(missing_ok=True)
        env=os.environ.copy()
        env.update(SIMCTL_CHILD_CAPTURE_LANG=key,SIMCTL_CHILD_CAPTURE_STEP=str(step))
        subprocess.run(['xcrun','simctl','launch',sim,bundle,'-AppleLanguages',f'({locale})','-AppleLocale',locale],env=env,check=True,stdout=subprocess.DEVNULL)
        wait_marker('model-path' if step==2 else 'field-ready')
        time.sleep(1.3)
        movie=clips/f'{key}-{scene}.mov'
        recorder=subprocess.Popen(['xcrun','simctl','io',sim,'recordVideo','--codec=h264','--force',str(movie)],stderr=subprocess.DEVNULL)
        start=time.monotonic()
        try:
            time.sleep(1.6)
            (docs/'start').touch()
            result=wait_marker('recognized' if step==2 else 'selected',45)
            if not result.strip():raise ValueError('Empty result')
            if step==2:
                (docs/'previous-transcript').write_text(result)
                receipt['transcript']=result
            elif result!=receipt['transcript']:raise ValueError('Selected text changed')
            receipt['stages'][scene]={'action_at':1.6,'result_at':round(time.monotonic()-start,2),'file':movie.name}
            time.sleep(1.8)
        finally:
            recorder.send_signal(signal.SIGINT)
            recorder.wait(timeout=15)
        print(key,scene,result,flush=True)
    (clips/f'{key}.json').write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+'\n')

keys = sys.argv[1:] or list(dict.fromkeys(json.loads((root/'sources.json').read_text()).values()))
failures = []
for key in keys:
    try: run(key)
    except Exception as error:
        print(key,'FAILED',str(error),flush=True)
        failures.append(key)
if failures: sys.exit(1)
