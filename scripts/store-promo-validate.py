#!/usr/bin/env python3
"""Validate localized promo exports and decode actual delivery frames.
Перевірити мовні рекламні файли й декодувати кадри кінцевого відео.
"""
from pathlib import Path
import hashlib, json, subprocess
root = Path(__file__).resolve().parents[1] / 'marketing/app-store84/promo-v2'
copy = json.loads((root / 'copy.json').read_text())
examples = json.loads((root / 'examples.json').read_text())
provenance = json.loads((root / 'capture-provenance.json').read_text())
assert set(copy) == set(examples) and len(copy) == 12
assert len(provenance) == 72
assert len({item['file'] for item in provenance}) == 72
for item in provenance:
    path = root / item['file']
    assert item['real_extension_seen']
    assert hashlib.sha256(path.read_bytes()).hexdigest() == item['sha256'], str(path)
    kind = item['example']
    field = 'long' if kind == 'selected' else 'short' if kind == 'translate-selected' else kind
    assert item['text'] == examples[item['language']][field]
results = []
for language, text in copy.items():
    assert len(text['titles']) == len(text['details']) == 5 and text['narration']
    evidence = root / 'evidence' / language
    report = json.loads((evidence / 'check.json').read_text())
    assert report['ok'] and not report['browserSkipped']
    for section in ['lint', 'runtime', 'layout', 'contrast']:
        assert report[section]['errorCount'] == 0
    assert (evidence / 'review-phone.jpg').is_file()
    video = root / 'renders' / f'tacet-{language}-promo-v2.mp4'
    probe = json.loads(subprocess.check_output(['ffprobe', '-v', 'error', '-show_streams', '-show_format', '-of', 'json', str(video)], text=True))
    stream = next(s for s in probe['streams'] if s['codec_type'] == 'video')
    assert (stream['width'], stream['height']) == (1080, 1920)
    assert stream['codec_name'] == 'h264' and stream['pix_fmt'] == 'yuv420p'
    assert stream['r_frame_rate'] == '30/1'
    assert abs(float(probe['format']['duration']) - 30) < .04
    assert not any(s['codec_type'] == 'audio' for s in probe['streams'])
    frames = evidence / 'decoded-delivery.jpg'
    subprocess.run(['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-i', str(video), '-vf', 'select=eq(n\\,30)+eq(n\\,240)+eq(n\\,465)+eq(n\\,666)+eq(n\\,840),scale=360:640,tile=5x1', '-frames:v', '1', '-q:v', '2', str(frames)], check=True)
    source = Path('/tmp') / f'tacet-promo-v2-{language}'
    inputs = [source / 'index.html', source / 'hyperframes.json', *sorted((source / 'compositions').glob('scene*.html'))]
    inputs += [source / item['file'] for item in provenance if item['language'] == language]
    inputs += [source / 'assets/gsap.min.js', source / 'assets/fonts/manrope.woff2']
    if language in ('hi', 'zh'):
        inputs.append(source / ('assets/fonts/noto-devanagari.ttf' if language == 'hi' else 'assets/fonts/noto-sc.ttf'))
    source_hashes = {str(p.relative_to(source)): hashlib.sha256(p.read_bytes()).hexdigest() for p in inputs}
    results.append({'language': language, 'source_project': str(source), 'source_hashes': source_hashes, 'file': str(video.relative_to(root)), 'seconds': 30, 'width': 1080, 'height': 1920, 'fps': 30, 'codec': 'h264', 'silent_visual_draft': True, 'bytes': video.stat().st_size, 'sha256': hashlib.sha256(video.read_bytes()).hexdigest(), 'decoded_frames': str(frames.relative_to(root)), 'checks_passed': True})
receipt = {'locales': len(copy), 'native_captures': len(provenance), 'videos': len(results), 'audio_generated': False, 'paid_credits_spent': 0, 'apple_uploaded': False, 'results': results}
(root / 'evidence/final-validation.json').write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + '\n')
print(json.dumps({k: v for k, v in receipt.items() if k != 'results'}))
