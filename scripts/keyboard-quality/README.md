# Якість підказок / Suggestion quality

Оцінювач складає справжній рушій і викликає той самий `Match.choices`, який показує клавіатура. Замість захищеного сховища використовує порожні тестові дані; особисті слова не читаються. Вихідні файли та приклади копіюються перед складанням, їхні контрольні суми записуються в результат.

The runner compiles the real engine and uses the production `Match.choices` policy. Empty synthetic storage replaces Keychain; personal vocabulary is never read. Sources and cases are frozen before compilation and their hashes accompany results.

```sh
python3 scripts/keyboard-quality.py --output .build/keyboard-quality/before.json
# Change the engine, then compare the same frozen cases.
# Змініть рушій, потім порівняйте ті самі зафіксовані приклади.
python3 scripts/keyboard-quality.py --compare .build/keyboard-quality/before.json
python3 scripts/keyboard-quality.py --cases scripts/keyboard-quality/validation.json
python3 scripts/keyboard-quality.py --cases scripts/keyboard-quality/context-validation.json
```

`--source-root /path/to/baseline` бере Swift-файли й мовні пакети іншої копії проєкту, але використовує поточний оцінювач і ті самі приклади. Це дозволяє перевірити попередню ревізію без перемикання робочої гілки.

`--source-root /path/to/baseline` evaluates another checkout's Swift sources/resources using the current runner and unchanged cases, without switching the working branch.

Набори / Datasets:

| Файл / File | Призначення / Purpose |
|---|---|
| `cases.json` | 107 зафіксованих сценаріїв 11 мов: виправлення, доповнення, наступне слово та захист правильних слів. 107 authored scenarios in 11 languages, including known-word protection. |
| `validation.json` | 90 детермінованих повторів літери, пропусків і перестановок у 30 словах EN/UK. 90 deterministic repeat/deletion/transposition mutations of 30 fixed EN/UK words. |
| `context-validation.json` | 27 додаткових природних фраз поза списком ручних контекстів. 27 natural phrase probes not copied from authored context seeds. |
| `phrase-forms.json` | 24 контрастні форми RU/UK/EN. 24 authored phrase-form contrasts. |
| `owner-chat.json` | 12 фраз зі справжнього чату власника 6 грудня 2026 (наказовий спосіб, 2-га особа множини, відмінок після прийменника, рідший іменник). 12 phrases from the owner's real chat. |
| `phrase-editing.json` | 72 зафіксовані зміни положення курсора й тексту праворуч для тих самих фраз. 72 frozen caret/following-text variants; no additional authored hints. |

`first` означає, що очікуване слово стало першою альтернативою. `visible` — що воно є серед двох альтернатив, або трьох передбачень наступного слова. Поточне набране слово в лапках не зараховується. Захист правильного слова оцінюється окремо: слово відоме, не має виправлень і лишається першим. Тому загальний рядок `all` поєднує різні перевірки й не є відсотком точності виправлень.

`first` scores the first alternative; `visible` scores either of the two alternatives, or three next-word predictions. The quoted literal is excluded. Protection cases instead require known status, no corrections and the literal retained. Thus `all` combines different checks and must not be described as spelling accuracy.

Ці приклади не є репрезентативною вибіркою повідомлень користувачів. Частина неоднозначна: наприклад, `hellp` може означати `help` або `hello`. Не вилучайте невдалі приклади після зміни правил і не додавайте до словника їхні відповіді лише заради оцінки. Погіршення зберігаються в `changes.regressed`; порівняння відмовляється працювати зі зміненим набором прикладів.

This is diagnostic coverage, not representative user accuracy or an Apple comparison. Some inputs are ambiguous (`hellp` may mean `help` or `hello`). Do not remove failures or seed expected answers merely to improve the metric. Regressions remain in `changes.regressed`; comparisons reject changed case hashes.

Системні додаткові слова, власні скорочення, навчання та заміна тексту окремо перевіряються `KeyboardLexiconTests` і справжнім розширенням у симуляторі. Швидкість — окремим `python3 scripts/keyboard-benchmark.py`; оцінювач якості не вимірює затримку дотику на iPhone.

Supplementary words, shortcuts, learning and text replacement have separate iOS tests and actual simulator extension checks. Use `python3 scripts/keyboard-benchmark.py` for timing; this quality runner does not measure physical iPhone touch latency.


`everyday-phrases.json` covers 54 everyday scenarios in thirteen alphabetic languages plus five Chinese Pinyin conversions. Run the same fixtures with `--timings` to measure 20 warm passes per language, including caret parsing or Pinyin composition and the returned choices. Simulator touch and display latency are measured separately.

`everyday-phrases.json` містить 54 повсякденні сценарії тринадцяти алфавітних мов і п’ять прикладів китайського піньїня. Параметр `--timings` виконує 20 повторів для кожної мови після прогріву. Вимір охоплює розбір слова біля курсора або введення піньїня та отримання підказок. Час від дотику до відображення в симуляторі перевіряють окремо.
