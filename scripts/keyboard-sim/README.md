# Посимвольна симуляція набору / Letter-by-letter typing simulation

Стенд складає справжній рушій підказок для Mac і подає йому стани текстового поля — текст до курсора, після
нього, виділення — так, як їх бачить клавіатура. Результат — те, що показала б смуга підказок. Особисті
словники не читаються.

The runner compiles the real suggestion engine for the Mac and feeds it text-field states (text before the
caret, after it, the selection) as the keyboard sees them. It records what the strip would show. No personal
vocabulary is read.

```sh
python3 scripts/keyboard-sim.py gen                      # зафіксовані приклади / frozen cases
python3 scripts/keyboard-sim.py build --tag base --source-root <інша копія проєкту / another checkout>
python3 scripts/keyboard-sim.py build --tag new
python3 scripts/keyboard-sim.py run --tag base && python3 scripts/keyboard-sim.py run --tag new
python3 scripts/keyboard-sim.py report --tag new --compare base --split test
python3 scripts/keyboard-sim.py report --tag new --misses 'uk typo2/end visible'
```

Речення: Tatoeba (CC-BY 2.0 FR), українська й російська; розпакуйте `ukr_sentences.tsv` і `rus_sentences.tsv`
у `.build/keyboard-sim/tatoeba/` як `ukr.tsv` і `rus.tsv`. Жоден мовний пакет із них не будується, тож це
незнайомий розмовний текст. Речення з парним номером — половина `dev` (на ній підбирають константи),
з непарним — `test` (її наводять у звітах).

Sentences come from Tatoeba, which no language pack is built from. Even sentence ids are the `dev` half
(constants are tuned on it), odd ids the `test` half (reported).

| Сценарій / Scenario | Що перевіряє / What it checks |
|---|---|
| `type` | Кожне слово 400 речень набирається по літері в кінці тексту. Each word typed letter by letter at the end of the text. |
| `mid` | Те саме слово набирається всередині речення: решта речення стоїть після курсора. The same word typed inside the sentence. |
| `typo1`…`typo3` | Слово з 1, 2 чи 3 помилками (3 — від семи літер) в 11 положеннях: кінець тексту, повернення до слова, курсор усередині, курсор перед знаком, виділення слова, виділення поруч зі знаком, виділення разом зі знаком, пробілом, лапками чи дужкою. A word with 1–3 mistakes in 11 caret and selection positions. |
| `begun1`, `begun2` | Помилка в перших літерах довгого слова, яке ще набирають. A slip in the first letters of a long word still being typed. |
| `grammar-*` | Авторські речення `grammar-<мова>.tsv`: слово в дужках набирається по літері. Позначки: `num`, `digits`, `prep`, `pron`, `modal`, `adj`, `address`. Authored sentences; the bracketed word is typed. |
| `modern` | Чи відомі рушієві слова з `modern-<мова>.txt`. Whether the words of `modern-<lang>.txt` are known. |

Показники: `visible` — слово є серед показаних варіантів (набране в лапках не рахується), `first` — воно
перше; `after-N` — слово видно після N літер; `keystrokes-saved` — частка натискань, яких не довелося робити;
`form-visible` / `form-first` — коли смуга вперше показала це слово чи його іншу форму, чи була там потрібна
форма; `by-half` — слово з'явилося до половини набору.

Одруківки синтетичні (сусідня клавіша, пропуск, перестановка, зайва чи подвоєна літера), тож це діагностика,
а не частка виправлень у справжніх повідомленнях. Не вилучайте невдалі приклади й не додавайте їхні відповіді
до словника заради показника.

Typos are synthetic, so these figures diagnose the engine; they are not real-user accuracy. Do not remove
failing cases or seed their answers.

## Модель промахів пальця / Touch model

`python3 -I scripts/keyboard-sim/touch-model.py uk` моделює набір із гаусовим розкидом дотику по горизонталі
й рахує частку літер, що потрапили не на ту клавішу: із жорсткими межами клавіш і з правилом
`KeyboardTouchModel` (дотик біля межі йде до літери, якої словник очікує далі). 30 грудня 2026, українська,
розкид 0,28 ширини клавіші: 7,2% → 2,5% хибних літер, слів із хибною літерою 31,3% → 12,6%; правило
зіпсувало 341 правильний дотик і виправило 10 162. Це модель, а не вимір на пальцях: справжній розкид,
вертикальні промахи й слова поза словником вона не описує.

The script simulates Gaussian horizontal touch noise and counts letters landing on the wrong key, with fixed
key borders and with `KeyboardTouchModel`. A model, not a measurement on real fingers.
