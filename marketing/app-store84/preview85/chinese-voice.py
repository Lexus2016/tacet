"""Generate the Mandarin narration and non-shipping ASR input with Kokoro.
Створити китайську начитку та окремий тестовий запис для розпізнавання.
Dependencies / Залежності: kokoro==0.9.4, misaki[zh]==0.9.4, soundfile.
"""
from pathlib import Path
import numpy as np
import soundfile as sf
import torch
from kokoro import KModel, KPipeline

repo = 'hexgrad/Kokoro-82M-v1.1-zh'
destination = Path(__file__).resolve().parent/'audio'
destination.mkdir(exist_ok=True)
torch.set_num_threads(4)
model = KModel(repo_id=repo).to('cpu').eval()
speech = KPipeline(lang_code='z', repo_id=repo, model=model)
lines = ['下次回消息，试试直接说出来。','说一句，键盘就能把它转成文字。',
         '要把消息改短？选中文字，说出你的要求。','需要翻译时，也可以直接说。',
         '在同一块键盘上，写下你想说的话。']
samples = dict(enumerate(lines))
samples['sample'] = '我会在星期五早上发送报告。'
for name,text in samples.items():
    pieces = [result.audio.numpy() for result in speech(text,voice='zf_001',speed=1)]
    sf.write(destination/f'zh-{name}.wav',np.concatenate(pieces),24000)
