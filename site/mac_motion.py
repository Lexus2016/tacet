"""Mac product demonstrations. / Демонстрації Tacet для Mac."""
from html import escape
import json
from pathlib import Path

SITE = Path(__file__).parent
EXAMPLES = json.loads((SITE / 'mac-examples.json').read_text())
NAMES = {'en':'English','uk':'Українська','de':'Deutsch','es':'Español','fr':'Français','it':'Italiano','pl':'Polski','pt':'Português','ru':'Русский','cs':'Čeština','hi':'हिन्दी','zh-Hans':'简体中文'}


def render_mac(lang, t, assets, downloads, steps, stories, quality):
    example = {key: escape(value) for key, value in EXAMPLES[lang].items()}
    target = 'en' if lang == 'es' else 'es'
    translated = escape(json.loads((SITE / 'content' / f'{target}.json').read_text())['phrase'])
    media = f'{assets}media/mac-demo-{lang}'
    wave = '<span class="mx-wave" aria-hidden="true">' + '<i></i>' * 9 + '</span>'
    replay = f'<button type="button" class="mx-replay" hidden aria-label="{example["replay"]}" title="{example["replay"]}"><span aria-hidden="true">↻</span></button>'
    def edit_example(mode, original, command, result, result_lang):
        return f'''<figure class="mx-scene mx-edit-scene" data-mx-scene data-mode="{mode}" aria-label="{t('sampleRewrite' if mode == 'rewrite' else 'sampleTranslate')}">
<div class="mx-sheet"><div class="mx-sheet-bar"><b>{example['draft']}</b>{replay}</div>
<div class="mx-edit-line"><small>{t('selectedText')}</small><p class="mx-selected"><mark>{original}</mark></p></div>
<div class="mx-command">{wave}<span>{command}</span></div><div class="mx-revised"><small>{t('result')}</small><div class="mx-swap"><p class="mx-original" aria-hidden="true"><mark>{original}</mark></p><p class="mx-insert" lang="{result_lang}">{result}</p></div></div><p class="mx-signature">— {example['recipient']}</p></div></figure>'''
    edit = edit_example('rewrite', t('longPhrase'), t('shortCommand'), t('phrase'), lang)
    translate = edit_example('translate', t('phrase'), t('translatedCommand'), translated, target)
    return f'''<div class="mx-page">
<section class="mx-hero"><div class="shell mx-hero-grid"><div class="mx-intro">
<p class="mx-platform"><img src="{assets}media/app-icon.png" width="25" height="25" alt=""> Tacet / macOS</p>
<h1>{t('headline')}</h1><p class="mx-lead">{t('lead')}</p><div class="mx-actions"><a class="action" href="#install">{t('download')} <span aria-hidden="true">↓</span></a><a href="#demo" data-play-film><span aria-hidden="true">▷</span> {t('macWatch')}</a></div>
<p class="mx-free">{t('dailyFree')}</p></div>
<figure class="mx-scene mx-mail" data-mx-scene aria-label="{t('dictateCaption')}"><div class="mx-glass">
<div class="mx-window"><div class="mx-windowbar"><span class="mx-lights" aria-hidden="true"><i></i><i></i><i></i></span><strong>{example['message']}</strong><span></span></div>
<div class="mx-letter"><div class="mx-letterhead"><span class="mx-avatar" aria-hidden="true">{example['recipient'][0]}</span><div><b>{example['recipient']}</b><small>{example['subject']}</small></div></div>
<div class="mx-written"><small>{t('inserted')}</small><p class="mx-insert">{example['clean']}</p></div></div></div>
<div class="mx-voice"><div class="mx-voice-title">{wave}<strong>{t('said')}</strong><kbd>{t('shortcut')}</kbd>{replay}</div><p>«{example['raw']}»</p></div>
</div></figure></div></section>
<section class="mx-edit shell" id="features"><div class="mx-edit-intro"><h2>{t('editProblem')}</h2><p>{t('editBody')}</p><p class="mac-allowance">{t('cloudOffer')}</p>
<div class="mx-modes" hidden><button type="button" data-mx-mode="rewrite" aria-pressed="true" aria-controls="mx-examples">{t('sampleRewrite')}</button><button type="button" data-mx-mode="translate" aria-pressed="false" aria-controls="mx-examples">{t('sampleTranslate')}</button></div></div>
<div class="mx-examples" id="mx-examples">{edit}{translate}</div></section>
{quality}
<section class="mx-demo" id="demo"><div class="shell mx-demo-grid"><div><h2>{t('demoTitle')}</h2><p>{t('demoLead')}</p></div><figure class="mac-film" id="film"><video controls playsinline preload="none" poster="{media}.webp" aria-label="{t('macDemoAlt')}" src="{media}.mp4"><track kind="captions" srclang="{lang}" label="{NAMES[lang]}" src="{media}.vtt"></video></figure></div></section>
<div class="shell mx-stories"><div class="columns">{stories}</div></div>
<section id="install" class="mac-install"><div class="shell section split"><div><h2>{t('installTitle')}</h2><p class="mac-compat">macOS 14+ · Apple Silicon / Intel</p>{downloads}<p>{t('filesAnswer')}</p><a href="https://github.com/Lexus2016/tacet/releases/latest">{t('releases')}</a></div><ol class="steps">{steps}</ol></div></section></div>'''
