# Own-app activation83 / Активація власного застосунку83

Date / Дата:2026-11-29. User explicitly requested own Tacet launch and corrected store description. Користувач прямо доручив запуск власного Tacetй оновлення опису.

## Implementation / Реалізація

- Inactive microphone tap opens the fixed, one-time `tacet-dictation://activate` URL using public `UIScene.open`. No responder-chain UIApplication access. Неактивний мікрофон відкриває тільки адресу активації власного Tacetчерез відкритий інтерфейс сцени.
- Existing shared-Keychain nonce expires after45seconds and is consumed once. Ключ у спільній Зв’язці ключів діє45секунд і використовується один раз.
- A short activation intent retains the original Field/layout; edits, trackpad, field mismatch, expired intent, revoked Full Access or opening failure clear it. Late failure callbacks check the request identity before clearing state. Короткочасний намір прив’язаний до поля й мови; зміни, помилки та відкликання доступу його скасовують. Запізніла відповідь не скасовує новіший запит.
- Ready-session microphone path still sends a command directly without relaunch. Typing without Full Access remains functional. За готового сеансу запит іде одразу; звичайний набір працює без повного доступу.
- The main app continues activation when a cold launch finishes checking account access. Sign-in, consent and microphone permission remain required where applicable. Після холодної перевірки входу активація продовжується; потрібні дозволи й згода зберігаються.
- Return uses the system back arrow or app-switch gesture. Exact-field automatic resumption is conditional; if recording has not started, tap the microphone again. No host-app identification or undocumented auto-return. Повернення — системною стрілкою чи жестом; за потреби мікрофон натискають знову.

## Checked / Перевірено

Public scene opening was exercised by actual taps in the real simulator keyboard extension with Full Access. Both a cold and warm target launch displayed Tacet’s sign-in UI. The simulator has no signed-in account, so these checks do not prove microphone arming after a successful login. Full iOS suite after duration settings:81 total,78 passed,3 skipped,0 failures.

Справжні натискання в розширенні симулятора відкрили Tacetпри холодному й повторному запуску. У симуляторі немає входу, тому з’явився екран акаунта; підготовку мікрофона після входу тут ще не доведено. Повні тести iOSпісля вибору тривалості:81 загалом,78 успішних,3 пропущених,0 помилок.

A synthetic ready-session bridge received selected text and returned replacement `hi`, while the host remained visible. This validates keyboard routing and result insertion, not speech recognition or a paid provider call. A no-Full-Access tap retained the host and showed the expected Settings instruction.

Тестовий готовий міст отримав виділення й повернув `hi` без переходу з поля. Це перевірка маршруту й вставлення, а не розпізнавання голосу. Без повного доступу поле лишилося відкритим і показало інструкцію налаштувань.

The controlled return test used the real system back arrow. Automatic resume was not observed after returning to a visually unchanged field; the exact Field guard can reject a recreated input context, and the documented second microphone tap is the fallback. Editing also did not auto-start recording; that negative observation alone is not an independent proof of cancellation because the positive auto-resume control did not fire.

Повернення перевірено справжньою системною стрілкою. Автоматичний старт після повернення до візуально того самого поля не спостерігався: точна перевірка може відхилити перевідтворений контекст введення. Запасний шлях — ще одне натискання мікрофона. Після редагування автоматичного старту теж не було; сам цей негативний результат не є незалежним доказом скасування, бо позитивний автоматичний старт не спрацював.

Evidence / Докази: [native cases](evidence/activation83/native83.json), [return](evidence/activation83/return83.json), [no Full Access](evidence/activation83/no-full-access.json).

## Metadata / Опис

Updated app setup guidance, [English store description](app-store-english81.md) and [review notes](app-review-notes83.md). These are prepared files; actual App Store Connect fields are not yet changed because browser access to that page was prohibited by the tool. The old categorical4.4.1 interpretation is corrected in [research](keyboard-app-opening-review.md). Competitor behavior and API availability are not a guarantee of Apple approval.

Оновлено підказку застосунку, англійський опис і примітки для перевірки. Фактичні поля App Store Connectще не змінені через заборону браузерного інструмента. Старе категоричне трактування виправлено; схвалення Appleне гарантуємо.

## Remaining / Залишилося

Actual no-charge TestFlight purchase/restore, English primary metadata and first subscription submission. Apple accepted83 for processing at17:21 local time; TestFlight availability is not yet verified. Preserve queued80/manual release. Build82 purchase fixes and English-only legal pages remain included.

Тестова покупка й відновлення, англійські поля та перше подання підписок. Apple прийняла83 на обробку о17:21; доступність у TestFlight ще не перевірено. Подання80і ручний випуск зберегти. Виправлення82включені.

## Session duration / Тривалість сеансу

Owner chose a15/30/60-minute menu with60as default. The choice is persisted and validated; missing/invalid preferences use60. Changing it during an active session starts a new countdown from now; changing it while inactive does not start a microphone. The existing per-dictation capture limit is unchanged. Idle ready time is not billed as dictation. No measured battery comparison between15and60minutes is claimed.

Власник обрав список15/30/60хвилин із типовими60. Вибір зберігається; хибне чи відсутнє значення дає60. Зміна активного часу запускає новий відлік; без сеансу мікрофон не запускається. Ліміт одного диктанту не змінено. Готовність не списує хвилин тарифу. Порівняння заряду15і60не виміряне.

Two permanent tests cover new/invalid preferences and each saved choice. Native UI selected15,30,60,30from the actual menu; four change callbacks and stored30were confirmed, with microphone still idle. EN/UK normal and accessibility layouts render without truncation. Initial automation tapped blank space in the combined accessibility row; tapping the visible value opened the menu and the final interaction test passed. The temporary preview test was removed before archive.

Два постійні тести перевіряють типове й хибні значення та всі збережені варіанти. Справжні натискання вибрали15,30,60,30; отримано чотири зміни й збережені30, мікрофон лишився неактивним. Переглянуті українська й англійська версії зі звичайним і великим шрифтом. Початковий тест натискав порожню частину рядка; натискання на видиме значення відкрило список, остаточна перевірка пройшла. Тимчасовий тест прибрано.

[Duration proof](evidence/activation83/duration83.json), [UK normal](evidence/activation83/duration83-uk-normal.png), [UK large](evidence/activation83/duration83-uk-large.png), [EN large](evidence/activation83/duration83-en-large.png).

| Before / Було | After / Стало |
| --- | --- |
| Inactive mic showed manual instructions / Мікрофон показував ручну підказку | User tap opens own Tacet for activation / Натискання відкриває власний Tacet |
| Activation could miss a cold access-check completion / Холодна перевірка могла пропустити активацію | Activation continues after accepted check / Після входу активація продовжується |
| Fixed15-minute ready period / Фіксовані15хвилин | Menu15/30/60with60default / Список15/30/60із типовими60 |
| Setup described manual app opening / Опис ручного запуску | Describes keyboard-triggered activation and system return / Запуск із клавіатури й системне повернення |

## Release evidence / Докази випуску

Release archive83 and App Store export succeeded. The signed archive was installed on the physical iPhone; an independent device app-list read returned version1.0/build83. [Artifact fingerprints](evidence/activation83/artifact83.json), [package verification](evidence/activation83/package83.json), [installation readback](evidence/activation83/installed83.json). This proves packaging and installation, not real speech recognition or a Sandbox purchase.

Архів83 та експорт для App Store успішні. Підписаний архів установлено на фізичний iPhone; окреме читання списку застосунків повернуло1.0/83. Це доказ пакування й установлення; розпізнавання після входу та тестова покупка ще потребують перевірки.

Simulator cleanup: original keyboard list and app preferences restored, temporary fixture removed, original bridge state restored before removal. [Cleanup](evidence/activation83/cleanup.json).

У симуляторі відновлено початкові клавіатури й налаштування, видалено тимчасовий застосунок; перед цим відновлено стан обміну з клавіатурою.

## Quality assessment / Оцінка якості

For the implemented duration/activation slice: functionality9/10 (physical activation confirmed by owner; automatic resume not independently observed), maintainability9/10, usability9/10, typing performance9/10 (no engine changes; no physical latency benchmark). These are bounded engineering assessments, not a10/10 launch-readiness claim. Independent peer review was unavailable because of the advisor's monthly limit and is not counted as a pass.

Для зміни тривалості й активації: функціональність9/10 (власник підтвердив активацію; автоматичне продовження незалежно не спостерігалося), підтримуваність9/10, зручність9/10, швидкість набору9/10 (рушій незмінний; затримку на телефоні не виміряно). Це обмежені оцінки реалізації, а не твердження про готовність випуску на10/10. Незалежний рецензент недоступний через місячний ліміт; успішного висновку йому не приписуємо.

The owner confirmed on the physical iPhone83: inactive keyboard microphone opened Tacet, ready duration was60minutes, dictation worked after return. This is owner-reported device evidence, not an automated audio trace. [Physical confirmation](evidence/activation83/physical83.json).

Власник підтвердив на iPhone83: неактивний мікрофон відкрив Tacet, готовність показала60хвилин, після повернення диктування працює. Це перевірка власником на пристрої, а не автоматичний запис звукового шляху.

Apple upload completed successfully once and the package entered processing. [Upload receipt](evidence/activation83/upload83.json). This is not an App Review submission or proof of TestFlight availability.

Завантаження в Apple завершилося успішно з першої спроби; пакет перейшов на обробку. Це ще не подання на модерацію й не доказ доступності в TestFlight.

Source commit `7817e22f` was pushed and matched `origin/lite`. GitHub CI46283330410 passed macOS build/tests and repository secret scanning; Pages46283329790 succeeded. Local iOS checks are recorded separately. Final evidence-only follow-up does not change the tested production source. [CI receipt](evidence/activation83/ci83.json).

Зміни `7817e22f` відправлено й звірено з `origin/lite`. Перевірка GitHub46283330410 успішно склала й протестувала macOS та перевірила секрети; викладка сторінок46283329790 успішна. Локальні тести iOS зазначені окремо. Остаточне доповнення доказів не змінює перевірений робочий код.
