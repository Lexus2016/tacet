# Контекст форми слова / Phrase-aware word forms

Дата / Date: 2026-11-29. Збірка / Build: **1.0 (78)**. База / Baseline: `9ac386211a7ba664a3bb697848aff75d8db4f406` (77).

Користувач уточнив, що для «Пойду прогу…» потрібне «прогуляюсь». Початкове припущення асистента про «пойду прогулку» було неправильним. Слово `прогуляюсь` уже було в пакеті, але контексту для `пойду` не було, тож перемагали частіші іменникові форми.

The user clarified the intended continuation as `Пойду прогуляюсь`. The assistant's initial noun interpretation was wrong. The verb already existed in the pack; missing context let more frequent nouns outrank it.

| Введено / Input | Перша підказка 78 / First suggestion |
|---|---|
| Пойду прогу | прогуляюсь |
| Пойду на прогу | прогулку |
| Вернулся с прогу | прогулки |

У тимчасовий контекст додано до двох попередніх слів, із зупинкою на пунктуації та новому рядку. Довший збіг має перевагу. Необов’язкове поле `phrases` уточнює лише доповнення вже початого слова; звичайні передбачення після пробілу не звужуються до теми прогулянок. Навчання й далі зберігає лише попереднє одне слово, не фразу. Захист правильних слів і ручних замін збережений; автоматичного переписування граматики немає.

Ephemeral context now holds at most two preceding words and stops at punctuation/newlines. Longest suffix matches first. Optional `phrases` refines a nonempty prefix only, without turning generic next-word predictions into walking-specific ones. Learning still persists only the previous single word. Known-word/manual replacement protection remains; no automatic grammar rewriting was added.

Додано 15 вручну перевірених контекстів RU/UK/EN і 24 контрастні приклади. Це конкретне фразове покриття, а не загальне розуміння граматики довільного речення. Інші мовні бази та двійкові пакети не змінені. Усі слова підказок уже є в пакетах.

The change adds 15 authored RU/UK/EN contexts and 24 contrast probes. It is specific phrase coverage, not general grammar understanding. Existing binary packs and other languages' data are unchanged; every hinted form exists in the packs.

Режим `--overrides-only` оновлює підказки й контрольні суми без завантаження джерел та перебудови баз. Перевіряє нормалізацію, межі контексту/кількості, наявність слів у перевірених пакетах до запису. Під час огляду виявлено й виправлено початковий недолік: відсутнє у базі слово могло непомітно відкидатися рушієм. [Інструкція](../scripts/keyboard-build-README.md), [огляд](evidence/keyboard-phrase-context/review78.md).

`--overrides-only` updates hints/checksums without downloading sources or rebuilding dictionaries. Shape, bounds and existing-pack membership are validated before writes. Review found and closed an initial missing-word validation gap that could have produced silently ignored hints.

Перевірено / Verified:

- Повний підписаний набір iOS: **73 перевірки, 70 успішних, 3 пропущені, 0 помилок**. Full signed iOS suite: **73 total, 70 passed, 3 skipped, zero failures**.
- **11 перевірок формувача**, контрольні суми всіх 11 мовних пакетів і 80 000 записів піньїню. **11 builder tests**, all 11 alphabetic packs and 80,000 Pinyin records validated.
- Нові 24 фразові приклади: потрібний варіант першим **8/24 → 24/24**. Попередні 224 сценарії не погіршилися. Це не репрезентативний відсоток точності. New phrase probes: first choice **8/24 → 24/24**; previous 224 diagnostic cases have no regressions. [До](evidence/keyboard-phrase-context/before77.json), [після](evidence/keyboard-phrase-context/after78.json).
- Три реальні натискання в російському розширенні симулятора дали правильні фрази зі збереженням введеного початку й одного пробілу. Three actual simulator RU-extension taps produced the intended phrases and one trailing space. [Результати](evidence/keyboard-phrase-context/simulator78.json), [знімок](evidence/keyboard-phrase-context/poydu-progulyayus.png).
- Підписані 12 розширень; версію встановленого на iPhone застосунку **1.0 (78)** окремо прочитано. Twelve signed extensions; installed iPhone version **1.0 (78)** independently reread. [Комплект](evidence/keyboard-phrase-context/package78.json), [версія](evidence/keyboard-phrase-context/installed78.json).
- Налаштування, навчання й початковий список клавіатур симулятора відновлені та звірені; тестовий застосунок прибраний. Simulator settings/learning/original keyboard list restored and compared; temporary host removed. [Підтвердження](evidence/keyboard-phrase-context/cleanup78.json).

Парний вимір 77 → 78 на Mac: 2080 звичайних запитів, 95-й процентиль **1,143 → 1,168 мс**; окремі 900 запитів для трьох російських фраз разом із розбором тексту — **1,011 → 0,949 мс**. Повторні звернення до тестового сховища — нульові. По одному прогону; це не доказ прискорення, не затримка фізичного iPhone та не порівняння з Apple. [Результати й контрольні суми](evidence/keyboard-phrase-context/performance78.json).

Paired single-run Mac measurements: standard p95 **1.143 → 1.168 ms** over 2080 queries; RU parser+match p95 **1.011 → 0.949 ms** over 900 queries. Zero warm storage calls. These do not prove a speedup or physical iPhone latency/Apple superiority.

Оцінка перевіреної реалізації: функціональність 9/10, підтримуваність 9/10, зручність 9/10, локальна швидкість 9/10. Обмеження: покриття авторських фраз невелике; для загальної граматики потрібна ширша мовна модель та окрема оцінка.

Engineering assessment within tested scope: functionality/maintainability/UX/local performance 9/10. Authored phrase coverage remains small; general grammar requires broader modeling and separate evaluation.

Журнали / Logs: `/tmp/tacet-phrase-final78-tests.log`, `/tmp/tacet-phrase-device78.log`, `/tmp/tacet-phrase-packs78-check.log`, `/tmp/tacet-phrase-perf-manifest.json`.
