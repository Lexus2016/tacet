"""Build the static Tacet website. / Зібрати статичний сайт Tacet."""
from pathlib import Path
from html import escape
import json
import re
from itertools import groupby

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / 'docs'
SITE = 'https://lexus2016.github.io/tacet/'
APP_STORE = 'https://apps.apple.com/app/id6839115501'
MAC_VERSION = '2.0.1'
RELEASE = 'https://github.com/Lexus2016/tacet/releases/latest'
LOCALES = {'en':'English','uk':'Українська','de':'Deutsch','es':'Español','fr':'Français','it':'Italiano','pl':'Polski','pt':'Português','ru':'Русский','cs':'Čeština','hi':'हिन्दी','zh-Hans':'简体中文'}
PAGES = ('index','iphone','support','billing','privacy','terms')
TITLES = dict(zip(PAGES, ('macTitle','phoneTitle','support','billing','privacy','terms')))
DESCRIPTIONS = dict(zip(PAGES, ('lead','iphoneLead','supportLead','billingBody','privacy1','terms1')))
structure = json.loads((ROOT/'site/structure.json').read_text())

def file_for(page):
    return '' if page == 'index' else page + '.html'

def page_html(lang, page, neutral=False):
    data = json.loads((ROOT/'site/content'/f'{lang}.json').read_text())
    def t(key):
        value = re.sub(r'\s+([.,。])', r'\1', data[key])
        return escape(value)
    assets = '' if neutral else '../'
    asset_version = {'iphone':'?v=layout1','index':'?v=daily1'}.get(page,'')
    def url(key):
        return (lang+'/' if neutral else './') + file_for(key)
    def link(key, label=None):
        current = ' aria-current="page"' if key == page else ''
        return f'<a href="{url(key)}"{current}>{t(label or TITLES[key])}</a>'
    def action(href, label):
        return f'<a class="action" href="{href}">{t(label)} <span aria-hidden="true">↗</span></a>'
    lang_links = ''.join(f'<a data-choice="{k}" href="{assets}{k}/{file_for(page)}" lang="{k}" hreflang="{k}"'+(' aria-current="true"' if k==lang else '')+f'>{v}</a>' for k,v in LOCALES.items())
    alternates = '\n'.join(f'<link rel="alternate" hreflang="{k}" href="{SITE}{k}/{file_for(page)}">' for k in LOCALES)
    title = t(TITLES[page])+' · Tacet'
    home = url('index')
    current_mac = ' aria-current="page"' if page == 'index' else ''
    current_phone = ' aria-current="page"' if page == 'iphone' else ''
    brand = f'<a class="brand" href="{home}" aria-label="Tacet"><img src="{assets}media/app-icon.png" alt="" width="32" height="32">Tacet</a>'
    nav = f'<header class="top"><div class="shell nav">{brand}<nav aria-label="{t("sectionNav")}"><a href="{home}"{current_mac}>Mac</a><a href="{url("iphone")}"{current_phone}>iPhone</a>{link("support")}</nav><div class="prefs"><button type="button" class="theme" aria-label="{t("theme")}" title="{t("theme")}" hidden>◐</button><details class="lang"><summary aria-label="{t("language")} · {LOCALES[lang]}">{LOCALES[lang]} <span aria-hidden="true">⌄</span></summary><div>{lang_links}</div></details></div></div></header>'
    footer = f'<footer><div class="shell foot">{brand}<nav>{link("iphone","phoneTitle")}<a href="{APP_STORE}">iPhone · App Store</a>{link("support")}{link("billing")}{link("privacy")}{link("terms")}<a href="https://github.com/Lexus2016/tacet">{t("source")}</a></nav></div></footer>'

    offer = f'<div class="free-offer"><strong>{t("dailyFree")}</strong><p>{t("cloudOffer")}</p></div>' if page in ('index','iphone') else ''
    if page=='index':
        def installer(arch):
            return f'https://github.com/Lexus2016/tacet/releases/download/v{MAC_VERSION}/Tacet-{MAC_VERSION}-{arch}.dmg'
        downloads = f'<div class="downloads"><a class="action" href="{installer("arm64")}">Apple Silicon ↓</a><a class="action" href="{installer("x86_64")}">Intel ↓</a></div>'
        movie='es' if lang=='es' else 'en'
        topics=[('languageProblem','languageBody'),('localTitle','localBody'),('clipboardTitle','clipboardBody')]
        stories=''.join(f'<article><h3>{t(h)}</h3><p>{t(b)}</p></article>' for h,b in topics)
        steps=''.join(f'<li><h3>{t(h)}</h3><p>{t(b)}</p></li>' for h,b in [('downloadStep','downloadBody'),('setupStep','setupBody'),('talkStep','talkBody')])
        target = 'en' if lang == 'es' else 'es'
        target_copy = json.loads((ROOT/'site/content'/f'{target}.json').read_text())
        samples = [
            ('sampleDictate', [('said','phrase'), ('inserted','phrase')]),
            ('sampleRewrite', [('selectedText','longPhrase'), ('said','shortCommand'), ('result','phrase')]),
            ('sampleTranslate', [('selectedText','phrase'), ('said','translatedCommand'), ('result','translation')]),
            ('sampleSwitch', [('said','dualSample'), ('result','dualResult')]),
        ]
        panels = []
        for heading, rows in samples:
            entries = []
            for label, key in rows:
                value = t(key) if key != 'translation' else f'<span lang="{target}">{escape(target_copy["phrase"])}</span>'
                result_class = ' class="example-result"' if label in ('result','inserted') else ''
                entries.append(f'<dt{result_class}>{t(label)}</dt><dd>{value}</dd>')
            opened = ' open' if heading == 'sampleRewrite' else ''
            panels.append(f'<details class="example" name="examples"{opened}><summary>{t(heading)}</summary><dl>{"".join(entries)}</dl></details>')
        examples = ''.join(panels)
        demo=f'''<section id="demo" class="shell section split demo"><div><h2>{t('demoTitle')}</h2><p>{t('demoLead')}</p></div><video controls playsinline preload="none" poster="{assets}media/{'tacet-demo-'+movie+'-poster.webp' if lang in ['es','en'] else 'command-key.webp'}" aria-label="{t('macDemoAlt')}"><source src="{assets}media/tacet-demo-{movie}.mp4" type="video/mp4"></video></section>''' if lang in ('en','es') else f'''<section id="demo" class="shell section split demo"><div><h2>{t('dictateProblem')}</h2><p>{t('dictateSolution')}</p></div><figure class="transcript"><kbd>⌘</kbd><figcaption>{t('inserted')}</figcaption><blockquote>{t('phrase')}</blockquote></figure></section>'''
        body=f'''<section class="hero dark"><img class="hero-photo" src="{assets}media/command-key.webp" alt="" fetchpriority="high"><div class="shell hero-inner"><div class="intro"><p class="platform">Tacet / macOS</p><h1>{t('headline')}</h1><p class="dek">{t('lead')}</p>{offer}<a class="action" href="#install">{t('download')} <span aria-hidden="true">↓</span></a><small>macOS 14+ · Apple Silicon / Intel</small></div><figure class="hero-example"><figcaption>{t('inserted')}</figcaption><blockquote>{t('phrase')}</blockquote></figure></div></section>
<section id="features" class="shell section split"><div><h2>{t('featureTitle')}</h2><p class="deck">{t('editBody')}</p></div><div class="examples">{examples}</div></section>
<section class="band"><div class="shell section"><div class="columns">{stories}</div></div></section>
{demo}
<section id="install" class="band"><div class="shell section split"><div><h2>{t('installTitle')}</h2>{downloads}<p>{t('filesAnswer')}</p><a href="{RELEASE}">{t('releases')}</a></div><ol class="steps">{steps}</ol></div></section>'''
    elif page=='iphone':
        topics=[('iphoneCloud','iphoneCloudBody'),('iphoneOffline','iphoneOfflineBody'),('iphoneTyping','iphoneTypingBody')]
        choices = [('en','targetEn'), ('es','targetEs'), ('de','targetDe')]
        choices.sort(key=lambda item: item[0] == lang)
        options = []
        for code, label in choices:
            translated = json.loads((ROOT/'site/content'/f'{code}.json').read_text())['arrival']
            options.append(f'<option value="{code}" data-result="{escape(translated)}">{t(label)}</option>')
        initial_lang, initial_label = choices[0]
        initial_result = json.loads((ROOT/'site/content'/f'{initial_lang}.json').read_text())['arrival']
        media = f'{assets}media/iphone-narrated-{lang}'
        body=f'''<section class="dark phone-hero"><div class="shell film-grid"><div class="intro"><p class="platform">Tacet / iPhone</p><h1>{t('iphoneTitle')}</h1><p class="dek">{t('iphoneLead')}</p>{offer}<div class="film-actions">{action(APP_STORE,"appStoreDownload")}<a href="#film" data-play-film><span aria-hidden="true">▶</span> {t('watch')}</a><a href="#setup">{t('alreadyInstalled')}</a></div></div>
<figure class="film" id="film"><video controls playsinline preload="none" poster="{media}.webp" aria-label="{t('iphonePreview')}" src="{media}.mp4"><track kind="captions" srclang="{lang}" label="{LOCALES[lang]}" src="{media}.vtt"></video></figure></div></section>
<section id="keyboard-translation" class="shell section split phone-story"><div><h2>{t('layoutTitle')}</h2><p class="deck">{t('layoutSteps')}</p></div><div class="layout-sample"><dl class="message-example"><dt>{t('said')}</dt><dd>{t('arrival')}</dd><dt><label for="layout-choice">{t('layoutChoice')}</label></dt><dd><span data-layout-static>{t(initial_label)}</span><select id="layout-choice" hidden>{''.join(options)}</select></dd><dt class="example-result">{t('inserted')}</dt><dd aria-live="polite"><span data-layout-result lang="{initial_lang}">{escape(initial_result)}</span></dd></dl></div></section>
<section class="shell section split phone-story"><div><p class="platform">{t('sampleRewrite')}</p><h2>{t('phoneStory')}</h2><p class="deck">{t('phoneExample')}</p></div><dl class="message-example"><dt>{t('selectedText')}</dt><dd>{t('phoneBefore')}</dd><dt>{t('said')}</dt><dd>{t('phoneCommand')}</dd><dt class="example-result">{t('result')}</dt><dd>{t('phoneAfter')}</dd></dl></section>
<section class="band"><div class="shell section"><div class="columns">{''.join(f'<article><h2>{t(h)}</h2><p>{t(b)}</p></article>' for h,b in topics)}</div></div></section>
<section id="setup" class="shell section split setup"><h2>{t('support2')}</h2><div><p>{t('support3')}</p>{action(url('support')+'#iphone','support')}</div></section>'''
    elif page=='billing':
        body=f'''<div class="shell service-wrap"><section class="service"><div><p class="platform">Tacet / Mac</p><h1>{t('billingTitle')}</h1><p class="deck">{t('billingBody')}</p>{action(url('support'),'contact')}</div><img src="{assets}media/command-key.webp" alt="" width="720" height="480"></section></div>'''
    else:
        outline=[]; sections=[]; parts=[]; intro=[]; heading=None
        def prose(key):
            v=t(key).replace('support@murable.ai','<a href="mailto:support@murable.ai">support@murable.ai</a>').replace('GPL-3.0','<a href="https://github.com/Lexus2016/tacet/blob/lite/LICENSE">GPL-3.0</a>')
            return v
        def close():
            if heading is None:return
            segments=[]
            for tag,items in groupby(parts,key=lambda x:'table' if x[0] in ('td','th') else x[0]):
                cells=list(items)
                if tag=='li':segments.append('<ul>'+''.join(f'<li>{prose(k)}</li>' for _,k in cells)+'</ul>')
                elif tag=='table':
                    rows=['<tr>'+''.join(f'<{name}>{prose(k)}</{name}>' for name,k in cells[i:i+2])+'</tr>' for i in range(0,len(cells),2)]
                    segments.append('<table>'+''.join(rows)+'</table>')
                else:segments.extend('<p>'+prose(k)+'</p>' for _,k in cells)
            if page=='support' and not segments:segments=[link('privacy')+' · '+link('terms')]
            if page=='terms' and heading=='terms21': segments.append(link('privacy'))
            sections.append(f'<section id="{outline[-1][0]}"><h2>{t(heading)}</h2>'+''.join(segments)+'</section>')
        for tag,key in structure[page]:
            if tag=='h2':
                close();parts=[];heading=key
                anchor='iphone' if page=='support' and not outline else 's'+str(len(outline)+1)
                outline.append((anchor,key))
            elif heading:parts.append((tag,key))
            else:intro.append(key)
        close()
        textintro=''.join('<p>'+prose(k)+'</p>' for k in intro[1:])
        jump=''.join(f'<a href="#{a}">{t(k)}</a>' for a,k in outline)
        body=f'''<section class="paper-title"><div class="shell"><p class="platform">Tacet</p><h1>{t(page)}</h1><p class="date">{t(intro[0])}</p></div></section>
<div class="shell article-grid"><aside><details open><summary>{t('contents')}</summary><nav>{jump}</nav></details></aside><article class="prose"><div class="opening">{textintro}</div>{''.join(sections)}</article></div>'''
    schema = {'@context':'https://schema.org','@type':'WebPage','name':data[TITLES[page]],'inLanguage':lang,'url':SITE+lang+'/'+file_for(page)}
    if page in ('index','iphone'):
        schema['mainEntity'] = {'@type':'SoftwareApplication','name':'Tacet','operatingSystem':'macOS' if page=='index' else 'iOS','applicationCategory':'ProductivityApplication','description':data[DESCRIPTIONS[page]]}
    if page == 'iphone':
        schema['mainEntity']['downloadUrl'] = APP_STORE
    metadata = json.dumps(schema, ensure_ascii=False).replace('<', r'\u003c')
    return f'''<!doctype html>
<html lang="{lang}" data-page="{page}" data-entry="{'auto' if neutral else 'localized'}"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>{title}</title>
<meta name="description" content="{t(DESCRIPTIONS[page])}"><link rel="canonical" href="{SITE}{lang}/{file_for(page)}">
{alternates}
<link rel="alternate" hreflang="x-default" href="{SITE}{file_for(page)}">
<meta property="og:title" content="{title}"><meta property="og:description" content="{t(DESCRIPTIONS[page])}"><meta property="og:type" content="website"><meta property="og:url" content="{SITE}{lang}/{file_for(page)}"><meta property="og:image" content="{SITE}media/command-key.webp">
<script type="application/ld+json">{metadata}</script><link rel="icon" href="{assets}media/app-icon.png"><script src="{assets}locale.js{asset_version}"></script><link rel="stylesheet" href="{assets}site.css{asset_version}"></head>
<body id="top"><a class="skip" href="#main">{t('skip')}</a>{nav}<main id="main">{body}</main>{footer}</body></html>
'''

for locale in LOCALES:
    directory=DOCS/locale
    directory.mkdir(exist_ok=True)
    for page in PAGES:
        (directory/(page+'.html')).write_text(page_html(locale,page))
for page in PAGES:
    (DOCS/(page+'.html')).write_text(page_html('en',page,neutral=True))
(DOCS/'sitemap.xml').write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'+''.join(f'<url><loc>{SITE}{l}/{file_for(p)}</loc></url>' for l in LOCALES for p in PAGES)+'</urlset>\n')
