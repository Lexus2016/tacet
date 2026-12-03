"""Render keyboard examples from the iPhone suggestion engine. / Приклади з рушія клавіатури iPhone."""
from html import escape
import json
from pathlib import Path

EXAMPLES = json.loads(Path(__file__).with_name('typing-examples.json').read_text())


def render_typing_motion(lang, assets):
    data = EXAMPLES[lang]
    cases = []
    tabs = []
    fallback = []
    for index, (label, example) in enumerate(zip(data['modes'], data['examples'])):
        raw = example['before']
        prefix = raw.rpartition(' ')[0]
        prefix = prefix + ' ' if prefix else ''
        final = prefix + example['pick']
        buttons = []
        for word in example['choices']:
            selected = ' class="tk-pick"' if word == example['pick'] else ''
            buttons.append(f'<button type="button"{selected} data-tk-word="{escape(word)}">{escape(word)}</button>')
        tabs.append(f'<button type="button" data-tk-mode="{index}" aria-pressed="{str(index == 0).lower()}">{escape(label)}</button>')
        cases.append(f'''<div class="tk-case" data-tk-prefix="{escape(prefix)}" data-tk-before="{escape(raw)}" hidden>
          <div class="tk-display" aria-live="polite"><span>{escape(raw)}</span><i aria-hidden="true"></i></div>
          <p class="tk-caption">{escape(data['tap'])}</p>
          <div class="tk-suggestions">{''.join(buttons)}</div>
          <button type="button" class="tk-retry" hidden><span aria-hidden="true">↻</span> {escape(data['retry'])}</button>
        </div>''')
        fallback.append(f'<li><strong>{escape(label)}</strong><p>{escape(raw)} <span aria-hidden="true">→</span> {escape(final)}</p></li>')
    return f'''<section id="keyboard-suggestions" class="tk-section">
      <div class="shell tk-grid"><div class="tk-intro"><h2>{escape(data['title'])}</h2><p class="deck">{escape(data['lead'])}</p>
      <div class="tk-modes" role="group" aria-label="{escape(data['title'])}" hidden>{''.join(tabs)}</div></div>
      <ul class="tk-fallback">{''.join(fallback)}</ul>
      <div class="tk-stage" hidden><div class="tk-device">{''.join(cases)}
      <div class="tk-keys" aria-hidden="true"><img src="{assets}media/keyboard-{lang}.webp" width="460" height="1000" alt="" loading="lazy"></div>
      </div></div></div></section>'''
