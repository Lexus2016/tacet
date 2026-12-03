"""Localized iPhone keyboard demonstration. / Локалізований приклад клавіатури iPhone."""
from html import escape
import json
from pathlib import Path


CONTENT = Path(__file__).with_name("content")
COPY = {
    "cs": "Vyberte jazyk klávesnice. Stejná nadiktovaná věta se vloží do zprávy ve zvoleném jazyce.",
    "de": "Wählen Sie die Sprache der Tastatur. Derselbe gesprochene Satz erscheint in dieser Sprache im Nachrichtenfeld.",
    "en": "Choose a keyboard language. The same spoken sentence appears in your message in the language you picked.",
    "es": "Elige el idioma del teclado. La misma frase que dictas aparece en tu mensaje en el idioma elegido.",
    "fr": "Choisissez la langue du clavier. La même phrase dictée s’insère dans votre message dans la langue choisie.",
    "hi": "कीबोर्ड की भाषा चुनें। आप वही वाक्य बोलते हैं और संदेश चुनी हुई भाषा में लिखा जाता है।",
    "it": "Scegli la lingua della tastiera. La stessa frase dettata compare nel messaggio nella lingua scelta.",
    "pl": "Wybierz język klawiatury. To samo podyktowane zdanie pojawi się w wiadomości w wybranym języku.",
    "pt": "Escolha o idioma do teclado. A mesma frase ditada aparece na mensagem no idioma escolhido.",
    "ru": "Выберите язык клавиатуры. Вы произносите одну и ту же фразу, а в сообщении появляется текст на выбранном языке.",
    "uk": "Виберіть мову клавіатури. Ви говорите ту саму фразу, а в повідомленні з’являється текст обраною мовою.",
    "zh-Hans": "选择键盘语言。同一句口述内容会以所选语言写入消息。",
}


def render_phone_motion(lang, t, assets):
    targets = sorted([("en", "targetEn"), ("es", "targetEs"), ("de", "targetDe")],
                     key=lambda target: target[0] == lang)
    controls = []
    for code, label in targets:
        arrival = escape(json.loads((CONTENT / f"{code}.json").read_text())["arrival"])
        checked = " checked" if not controls else ""
        controls.append(f'<label class="pm-choice"><input type="radio" name="pm-keyboard" value="{code}" '
                        f'data-translation="{arrival}" data-keyboard="{assets}media/keyboard-{code}.webp"{checked}>'
                        f'<span>{t(label)}</span></label>')
        if checked:
            initial_code, initial_name, initial_arrival = code, t(label), arrival
    return f'''<section id="keyboard-translation" class="pm-section" data-phone-motion>
<div class="shell pm-grid">
<div class="pm-intro"><h2>{t('layoutTitle')}</h2><p class="deck">{escape(COPY[lang])}</p>
<fieldset class="pm-languages" hidden><legend>{t('layoutChoice')}</legend><div class="pm-options">{''.join(controls)}</div></fieldset>
<details class="pm-setup"><summary>{t('setupStep')}</summary><p>{t('layoutSteps')}</p></details></div>
<div class="pm-stage"><div class="pm-device">
<div class="pm-top" aria-hidden="true"><i></i></div>
<div class="pm-screen"><div class="pm-spoken"><span class="pm-label">{t('said')}</span>
<div class="pm-audio"><span class="pm-wave" aria-hidden="true">{'<i></i>'*9}</span><p>{t('arrival')}</p></div></div>
<div class="pm-output"><span class="pm-label">{t('inserted')}</span>
<p class="pm-message" aria-live="polite" aria-atomic="true"><span data-pm-text lang="{initial_code}">{initial_arrival}</span></p></div></div>
<div class="pm-language"><span class="pm-globe" aria-hidden="true">◎</span><strong data-pm-language>{initial_name}</strong></div>
<div class="pm-keys" aria-hidden="true"><img src="{assets}media/keyboard-{initial_code}.webp" width="460" height="1000" alt="" loading="lazy"></div>
</div></div></div></section>'''
