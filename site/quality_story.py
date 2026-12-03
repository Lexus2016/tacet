"""Render the recorded dictation comparison. / Показати порівняння на записі."""
import json
from difflib import SequenceMatcher
from html import escape
from pathlib import Path
import re

SITE = Path(__file__).parent
# Heading, explanation, baseline, processed result, recording. / Заголовок, пояснення, початковий і виправлений текст, запис.
LABELS = {
    'uk': ('Від усної фрази до готового повідомлення', 'Спочатку модель розпізнає мовлення. Коли ввімкнено хмарне виправлення, друга модель читає фразу в контексті, прибирає слова-паразити й виправляє граматику та пунктуацію.', 'Лише розпізнавання', 'З виправленням Tacet', 'Послухати приклад · синтезований голос'),
    'en': ('From a spoken thought to a finished message', 'One model recognizes your speech. With cloud correction on, a second model reads the sentence in context, removes verbal fillers and fixes grammar and punctuation.', 'Transcription only', 'With Tacet correction', 'Listen to the example · synthesized voice'),
    'de': ('Vom gesprochenen Satz zur fertigen Nachricht', 'Ein Modell erkennt das Gesprochene. Bei aktivierter Cloud-Korrektur prüft ein zweites Modell den Satz im Zusammenhang, entfernt Füllwörter und korrigiert Grammatik und Zeichensetzung.', 'Nur Spracherkennung', 'Mit Tacet-Korrektur', 'Beispiel anhören · synthetische Stimme'),
    'es': ('De una idea en voz alta a un mensaje listo para enviar', 'Un modelo reconoce lo que dices. Si activas la corrección en la nube, un segundo modelo lee la frase en contexto, elimina muletillas y corrige la gramática y la puntuación.', 'Solo transcripción', 'Con la corrección de Tacet', 'Escuchar el ejemplo · voz sintetizada'),
    'fr': ('De la phrase dictée au message prêt à envoyer', 'Un modèle reconnaît vos paroles. Si la correction dans le cloud est activée, un second modèle relit la phrase en contexte, élimine les hésitations et corrige la grammaire et la ponctuation.', 'Transcription seule', 'Avec la correction Tacet', 'Écouter l’exemple · voix de synthèse'),
    'it': ('Dal pensiero a voce al messaggio pronto', 'Un modello riconosce le tue parole. Con la correzione cloud attiva, un secondo modello rilegge la frase nel suo contesto, elimina i riempitivi e corregge grammatica e punteggiatura.', 'Solo trascrizione', 'Con la correzione di Tacet', 'Ascolta l’esempio · voce sintetica'),
    'pl': ('Od wypowiedzianej myśli do gotowej wiadomości', 'Jeden model rozpoznaje mowę. Po włączeniu korekty w chmurze drugi model analizuje kontekst zdania, usuwa zbędne wtrącenia i poprawia gramatykę oraz interpunkcję.', 'Sama transkrypcja', 'Po korekcie Tacet', 'Posłuchaj przykładu · głos syntetyczny'),
    'pt': ('Da frase falada à mensagem pronta', 'Um modelo reconhece a fala. Com a correção na nuvem ativada, um segundo modelo analisa a frase no seu contexto, remove hesitações e corrige a gramática e a pontuação.', 'Apenas transcrição', 'Com a correção do Tacet', 'Ouvir o exemplo · voz sintetizada'),
    'ru': ('От устной фразы до готового сообщения', 'Сначала модель распознаёт речь. Если включена облачная коррекция, вторая модель учитывает контекст, убирает слова-паразиты и исправляет грамматику и пунктуацию.', 'Только распознавание', 'С исправлениями Tacet', 'Послушать пример · синтезированный голос'),
    'cs': ('Od vyslovené myšlenky k hotové zprávě', 'Jeden model rozpozná řeč. Když zapnete opravy v cloudu, druhý model posoudí větu v kontextu, odstraní výplňová slova a opraví gramatiku a interpunkci.', 'Samotný přepis', 'S opravou Tacet', 'Poslechnout ukázku · syntetický hlas'),
    'hi': ('बोली हुई बात से तैयार संदेश तक', 'पहला मॉडल आपकी बोली पहचानता है। क्लाउड सुधार चालू होने पर दूसरा मॉडल पूरे वाक्य का संदर्भ देखकर अनावश्यक भराव शब्द हटाता है और व्याकरण व विराम चिह्न सुधारता है।', 'केवल लिप्यंतरण', 'Tacet के सुधार के साथ', 'Tacet की रिकॉर्डिंग से उदाहरण सुनें'),
    'zh-Hans': ('把脱口而出的话整理成一条完整的消息', '第一个模型识别语音。开启云端校正后，第二个模型会结合上下文，去掉无意义的语气词，并修正语法和标点。', '仅语音识别', '经 Tacet 校正', '收听示例 · 合成语音'),
}

def marked_pair(before, after, lang):
    # Keep original characters, including combining marks. / Зберігаємо всі початкові символи.
    tokenize = list if lang == 'zh-Hans' else lambda s: re.findall(r'\s+|[^\s]+', s)
    left, right = tokenize(before), tokenize(after)
    raw, clean = [], []
    for op, a, b, c, d in SequenceMatcher(None, left, right, autojunk=False).get_opcodes():
        for out, seq in [(raw, left[a:b]), (clean, right[c:d])]:
            text = escape(''.join(seq))
            out.append(f'<mark>{text}</mark>' if op != 'equal' and text.strip() else text)
    return ''.join(raw), ''.join(clean)

def render_quality(lang, assets):
    row = json.loads((SITE / 'dictation-comparison.json').read_text())[lang]
    heading, explainer, first, second, listen = LABELS[lang]
    raw, clean = marked_pair(row['raw'], row['after'], lang)
    return f'''<section class="quality-story" id="dictation-quality"><div class="shell">
<div class="quality-intro"><h2>{heading}</h2><p>{explainer}</p></div>
<div class="quality-pair"><figure><figcaption>Whisper Large V3 · {first}</figcaption><blockquote>{raw}</blockquote></figure>
<figure><figcaption>{second}</figcaption><blockquote>{clean}</blockquote></figure></div>
<div class="quality-audio"><span>{listen}</span><audio controls preload="none" aria-label="{listen}" src="{assets}{escape(row['audio'])}"></audio></div></div></section>'''
