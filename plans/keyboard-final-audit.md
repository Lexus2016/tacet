# Остаточна перевірка клавіатури / Final keyboard audit

Дата / Date: 2026-11-29. Кандидат / Candidate: **1.0 (79)**. База / Baseline: `53988e826005ca1166e81c6b26388eb0ad57e774` (78).

Вимоги: перевірити якість і швидкість, виправити підтверджені недоліки, зберегти й відправити код, установити на iPhone та розгорнути в TestFlight. Публічне подання App Store не замовлялося.

Requirements: audit quality and speed, repair confirmed defects, commit/push, install on iPhone and distribute through TestFlight. Public App Store submission is outside scope.

## Виявлення й виправлення / Finding and fix

Для `Пойду прогу| завтра` потрібне `прогуляюсь` уже було знайдене, але загальне правило редагування ставило всі короткі виправлення перед доповненнями. Виникали `прошу / прощу`, а потрібна форма зникала. Контрастні 72 приклади зафіксовані до зміни коду: очікувана підказка була видима лише у 6.

For `Пойду прогу| завтра`, the engine already found `прогуляюсь`, but the revisiting policy put all corrections before completions. Short unrelated corrections consumed both slots. The 72 caret/following-text contrasts were frozen before the code change; only 6 exposed the expected continuation.

Тепер при редагуванні одне місце може зайняти доповнення з явним фразовим підтвердженням. Друге доступне виправленню помилки. Буквальне слово та власні скорочення зберігають пріоритет. Звичайні доповнення без фразового підтвердження не витісняють виправлень. Геометрія, вібровідгук, мовні пакети й зберігання даних не змінені.

One revisiting slot can now hold a real, already ranked prefix completion supported by explicit phrase context. Another remains available for a correction. Literal input and explicit shortcuts retain priority. Ordinary completions cannot displace corrections. Geometry, haptics, vocabulary packs and persistence are unchanged.

## Підтвердження / Evidence

| Перевірка / Check | Результат / Result |
|---|---|
| Нові контрасти редагування / New editing contrasts | Перша й видима підказка / first and visible: **6/72 → 72/72**. [До / Before](evidence/keyboard-final-audit/before78.json), [після / after](evidence/keyboard-final-audit/after79.json). |
| Попередні сценарії / Existing cases | **248**, без погіршень / zero regressions. Набори / sets: 107 сценаріїв / scenarios, 90 мутацій / mutations, 27 додаткових фраз / additional phrases, 24 фразові форми / phrase forms. Контрольні суми вихідного коду збігаються / source hashes match. |
| Підписані тести iOS / Signed iOS suite | **75 total, 72 passed, 3 skipped, 0 failed**. [Підсумок / Summary](evidence/keyboard-final-audit/checks79.json). |
| Формувач і пакети / Builder and packs | **11** успішних перевірок / passed tests; **11** мовних пакетів / alphabetic packs; **80 000** записів піньїню / Pinyin records. |
| Справжні натискання / Actual simulator taps | **5/5**: курсор усередині, текст праворуч, виділення й дві контрастні форми. Текст праворуч збережений / interior caret, following text, selection and two contrasting forms; following text preserved. [Дані / Data](evidence/keyboard-final-audit/simulator79.json), [зображення / image](evidence/keyboard-final-audit/interior79.png). |
| Огляд коду / Code review | Окремий огляд змін не знайшов нових підтверджених дефектів / separate read-only diff review found no new confirmed defects. Зовнішній постачальник консультації недоступний через ліміт / different-provider consultation unavailable due to account limit. |
| Комплект і iPhone / Package and iPhone | **12** підписаних розширень / signed extensions; установлена версія **1.0 (79)** окремо прочитана / installed version independently reread. [Пакет / Package](evidence/keyboard-final-audit/package79.json), [пристрій / device](evidence/keyboard-final-audit/installed79.json). |
| Прибирання / Cleanup | Налаштування, навчання й початкові **5** клавіатур відновлені; тестовий застосунок видалений / settings, learning and original five-keyboard list restored; temporary host removed. [Підтвердження / Receipt](evidence/keyboard-final-audit/cleanup79.json). |

Парний вимір 78 → 79: 2080 звичайних запитів, 95-й процентиль **1,146 → 1,107 мс**. Окремі 900 запитів із розбором слова та вибором підказок біля курсора: **0,931 → 0,890 мс**. Теплих читань/записів тестового сховища немає. Суттєвого уповільнення не виявлено. По одному прогону на Mac; це не доказ статистичного прискорення чи затримки дотику на фізичному iPhone.

Paired 78 → 79: standard 2080-query p95 **1.146 → 1.107 ms**; separate 900-query parse/match/choices caret p95 **0.931 → 0.890 ms**. Zero warm synthetic storage reads/writes. No material slowdown observed. Single optimized Mac runs do not prove a statistical speedup or physical iPhone touch latency. [Повні виміри / Full measurements](evidence/keyboard-final-audit/performance79.json).

## Оцінка й межі / Assessment and limits

Підтверджений дефект редагування усунутий; усі його нові перевірки успішні. Загальна оцінка функціональності, зручності й підтримуваності — **9/10**, швидкості за локальним виміром — **9/10**. Це інженерна оцінка, не відсоток точності. Після початкової оцінки знайдений істотний недолік допрацьовано; непідтверджених 10/10 не присвоюємо.

The confirmed editing defect is repaired and all its new checks pass. Overall functionality, usability and maintainability assessment: **9/10**; locally measured performance: **9/10**. These are engineering judgments, not accuracy percentages. The audit led to a concrete additional repair; unsupported universal 10/10 is not assigned.

Загальна якість довільних речень ще потребує ширшої розмовної мовної бази й незалежної репрезентативної оцінки. У незміненому наборі 27 додаткових фраз очікуване слово перше у 18, видиме у 20; ці невдалі приклади збережені. Авторських фразових контекстів лише 15. Порівняння з Apple та фізична затримка дотику не перевірялися. Додавання відповідей до словника лише для підняття бала не виконувалось.

Arbitrary-sentence quality still needs broader conversational data and independent representative evaluation. In the unchanged additional 27-phrase set, expected words are first in 18 and visible in 20; failures remain preserved. There are only 15 authored phrase contexts. Apple comparison and physical touch latency were not measured. Expected answers were not seeded merely to inflate scores.

## Розгортання / Deployment

iPhone: установлення **1.0 (79)** підтверджене. Архів `/tmp/tacet-final79.xcarchive` створений, містить 12 розширень, сімейство пристроїв `[1]`.

iPhone: **1.0 (79)** installation verified. Archive `/tmp/tacet-final79.xcarchive` created with twelve extensions and device family `[1]`.

Пакет для TestFlight успішно експортований і перевірений: підпис Apple Distribution, профіль App Store, вимкнене налагодження, незмінний номер 79, 12 розширень. Попередження про недійсний вхід одного облікового запису Xcode не стало помилкою експорту; первісний висновок про блокування був передчасним, повідомлення користувачу виправлене. Завантаження й доступність групі ще очікують підтвердження. Доступ браузером до App Store Connect заборонений правилом середовища. Не повторювати неоднозначне завантаження без перевірки стану.

The TestFlight package was successfully exported and checked: Apple Distribution signature, App Store profile, debugging disabled, preserved build79 and twelve extensions. A stale-account warning did not prevent export; the initial authentication-blocker interpretation was premature and corrected in user communication. Upload and group availability still require confirmation. Browser App Store Connect access is prohibited by environment policy. Do not repeat an ambiguous upload without checking state. [Пакет / Distribution](evidence/keyboard-final-audit/distribution79.json), [стан / status](evidence/keyboard-final-audit/testflight79.json).

Локальні журнали / Local logs: `/tmp/tacet-final79-tests.log`, `/tmp/tacet-final79-device.log`, `/tmp/tacet-final79-archive.log`, `/tmp/tacet-final79-export.log`, `/tmp/tacet-final79-review.md`. Вони не включені в публічний код / not included in public source.
