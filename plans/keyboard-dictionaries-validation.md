# Клавіатура: результати перевірки / Keyboard verification

Дата / Date: 2026-11-28. Локальна підписана збірка / Local signed build: **1.0 (72)**.

## Реалізовано / Implemented

11 частотних алфавітних пакетів: англійська, українська, німецька, іспанська, французька, італійська, польська, португальська, російська, чеська, гінді. Разом 771 723 слова, 51 889 362 байти; українська — 75 082 слова, 843 з апострофом. Окремо 80 000 китайських записів піньїню. З 1 100 000 речень підготовлено 220 000 контекстних пар. Частоти походять із wordfreq 3.1.1, перевірка словоформ — Hunspell, контексти — Leipzig, піньїнь — Rime Ice. Точні версії, ліцензії й контрольні суми містяться в `ios/Keyboard/Lexicons/manifest.json`, `LICENSES/` та `scripts/keyboard-sources.lock.json`.

11 weighted alphabetic packs contain 771,723 words / 51,889,362 bytes; Ukrainian includes 75,082 words and 843 apostrophe entries. Chinese Pinyin has 80,000 records. The context layer contains 220,000 pairs from 1,100,000 sentences. Sources: wordfreq 3.1.1, Hunspell, Leipzig downloads, Rime Ice. Exact source revisions, licenses and hashes are retained with the packs. Frequency/corpus snapshots are historical, not current chat training; the keyboard does not embed a full morphological engine.

Власні слова й скорочення: до 256 ручних записів; до 2 000 додаткових записів Apple; навчання на явно вибраних підказках — до 256 слів та 128 однослівних контекстів на мову. Є вимкнення та фізичне очищення навчання зі збереженням ручних записів. Повідомлення повністю не зберігаються. Набір і пошук не потребують мережі. Самостійне додавання базових виправлень — `scripts/keyboard-seeds.json`, потім повторна побудова за інструкцією `scripts/keyboard-build-README.md`.

Custom vocabulary: 256 manual entries, 2,000 Apple supplementary entries, selection-only learning bounded to 256 words and 128 single-word contexts per language. Learning can be disabled and physically cleared while preserving manual entries. Complete messages are not retained; typing lookup makes no network requests. Maintain authored base corrections in `scripts/keyboard-seeds.json` and rebuild using `scripts/keyboard-build-README.md`.

## Швидкість / Performance

Власний індекс працює поза головним потоком. Системний словник UIKit більше не завантажується обов’язково й не викликається за наявності справного власного пакета. Ручні ключі та оцінки повторно використовуються. Вибір слова перебудовує лише малий шар навчання. Пошук має обмеження обходу та захист від циклічних пошкоджених пакетів; неактивна мова вивільняється. Смуга підказок має сталу висоту.

Native lookup runs in a separate actor. UIKit spelling is now only a missing-pack fallback, without unconditional main-thread warmup. Cached normalized keys and ranking avoid repeated work. Selection rebuilds only the small learned overlay. Traversal is bounded, malformed cycles cannot grow the heap without limit, inactive vocabularies are released, and the suggestion strip keeps its reserved height.

Повний рушій перевірено на Mac з 2 000 системних, 256 ручних, по 256 вивчених слів та 128 контекстів EN/UK. 104 запити × 20 повторів. Оброблення JSON включено; справжнє захищене сховище, екран і затримка від пальця до символу виключені.

Actual actor on Mac with 2,000 supplementary, 256 manual, 256 learned words and 128 contexts per EN/UK language. 104 queries × 20 repetitions. JSON/validation CPU is included; actual Keychain I/O, UIKit rendering and touch-to-text latency are excluded.

| Показник / Metric | Перед оптимізацією / Before | Остаточний незалежний прогін / Final separate run | Повтор кореневого агента / Root rerun |
|---|---:|---:|---:|
| 95% пошуків / warm p 95 | 9.473 ms | 1.391 ms | 1.342 ms |
| Найповільніший / warm max | 11.363 ms | 1.728 ms | 1.591 ms |
| Обробка вибору / selection CPU | 122.212 ms | 4.622 ms | 3.955 ms |
| Наступний пошук / next match | 27.773 ms | 0.228 ms | 0.207 ms |

Остаточний окремий прогін: перше завантаження EN/UK — 45,10/41,23 мс, перемикання — до 42,90 мс для 95% з малої вибірки шести перемикань; це підготовка у фоновому потоці. Пам’ять процесу — близько 32,85 МБ. Повторні пошуки не читали сховище. Ці виміри не є гарантією затримки на iPhone або доказом переваги над Apple.

Separate final run: cold EN/UK prepare 45.10/41.23 ms; switch p 95 42.90 ms from only six switch samples, prepared off the main actor. Process peak RSS approximately 32.85 MB. Warm queries performed zero storage reads. These are local measurements, not an iPhone latency guarantee or an Apple comparison.

Повторення / Reproduce:

```sh
python3 scripts/keyboard-benchmark.py
```

Результат / Output: `.build/keyboard-benchmark/summary.json`, `observations.json`. Лише штучні дані, справжній словник користувача не читається. Synthetic fixtures only; no real user dictionary access.

## Перевірки й межі / Checks and limits

- Повний підписаний набір iOS: 61 перевірка, 58 успішних, 3 пропущені, 0 помилок. Після останнього контекстного виправлення окремо повторено всі 8 перевірок словників; успішно. Full signed iOS suite: 61 tests, 58 passed, 3 skipped, zero failures; all 8 lexicon tests reran successfully after the final context fix.
- 8 перевірок формувача, перевірка всіх 11 пакетів і контрольних сум, повторна побудова UK та піньїню з ідентичними байтами. 8 builder tests, all 11 packs and checksums validated, byte-identical UK/Pinyin rebuild.
- Фактична клавіатура імітатора: «Приввіт → Привіт » натисканням, «Доброго » → «ранку/вечора/дня», «п’ят» → «п’ять/п’яти»; поле зберігало ту саму геометрію. Actual simulator extension: tapped typo replacement, contextual prediction, apostrophe completion and unchanged host-field geometry in the fixture.
- Фактичний екран словника: додавання «тест» через Tacet, збереження, українські назви, підтвердження очищення та збереження ручних записів. Після перевірки початкові налаштування й усі словники навчання імітатора відновлено та звірено; тимчасовий застосунок видалено. Actual dictionary UI: typed/saved custom word, localized labels, reset confirmation, manual entries preserved. Original simulator settings/all learned data restored and compared; QA app removed.
- Повторний огляд фактичного коду й ізольовані відтворення: виправлено повторення ідентифікаторів, пошук власних помилок, цикли пошкоджених пакетів, великі літери та відсікання контекстних варіантів. Same-provider review plus isolated reproductions passed after fixes. Different-provider consultation attempts did not return a usable review; none is claimed.
- Застосунок та розширення 1.0 (72) підписані, перевірені й установлені локально на підключений iPhone; номер установленого застосунку прочитано окремо. App and extension 1.0 (72) signed, verified and locally installed; installed app metadata independently reread.
- Відчуття натискання, фактична затримка на фізичному iPhone, порівняння з Apple та повний багатомовний голосовий майстер не перевірені цим виміром. Physical touch feel/latency, Apple comparison and full multilingual voice tour remain unmeasured. Public release was not performed.

Оцінка перевіреної реалізації: функціональність 9/10, підтримуваність 8/10, зручність локально перевірених сценаріїв 8/10, швидкість локального рушія 9/10. Це інженерна оцінка в межах наведених перевірок, не оцінка користувачів фізичного телефона.

Engineering assessment within the tested scope: functionality 9/10, maintainability 8/10, observed local UX 8/10, local engine performance 9/10. This is not a physical-device user study.

Збережені докази / Retained evidence: [evidence/keyboard-20261128](evidence/keyboard-20261128). Full test log: `/tmp/tacet-lexicon-final-all-tests.log`; final lexicon log: `/tmp/tacet-lexicon-context-tests.log`; signed build: `/tmp/tacet-lexicon-device72-final.log`.
