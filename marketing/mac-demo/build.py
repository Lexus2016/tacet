"""Render localized Mac demo films. / Створює локалізовані ролики для Mac."""

import argparse
import concurrent.futures
import json
import math
import os
import re
import subprocess
from html import escape
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
MEDIA = ROOT / "docs/media"
PROMO = ROOT / "marketing/app-store84/promo-v2/assets"
WORK = ROOT / ".build/mac-demo"
# First and second sentence, edit instruction (omit touch actions), brand sign-off.
# Перші два речення, команда редагування без сенсорних дій, фінальна репліка.
CUTS = {
    "cs": [(0, 4), (5, 14), [(15, 19), (23, 26)], (43, 47)],
    "de": [(0, 6), (7, 14), [(15, 19), (23, 28)], (48, 52)],
    "en": [(0, 8), (9, 19), [(20, 30)], (52, 56)],
    "es": [(0, 7), (8, 19), [(20, 26), (30, 33)], (54, 58)],
    "fr": [(0, 7), (8, 18), [(19, 27), (31, 34)], (57, 62)],
    "hi": [(0, 5), (6, 17), [(18, 22), (25, 27)], (50, 53)],
    "it": [(0, 7), (8, 21), [(22, 28), (32, 35)], (54, 58)],
    "pl": [(0, 5), (6, 15), [(16, 20), (23, 26)], (43, 47)],
    "pt": [(0, 9), (10, 22), [(23, 29), (33, 37)], (56, 60)],
    "ru": [(0, 4), (5, 12), [(13, 16), (19, 22)], (38, 43)],
    "uk": [(0, 4), (5, 12), [(13, 20)], (40, 45)],
}
HOLD = {
    "en": "Hold right ⌘ and speak",
    "uk": "Утримуйте праву ⌘ і говоріть",
    "de": "Rechte ⌘ halten und sprechen",
    "cs": "Podržte pravou ⌘ a mluvte",
    "es": "Mantén pulsada la tecla ⌘ derecha y habla",
    "fr": "Maintenez la touche ⌘ droite et parlez",
    "hi": "दाईं ⌘ कुंजी दबाए रखें और बोलें",
    "it": "Tieni premuto ⌘ a destra e parla",
    "pl": "Przytrzymaj prawy ⌘ i mów",
    "pt": "Mantém a tecla ⌘ direita premida e fala",
    "ru": "Удерживайте правую ⌘ и говорите",
    "zh-Hans": "按住右侧 ⌘ 键，说出你的消息",
}
FPS = 30


def run(args):
    subprocess.run(args, check=True, stdout=subprocess.DEVNULL)


def timestamp(value):
    ms = round(value * 1000)
    return f"00:{ms // 60000:02d}:{ms // 1000 % 60:02d}.{ms % 1000:03d}"


def spoken(lang):
    if lang == "zh-Hans":
        return MEDIA / "iphone-narrated-zh-Hans.mp4", [
            [(0.19, 4.42, "下次回消息，试试直接说出来。")],
            [],
            [(12.13, 16.98, "要把消息改短？选中文字，说出你的要求。")],
            [],
            [],
        ]
    words = json.loads((PROMO / f"voice/{lang}-timed-words.json").read_text())

    def clip(a, b):
        text = " ".join(w["word"] for w in words[a : b + 1])
        return (
            max(0, words[a]["start"] - 0.026),
            min(30, words[b]["end"] + 0.026),
            text,
        )

    first, second, edit, last = CUTS[lang]
    return PROMO / f"voice/{lang}-timed.wav", [
        [clip(*first)],
        [clip(*second)],
        [clip(*pair) for pair in edit],
        [],
        [clip(*last)],
    ]


def render(lang):
    folder = WORK / lang
    folder.mkdir(parents=True, exist_ok=True)
    assets = folder / "assets"
    assets.mkdir(exist_ok=True)
    for path in [
        MEDIA / "recording.webp",
        MEDIA / "command-key.webp",
        MEDIA / "app-icon.png",
        PROMO / "gsap.min.js",
        *(PROMO / "fonts").glob("*.woff2"),
        *(PROMO / "fonts").glob("*.ttf"),
    ]:
        dest = assets / path.name
        if not dest.exists():
            os.symlink(path, dest)
    source, parts = spoken(lang)
    durations = [
        math.ceil(max(floor, sum(b - a for a, b, _ in clips) + 0.68) * FPS) / FPS
        for clips, floor in zip(parts, [3.4, 4.4, 4.4, 3.0, 4.3])
    ]
    total = round(sum(durations) * FPS) / FPS
    strings = json.loads((ROOT / f"site/content/{lang}.json").read_text())
    strings = {k: escape(v) for k, v in strings.items() if isinstance(v, str)}
    brand = '<div class="brand"><img src="assets/app-icon.png">Tacet<i>Mac</i></div>'
    shots = []
    shots.append(
        (
            "intro",
            '<img class="kbd" src="assets/command-key.webp"><div class="shade"></div><div class="inner">'
            + brand
            + f'<div class="hero-copy motion"><h1>{strings["headline"]}</h1><p class="key">{HOLD[lang]}</p></div></div>',
        )
    )
    for mode, title, message, badge in [
        ("draft", "sampleDictate", "longPhrase", "shortcut"),
        ("selected", "sampleRewrite", "longPhrase", "shortCommand"),
        ("result", "result", "phrase", "result"),
    ]:
        badge_text = (
            f'<span class="mic"></span>{strings[badge]}' if mode != "result" else "✓"
        )
        shots.append(
            (
                f"paper {mode}",
                '<div class="inner"><div class="top">'
                + brand
                + f'<span class="step">{strings[title]}</span></div><div class="window"><div class="bar"><b></b><b></b><b></b></div>'
                + f'<div class="message motion"><span>{strings[message]}</span></div><div class="hud">{badge_text}</div></div></div>',
            )
        )
    shots.append(
        (
            "outro",
            '<div class="inner">'
            + brand
            + '<img class="icon" src="assets/app-icon.png">'
            + f'<div class="hero-copy motion"><h2 class="title">Tacet Solo</h2><p class="key">{strings["dailyFree"]}</p></div></div>',
        )
    )
    at = 0
    scenes = []
    for i, ((css, body), duration) in enumerate(zip(shots, durations)):
        scenes.append(
            f'<section class="clip {css}" id="shot-{i + 1}" data-start="{at:.6f}" data-duration="{duration:.6f}" data-track-index="0">{body}</section>'
        )
        at += duration
    html = (
        Path(__file__)
        .with_name("composition.html")
        .read_text()
        .replace('lang="en"', f'lang="{lang}"', 1)
        .replace("DURATION", f"{total:.6f}")
        .replace("SCENES", "".join(scenes))
    )
    (folder / "index.html").write_text(html)
    captions = ["WEBVTT", ""]
    filters = []
    labels = []
    base = 0
    for clips, duration in zip(parts, durations):
        start = base + 0.18
        for a, b, word in clips:
            n = len(labels)
            length = b - a
            filters.append(
                f"[0:a]atrim=start={a:.4f}:end={b:.4f},asetpts=PTS-STARTPTS,afade=in:d=0.012,afade=out:st={length - 0.012:.4f}:d=0.012,adelay={round(start * 1000)}:all=1[v{n}]"
            )
            labels.append(f"[v{n}]")
            captions.extend(
                [
                    str(n + 1),
                    f"{timestamp(start)} --> {timestamp(start + length)}",
                    word,
                    "",
                ]
            )
            start += length
        base += duration
    (MEDIA / f"mac-demo-{lang}.vtt").write_text("\n".join(captions).rstrip() + "\n")
    filters.append(
        f"[1:a]volume=0.32,atrim=duration={total},afade=out:st={total - 0.8:.4f}:d=0.8[bed]"
    )
    filters.append(
        "".join(labels)
        + f"[bed]amix=inputs={len(labels) + 1}:normalize=0,alimiter=limit=0.92:latency=1[a]"
    )
    ffmpeg = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"]
    run(
        ffmpeg
        + [
            "-i",
            str(source),
            "-i",
            str(PROMO / "audio/music-bed.wav"),
            "-filter_complex",
            ";".join(filters),
            "-map",
            "[a]",
            "-t",
            str(total),
            "-ar",
            "48000",
            str(folder / "mix.wav"),
        ]
    )
    target = "loudnorm=I=-17:TP=-2:LRA=11"
    measure = subprocess.run(
        ffmpeg[:2]
        + [
            "-i",
            str(folder / "mix.wav"),
            "-af",
            target + ":print_format=json",
            "-f",
            "null",
            "-",
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    stats = json.loads(re.search(r'\{[^{}]*"input_i"[^{}]*\}', measure.stderr).group())
    norm = (
        target
        + f":measured_I={stats['input_i']}:measured_TP={stats['input_tp']}:measured_LRA={stats['input_lra']}"
        + f":measured_thresh={stats['input_thresh']}:offset={stats['target_offset']}:linear=true"
    )
    frames = []
    with sync_playwright() as pw:
        browser = pw.chromium.launch(
            channel="chrome", headless=True, args=["--allow-file-access-from-files"]
        )
        page = browser.new_page(viewport={"width": 1280, "height": 720})
        page.goto((folder / "index.html").as_uri())
        page.evaluate("document.fonts.ready")
        start = 0
        for idx, duration in enumerate(durations):
            moments = [0, 2, 4, 6, 8, 10, 65] if idx == 1 else [0, 2, 4, 6, 8, 10]
            for k, frame in enumerate(moments):
                t = start + frame / FPS
                page.evaluate(
                    "(t)=>{window.__timelines['mac-demo'].seek(t,false);}", t + 0.0001
                )
                # Keep the shot switch explicit during deterministic capture. / Явно перемикаємо кадр під час запису.
                page.evaluate(
                    "(i)=>document.querySelectorAll('section').forEach((el,k)=>el.style.visibility=k===i?'visible':'hidden')",
                    idx,
                )
                frame_path = folder / f"{idx}-{frame}.png"
                page.screenshot(path=str(frame_path), animations="allow")
                hold = (
                    (moments[k + 1] - frame) / FPS
                    if k + 1 < len(moments)
                    else duration - frame / FPS
                )
                frames.append(f"file '{frame_path.name}'\nduration {hold:.8f}")
            start += duration
        browser.close()
    concat = folder / "frames.txt"
    concat.write_text("\n".join(frames) + "\nfile '4-10.png'\n")
    run(
        ffmpeg
        + [
            "-f",
            "concat",
            "-safe",
            "0",
            "-i",
            str(concat),
            "-i",
            str(folder / "mix.wav"),
            "-t",
            str(total),
            "-vf",
            f"fps={FPS},tpad=stop_mode=clone:stop_duration=5",
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-crf",
            "20",
            "-threads",
            "3",
            "-pix_fmt",
            "yuv420p",
            "-af",
            norm + ",volume=1dB",
            "-ar",
            "48000",
            "-c:a",
            "aac",
            "-b:a",
            "112k",
            "-movflags",
            "+faststart",
            str(MEDIA / f"mac-demo-{lang}.mp4"),
        ]
    )
    Image.open(folder / "2-10.png").convert("RGB").save(
        MEDIA / f"mac-demo-{lang}.webp", quality=85
    )
    print(f"{lang} {total:.2f}s", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("languages", nargs="*", default=sorted([*CUTS, "zh-Hans"]))
    args = parser.parse_args()
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(render, args.languages))
