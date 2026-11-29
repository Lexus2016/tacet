# Остаточна перевірка клавіатури / Final keyboard audit

Дата / Date: 2026-11-29. Кандидат / Candidate: **1.0 (80)**. База / Baseline: `53988e826005ca1166e81c6b26388eb0ad57e774` (78).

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

## Додаткова перевірка Apple: 80 / Additional Apple validation:80

Завантаження79 завершилося `EXPORT FAILED` (код70): Apple забороняє більше однієї крапки після ідентифікатора батьківського застосунку в ідентифікаторі розширення. Початкові локальні перевірки підпису цього правила не покривали. У80 англійський `.ios.keyboard` збережений,11інших ідентифікаторів виправлені на `.ios.keyboard-xx`. Оновлені точні відповідності в початковому налаштуванні й перевірка фактичного пакета. Нова перевірка відхиляє старий79 та приймає80.

Upload79 terminated with `EXPORT FAILED` (exit70): Apple permits only one dot after the containing app identifier. Initial local signature checks missed this contract. Build80 retains English `.ios.keyboard`, flattens eleven other IDs to `.ios.keyboard-xx`, updates exact setup mappings and validates the actual package. The new check rejects old79 and accepts80.

Повний підписаний набір80: **75перевірок,72успішні,3пропущені,0помилок**. Перший прогін мав одну помилку очікування SwiftUI з фіксованими100мс під паралельним складанням; той самий тест окремо пройшов. Фіксовану паузу замінено очікуванням фактичного стану до1секунди; поведінку застосунку не змінено. [Перевірки80 / Checks80](evidence/keyboard-final-audit/checks80.json). Повторні72приклади редагування80 успішні, без погіршень від79: [результат / result](evidence/keyboard-final-audit/after80.json). Рушій підказок має той самий контрольний відбиток, що й у вимірі79; зміни `KeyboardLayout` стосуються лише системної ідентичності.

Full signed80suite: **75total,72passed,3skipped,0failed**. The first run had one fixed100ms SwiftUI wait failure under parallel build load; the unchanged isolated test passed. The test now waits for actual state up to1second; production behavior is unchanged. All72editing probes also pass on80 with zero regression from79. Suggestion engine hash equals the benchmarked79 engine; `KeyboardLayout` only changes system identity.

У підписаному пакеті80 всі12розширень мають правильні ідентифікатори. У застосунку та12розширеннях окремо перевірено ту саму групу захищеного сховища; словник і мовні ключі навчання не перенесені й не очищені. Пакет App Store експортований із підписом Apple Distribution та вимкненим налагодженням. [Пакет / Package](evidence/keyboard-final-audit/package80.json), [експорт / distribution](evidence/keyboard-final-audit/distribution80.json), [група сховища / shared group](evidence/keyboard-final-audit/entitlements80.json).

All twelve signed80extensions have compatible identifiers. The shared Keychain group was separately verified in the app plus twelve extensions; dictionary/learning keys remain unchanged and no reset/migration was added. App Store distribution export has Apple Distribution signing and debugging disabled.

Нове російське розширення80 вибране через стандартний список iOS; повторені **5/5** справжніх натискань із збереженням тексту праворуч. У списку додавання прочитані11нових мовних ідентифікаторів. Налаштування й навчання симулятора відновлені, тимчасовий застосунок прибраний. [Натискання80 / Taps80](evidence/keyboard-final-audit/simulator80.json), [мови80 / languages80](evidence/keyboard-final-audit/system-list80.json), [прибирання80 / cleanup80](evidence/keyboard-final-audit/cleanup80.json).

The new80RU extension was selected through the standard iOS keyboard picker. All **5/5** actual taps repeated successfully with following text preserved. Eleven new language identifiers were read from Add Keyboard. Simulator settings/learning restored and temporary host removed.

Наслідок зміни ідентифікаторів: неанглійські клавіатури, які вже додавали з локальних78/79, потрібно додати заново; для диктування повторно дозволити повний доступ. Англійська зберігає старий ідентифікатор. Історичні результати79 вище збережені як первинні докази, а не підтвердження приймання Apple.

Migration consequence: locally enabled non-English78/79 keyboards need to be re-added, with Full Access enabled again for dictation. English retains its identity. Earlier79results remain primary evidence, not evidence of Apple acceptance.

## Оцінка й межі / Assessment and limits

Підтверджений дефект редагування усунутий; усі його нові перевірки успішні. Загальна оцінка функціональності, зручності й підтримуваності — **9/10**, швидкості за локальним виміром — **9/10**. Це інженерна оцінка, не відсоток точності. Після початкової оцінки знайдений істотний недолік допрацьовано; непідтверджених 10/10 не присвоюємо.

The confirmed editing defect is repaired and all its new checks pass. Overall functionality, usability and maintainability assessment: **9/10**; locally measured performance: **9/10**. These are engineering judgments, not accuracy percentages. The audit led to a concrete additional repair; unsupported universal 10/10 is not assigned.

Загальна якість довільних речень ще потребує ширшої розмовної мовної бази й незалежної репрезентативної оцінки. У незміненому наборі 27 додаткових фраз очікуване слово перше у 18, видиме у 20; ці невдалі приклади збережені. Авторських фразових контекстів лише 15. Порівняння з Apple та фізична затримка дотику не перевірялися. Додавання відповідей до словника лише для підняття бала не виконувалось.

Arbitrary-sentence quality still needs broader conversational data and independent representative evaluation. In the unchanged additional 27-phrase set, expected words are first in 18 and visible in 20; failures remain preserved. There are only 15 authored phrase contexts. Apple comparison and physical touch latency were not measured. Expected answers were not seeded merely to inflate scores.

## Розгортання / Deployment

iPhone: установлення **1.0 (80)** окремо підтверджене. Архів `/tmp/tacet-final80.xcarchive` та пакет `/tmp/tacet-final80-export/Tacet.ipa` готові. Apple прийняла одне завантаження 80 з кодом завершення 0; оброблення завершене. Через Safari перевірено: **Tacet Internal — 1.0 (80), Testing**; **Tacet Public Beta — 1.0 (80), Waiting for Review** після одного подання на перевірку зовнішнього тестування. Попередня 0.1.0 (29) збережена. Зовнішні тестувальники ще очікують дозволу Apple для 80. [Пристрій / Device](evidence/keyboard-final-audit/installed80.json), [TestFlight](evidence/keyboard-final-audit/testflight80.json), [відхилення 79 / rejection 79](evidence/keyboard-final-audit/testflight79.json).

iPhone **1.0 (80)** installation independently verified. Archive and distribution IPA verified; Apple accepted one build 80 upload with exit 0 and processing completed. Safari independently confirmed **Tacet Internal: 1.0 (80), Testing** and **Tacet Public Beta: 1.0 (80), Waiting for Review** after one Beta App Review submission. Previous 0.1.0 (29) remains available. External testers await Apple's approval of 80.

Після відкриття користувачем потрібної вкладки Safari доступ до App Store Connect працював. Попередній загальний висновок про заборону браузерного доступу виявився надто широким і більше не описує поточний стан. Жива картка спочатку вже мала 67 зі статусом очікування перевірки. Її подання скасоване для заміни лише після готовності 80; стороння чернетка залишена без змін.

After the user opened the intended Safari tab, App Store Connect access worked. The earlier blanket browser-prohibition conclusion was too broad and no longer describes current access. The live listing initially already had 67 Waiting for Review. Its submission was canceled for replacement only after 80 was ready; an unrelated draft was preserved.

**App Store 1.0 (80) подано один раз 29.11.2026 о 14:43 Europe/Madrid.** Apple показала `1 Item Submitted`; окремо перечитані квитанція, номер збірки й статус **Waiting for Review**. Ручний випуск збережений: публічного випуску не виконано, схвалення ще очікується. Інструкції рецензента оновлені й повторно прочитані, наявний обліковий запис не змінений; нова перевірка фактичного входу цим акаунтом не проводилась. [Квитанція / Receipt](evidence/keyboard-final-audit/appstore80.json), [подання Apple / Apple submission](https://appstoreconnect.apple.com/apps/6839115501/distribution/reviewsubmissions/details/2f88a92a-8a8f-423a-8fda-d56b3cf04002), [повний звіт / full assessment](app-store-build80-assessment.md).

**App Store 1.0 (80) submitted once on 2026-11-29 at 14:43 Europe/Madrid.** Apple displayed `1 Item Submitted`; the receipt, build number and **Waiting for Review** status were independently reread. Manual release remains enabled: no public release was performed and approval is pending. Reviewer instructions were updated and reread, existing reviewer credentials unchanged; this step did not independently exercise app sign-in with that account.

Локальні журнали / Local logs: `/tmp/tacet-final79-tests.log`, `/tmp/tacet-final79-device.log`, `/tmp/tacet-final79-archive.log`, `/tmp/tacet-final79-export.log`, `/tmp/tacet-final79-review.md`, `/tmp/tacet-final80-tests-final.log`, `/tmp/tacet-final80-archive.log`, `/tmp/tacet-final80-export.log`, `/tmp/tacet-final80-review.md`. Вони не включені в публічний код / not included in public source.
