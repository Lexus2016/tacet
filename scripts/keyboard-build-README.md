# Мовні пакети клавіатури / Keyboard language packs

## Підготовка на macOS / macOS setup

Потрібен Hunspell лише на машині розробника. Python та Hunspell не вбудовуються в клавіатуру iPhone.

Hunspell is a build-time spelling validator. Neither Python nor Hunspell is embedded in the iPhone keyboard.

```sh
brew install hunspell
uv venv .build/keyboard-python --python 3.14
uv pip install --python .build/keyboard-python/bin/python -r scripts/keyboard-requirements.txt
.build/keyboard-python/bin/python scripts/keyboard-build.py --pinyin
.build/keyboard-python/bin/python scripts/keyboard-build.py --check
.build/keyboard-python/bin/python scripts/keyboard-build-tests.py
```

Початкове завантаження потребує мережі. Усі адреси та контрольні суми зафіксовані в `keyboard-sources.lock.json`; джерела кешуються в `.build/keyboard-sources`. Повторний запуск використовує перевірений кеш. `--record-sources` дозволяє записати нове джерело лише після ручної перевірки його походження та ліцензії.

The first build needs network access. `keyboard-sources.lock.json` pins URLs and SHA-256 checksums; verified inputs are cached under `.build/keyboard-sources`. Only use `--record-sources` after reviewing a new source and its license. Rebuilds do not silently follow upstream branches.

## Що формується / Outputs

- `lexicon-xx.twlx`: частотні слова з wordfreq 3.1.1, перевірені словником Hunspell, і власні доповнення. Weighted wordfreq 3.1.1 candidates validated by Hunspell, plus authored additions.
- `context-xx.json`: частоти сусідніх слів із підтверджених завантажуваних корпусів Leipzig та окремі ручні підказки. Next-word counts from approved Leipzig downloads and explicit authored seeds.
- `overrides.json`: слова, пари виправлень та ручні контексти з `keyboard-seeds.json`. Words, replacements and seed contexts maintained in `keyboard-seeds.json`.
- `manifest.json`: кількості, обсяг, контрольні суми, спосіб обробки й джерела кожного пакета. Counts, sizes, checksums, processing and provenance.
- `LICENSES/`: повні ліцензії та повідомлення джерел. Complete source licenses and attribution notices.
- `pinyin-zh.txt`: до 80 000 перевірених за форматом записів Rime Ice, до 16 варіантів на ключ. Up to 80,000 structurally validated Rime Ice entries and 16 candidates per key.

Старі списки 3 000 слів лишаються резервом. Сирі некомерційні дані ВЕСУМ не імпортуються: українська перевірка використовує окремо ліцензований Hunspell-пакет. Пакети містять частотні словоформи, а не повний морфологічний рушій.

The legacy 3,000-word lists remain a fallback. Noncommercial raw VESUM data is not imported; Ukrainian validation uses its separately licensed Hunspell distribution. These are frequency-ranked word forms rather than a full morphological engine.

## Обсяг словника / Dictionary size

Спільний бюджет — 75 000 словоформ (`--limit`). Українська має власний бюджет 260 000 (`LANGUAGE_LIMITS`,
Zipf ≥ 1.5): за 75 000 бракувало повсякденних форм («нірвану», «зливаєте»). Після цього
`scripts/keyboard-morphology.py uk` і `--fixture uk` перебудовують морфологію з більшого словника.
Вимір 6 грудня 2026 на 1 500 відкладених словах новин Leipzig 100K: економія натискань 40,7 → 42,2%,
виправлення одруківок 87,3 → 94,0%, перше місце після 1/2/3 літер 347/336/426 → 353/347/437;
файл 5,3 → 18,0 МБ (відображається в пам'ять), пам'ять тестового процесу 42 → 45 МБ.

The shared budget is 75,000 forms; Ukrainian uses 260,000 (Zipf ≥ 1.5). Rebuild morphology and its
parity fixture afterwards. Held-out news (1,500 words): keystroke savings 40.7 → 42.2%, typo recovery
87.3 → 94.0%; the pack grows 5.3 → 18.0 MB (memory-mapped), test-process memory 42 → 45 MB.

Інші мови виміряно так само (800 відкладених слів новин на мову, бюджет 150 000).
Бюджет 150 000 мають мови з виграшем: cs (економія натискань +0,9 п.), de (+1,1), nl (+0,7), sv (+0,6),
it (+0,5), pl (+0,1); одруківки там +1…+4,9 п. Злиті слова в de/nl/sv −3,3…−3,5 п.: більше
складних слів відомі як цілі. en, es, fr, pt, hi і ru лишились на 75 000: зміна −0,4…+0,2 п., а для ru
більший словник погіршив форми при поверненні до слова (−4 п.), тоді як виправлення рушія саме дало +3,6 п. одруківок.

Other languages (800 held-out words each, budget 150k): cs, de, it, nl, sv and pl gained and use 150k;
en, es, fr, pt, hi and ru did not and stay at 75k.

Застереження щодо цих вимірів: речення взято з Leipzig 100K, на якому навчена модель узгодження і який
перетинається з корпусом контексту 1M. Це вимір на знайомому тексті, не на відкладеному.
Повтор на 2 000 словах (6 грудня 2026, після 1.0.5): виправлення моделі узгодження («відсутнє закінчення —
невідоме») шкодило всюди: en −0,5 п., fr −0,7 п., ru −0,8 п. і −4 п. форм при поверненні. Його скасовано.
Без нього: uk 40,5 → 42,9%, ru 40,0 → 40,2%, en без змін.

Caveat: these sentences come from the Leipzig 100K corpus the agreement model was trained on, overlapping
the 1M context corpus, so they are in-sample. The agreement-model change shipped in 1.0.5 was reverted
after a 2,000-word rerun showed it hurt en, fr and ru.

## Українська й російська: три додаткові джерела слів / Ukrainian and Russian: three more word sources

Частотний список сам лишає прогалини: «верифікатор» — правильне слово, якого немає ні у wordfreq, ні в
15 млн слів корпусу новин (власник, 30 грудня 2026). Тому для `uk` і `ru` (`EXTENDED`) словник бере ще:

1. усі словоформи корпусу Leipzig 1M, які приймає Hunspell (нижче за весь частотний список, 1010–1190);
2. усі заголовні слова правописного словника Hunspell з найменшою частотою 1000;
3. авторські розмовні й робочі слова зі `scripts/keyboard-words/<код>.txt` (деплой, продакшн, лайкнути):
   `слово:клас` розгортає правильну парадигму, словникова форма стоїть вище за решту форм.

4. усі форми вживаних лем (одна з форм має частоту від 2500), розгорнуті `unmunch` із Hunspell: «підказка»
   була відома, а «підказці» — ні, і смуга читала її як «під казці». Небачена форма отримує частоту найчастішої
   форми леми мінус 1600 (`UNSEEN_FORM_GAP`; за 1000 економія натискань падала на 0,9 п., за 1600 — на 0,4 п.).

Слова, значно ймовірніші в сусідній мові (`NEIGHBOUR_LEAD`: «только», «потому», «конечно» в українському
списку wordfreq), зберігають лише частоту з корпусу власної мови: uk 1 629 слів, ru 894.

Обсяг після цього (30 грудня 2026): uk 720 тис. форм, 61 МБ; ru 497 тис., 37 МБ. Попередній крок:
uk 260 024 → 613 767 форм (18,0 → 55,6 МБ), ru 75 047 → 421 234 (5,1 → 33,1 МБ); файл відображається
в пам'ять. Морфологія виводить леми лише з частотного шару (uk — від Zipf 1,2; ru — 75 000 найчастіших форм)
і зберігає щонайбільше `LEMMA_LIMIT` лем: рідкісні форми добудовували неіснуючі парадигми («мама» як
родовий від «мам»), а кожна лема коштує розширенню близько 360 байтів пам'яті. Пам'ять тестового процесу на
Mac: uk 52,9 → 54,7 МБ, ru 45,7 → 47,1 МБ. Виміри — `scripts/keyboard-sim/README.md`.

A frequency list alone leaves holes, so `uk` and `ru` also take every corpus word form Hunspell accepts, every
Hunspell headword at the lowest frequency, and the authored colloquial words of `scripts/keyboard-words/`.
Morphology induces lemmas from the frequency list only and keeps at most `LEMMA_LIMIT` lemmas.

## Ручні доповнення / Authored additions

`keyboard-seeds.json` має ключ мови та поля `words`, `replacements` (помилка → заміна), `contexts` (попереднє слово → наступні слова за пріоритетом). Ручні доповнення позначаються окремо й не видаються за статистику корпусу. Не додавайте сюди особисті повідомлення чи персональні словники користувачів.

Each language contains `words`, `replacements` (mistake → replacement), and `contexts` (previous word → prioritized following words). Authored seeds are recorded separately from corpus statistics. Never add private messages or users' personal vocabularies here.

Необов’язкове поле `phrases` — нормалізована фраза з одного чи двох попередніх слів → до 8 окремих слів у пріоритетному порядку. Воно уточнює лише доповнення після початку набору нового слова. Довший збіг має перевагу: `пойду` → `прогуляюсь`, `пойду на` → `прогулку`, `вернулся с` → `прогулки`. Це вручну перевірені підказки, а не повна граматична модель. Слова мають бути в мовному пакеті; нові словоформи спершу додаються до `words` зі звичайною перебудовою мови.

Optional `phrases` maps one or two normalized preceding words to up to 8 prioritized single-word candidates. It refines completion only once the next word has started; the longest context wins. These are authored hints, not a general grammar model. Candidates must exist in the language pack; add new forms to `words` and rebuild that language first.

Якщо змінено лише підказки для вже наявних слів, бази можна не перебудовувати. Команда оновлює `overrides.json` та його контрольну суму в описі комплекту; перевірка також звіряє вихідний файл і підказки.

Hint-only changes for existing words do not require rebuilding binary packs. The command refreshes overrides and manifest checksums; validation checks source/override consistency too.

```sh
python3 scripts/keyboard-build.py --overrides-only
python3 scripts/keyboard-build.py --check
python3 scripts/keyboard-build-tests.py
```

Слова нормалізуються до NFC, нижнього регістру та єдиного апострофа. Зберігаються літери, комбінувальні знаки й внутрішні апострофи/дефіси; адреси, числа та URL не стають словниковими словами.

Keys use NFC, lowercase and a canonical apostrophe. Letters, combining marks and internal apostrophes/hyphens remain; URLs, addresses and digit strings are excluded.

## Відтворюваність і перевірки / Reproducibility and validation

`TWLEX001` — незмінний формат: 32-байтовий заголовок, 20-байтові вузли дерева, 12-байтові записи слів, UTF-8. Усі числа little-endian. Формувач перевіряє кожне посилання, відсутність циклів, досяжність усіх вузлів, точне відтворення слова та максимальну частоту кожного піддерева. Вихід записується атомарно.

The frozen `TWLEX001` format uses a 32-byte header, 20-byte trie nodes, 12-byte word records and UTF-8 strings, all integers little-endian. Validation covers references, cycles, reachability, exact terminal words and subtree frequency bounds. Outputs are replaced atomically.

Корпуси обираються з зафіксованих метаданих у `keyboard-corpora.json`: для контексту наступного слова — Leipzig 1M тієї ж серії й року, що й попередні 100K. Моделі узгодження (`keyboard-agreement.py`) лишаються на 100K, зафіксованих у `manifest.json` (`agreement.corpus`), бо 1M для них не дав кращого результату; архіви 100K кешуються в `.build/keyboard-sources/corpora-100K`. Архів читається без розпакування на диск; перевіряються URL, ліцензія, SHA-256, розмір і єдиний файл речень. `--without-corpora` явно формує лише ручні контексти й так позначає результат.

`keyboard-corpora.json` records selections from pinned corpus metadata: next-word context uses Leipzig 1M corpora of the same series and year as the former 100K. Agreement models (`keyboard-agreement.py`) stay on the 100K corpora pinned in `manifest.json` (`agreement.corpus`), cached in `.build/keyboard-sources/corpora-100K`, because 1M measured no better for them. Archives are streamed without extracting files to disk; URL, license, hash, size and the single sentence file are checked. `--without-corpora` explicitly produces seed-only context and labels it accordingly.

Індекс метаданих Parquet використовувався лише для відкриття точних URL; його читання через pyarrow не є залежністю звичайної збірки. `--languages uk en ru` перебудовує обрані мови; `--pinyin-only` — лише піньїнь. Початкова база піньїню зафіксована у `keyboard-pinyin-baseline.txt`, щоб пріоритет покриття не залежав від попереднього виходу формувача.

Parquet was used only to discover exact URLs; pyarrow is not a normal build dependency. `--languages uk en ru` rebuilds selected languages; `--pinyin-only` rebuilds only Pinyin. `keyboard-pinyin-baseline.txt` freezes prior common-entry coverage so rebuilds do not depend on the last generated output.
