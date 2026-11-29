# Клавіатура, підключення й оплата: 81 / Keyboard, setup and payments: 81

Дата / Date: 2026-11-29. Стан / Status: in progress / у роботі.

## Вимоги / Requirements

1. Швидкий подвійний пробіл після слова чи числа дає крапку й пробіл; відступи, виділення та змінене поле захищені. Quick double-space after a word or number produces period plus space; indentation, selection and changed fields remain protected.
2. Перемикач 123 завершується під першою літерою третього ряду (Z в англійській); мінімальна ширина з видимим глобусом збережена. The mode key ends under row-three's first letter (English Z); retain minimum touch width with a visible globe.
3. Пробіл, Enter, надсилання й очищення поля повертають до букв. Space, Return, Send and host clearing return to letters.
4. Клавіатура не запускає Tacet; неактивний мікрофон показує підказку. Keyboard never launches Tacet; an inactive microphone shows manual instructions.
5. Купівля/відновлення/керування підпискою Apple, перевірка сервера та спільні хвилини; перші підписки подати з готовою новою версією. Apple purchase/restore/manage, server validation and shared allowances; submit first subscriptions with a ready new app version.
6. Просте підключення без повторів: три короткі кроки, довідка згорнута, однакові в налаштуваннях і навчанні. Simple setup without repetition: three brief steps, collapsed help, shared by Settings and onboarding.

## План і перевірки / Plan and checks

Реалізація → локальні тести → справжні натискання й екрани → сервер із резервною копією → тест Apple → iPhone → перевірений пакет → подання. Не замінювати чергу 80 неперевіреним пакетом. Зберегти дані, мови, постійну смугу, вібрацію й політику вибору моделей.

Implementation → local tests → actual taps and screens → server with backup → Apple test → iPhone → verified package → submission. Do not replace queued 80 with an unverified package. Preserve data, language identities, fixed strip, haptics and routing policy.

## Перевірка зауваження / Review claim check

[Apple 4.4.1](https://developer.apple.com/app-store/review/guidelines/#keyboard-extensions) прочитано: клавіатури не можуть запускати інші застосунки, крім Settings. За консервативним трактуванням рецензента старий openTacet видалено разом із WakeRequest. Подальша перевірка показала, що категоричне твердження про заборону відкриття власного застосунку не доведене: див. keyboard-app-opening-review.md. Готовий сеанс працює через наявний міст. Ідентифікатори 80 не змінені в 81. Мови з локальних 78/79 потрібно було додати заново після переходу на 80; повторна міграція в 81 не потрібна.

Apple 4.4.1 was read live: keyboards must not launch apps besides Settings. The old openTacet fallback was removed under a conservative interpretation. Later research does not establish a blanket prohibition on opening the containing app; see keyboard-app-opening-review.md. Ready sessions retain the existing bridge. Build 80 identities remain unchanged in 81. Local non-English 78/79 keyboards needed re-adding for 80; 81 adds no further identity migration.

Твердження про непідтверджене подання 80 застаріле: [квитанція](evidence/keyboard-final-audit/appstore80.json) підтверджує Waiting for Review. The no-submission claim is stale: the receipt confirms build 80 Waiting for Review.

## Покупки / Purchases

Договір, банк і податкові форми Apple активні. Група Tacet Plans 22629443 і чотири продукти ua.rawira.tacet.{basic,pro}.{monthly,yearly} існували до цих змін. Початковий висновок про порожню групу був зроблений під час завантаження й виправлений після повного читання; дублі не створювалися. Продукти ще Prepare for Submission. Власник окремо дозволив створити ключ перевірки; він збережений поза репозиторієм і на сервері з обмеженим доступом.

Apple agreement, bank and tax forms are active. Group Tacet Plans 22629443 and four products ua.rawira.tacet.{basic,pro}.{monthly,yearly} predate this change. The initial empty-group inference was made during loading and corrected after full reading; no duplicates created. Products remain Prepare for Submission. Owner explicitly approved a purchase-verification key; stored outside the repository and on server with restricted access.

Тарифи: Basic 4,99/39,99 USD, 600хв щомісяця, 3пристрої; Pro 9,99/79,99 USD, 2000хв щомісяця, 8пристроїв. Ціну на екрані завантажує StoreKit. Перший платний місяць отримує залишок Free один раз, річні пакети поновлюють хвилини за місячною річницею. Невикористані місячні хвилини не переносяться.

Catalog: Basic USD4.99/39.99, 600min monthly, 3devices; Pro USD9.99/79.99, 2000min monthly, 8devices. StoreKit supplies displayed prices. First paid month carries remaining Free allowance once; annual subscriptions replenish minutes on monthly anniversaries. Unused monthly minutes do not roll over.

Сервер перевіряє підпис Apple й поточний стан через Apple API, прив'язку акаунта та повтори. Застосунок завершує транзакцію після відповіді сервера; збій лишає її для повтору. Повернення й поновлення обробляються серверними повідомленнями. Тестове середовище Apple не записує справжній дохід. Sandbox and production are verified separately; no local Xcode signature is trusted by the server.

The gateway verifies Apple's signature and current status through Apple API, account ownership and duplicates. The app finishes only after server acknowledgment; failures leave transactions pending for retry. Refunds and renewals use server notifications. Sandbox does not record real revenue.

## Поточні докази / Current evidence

- 49 серверних тестів успішні; 7 окремих сценаріїв оплати включені. 49 gateway tests pass, including 7 focused billing cases and an HTTP integration case.
- Остаточний повний набір iOS після уточнення повідомлень: 79 загалом, 76 успішних, 3 пропущених, 0 помилок. Mac: 100 успішних, 0 помилок. Пізніше додано лише попередження про скасування підписки; воно включене в остаточний підписаний архів. Final iOS suite after purchase-message refinements: 79 total, 76 passed, 3 skipped, 0 failed. Mac: 100 passed, 0 failed. The later cancellation-warning wording is compiled in the final signed archive.
- Сервер iap81 підготовлений на 127.0.0.1:18789, резервна копія бази /opt/tacet-plan-pilot/data/before-iap81.sqlite. Налаштування джерел збігаються з початковим HEAD за контрольними сумами; чинні ключі й маршрути збережені. API-health200 та неавторизований запит покупок401 перевірені.
- Staged iap81 on loopback18789 with database backup. Live source matched pre-change HEAD hashes; existing credentials and routing policy preserved. Health200 and unauthenticated purchase401 checked.
- Новий ключ прийнятий Sandbox API (помилка4000006 для навмисно неіснуючої транзакції0); Production поки повернув401. Це ще не доказ успішної покупки. New key accepted by Sandbox API (4000006 for intentionally invalid transaction0); Production returned401. This is not proof of a successful purchase.

## Ще не завершено / Outstanding

Ще потрібні справжня тестова покупка та відновлення, перевірка неактивного мікрофона з повним доступом на iPhone, англійська картка магазину, знімки екрана покупок і подання чотирьох підписок разом із готовою версією. Зовнішня консультація не дала придатного результату (ліміт Claude, час очікування Cursor та інших); незалежний успішний огляд не заявляємо.

Real Sandbox purchase/restore, inactive microphone with Full Access on physical iPhone, English store metadata, purchase screenshots and first four products attached to the ready version remain. External consultation yielded no usable review (Claude limit, Cursor/other timeouts); no independent review pass claimed.

## Продовження перевірки / Verification continuation

Адреса повідомлень Apple збережена користувачем: тест Sandbox успішно доставлений (SUCCESS). [Квитанція / Receipt](evidence/keyboard81/apple-notification.json). Початкове припущення, що неактивна Save означає незбережену адресу, було неправильним. Production API повертає 401 до першого випуску: [учасник офіційного сховища Apple пояснив цю умову](https://github.com/apple/app-store-server-library-java/issues/92). Це не причина змінювати ключ, який уже працює в Sandbox; бойова покупка ще не перевірена.

User-saved notification URL works: Sandbox test delivery SUCCESS. The initial assumption that disabled Save meant unsaved data was wrong. Production API returns 401 before the first public release, as explained by the Apple library collaborator in issue 92. Do not rotate a working Sandbox key for that expected restriction; a production purchase remains unverified.

Справжні натискання симулятора:10/10 перевірок успішні —5подвійних пробілів,4повернення до літер,1вирівнювання123ізZ. Мікрофон без повного доступу показує інструкцію й лишає поле відкритим. Це не фізична перевірка мікрофона з повним доступом. [Дані / Taps](evidence/keyboard81/taps.json).

Actual simulator taps:10/10 checks pass:5double-spaces,4boundary resets,1mode/Z alignment. Without Full Access the microphone shows instructions and keeps the host field visible. This is not a physical Full Access microphone test.

Локальний вимір:2080запитів,95-йпроцентиль1,146мс; теплих читань налаштувань/навчання0. Поодинокий прогін Mac, не затримка дотику на iPhone. Warm local benchmark:2080queries,p95=1.146ms,zero warm settings/learning reads; one Mac run, not physical touch latency. [Вимір / Measurement](evidence/keyboard81/performance.json).

Пакування спочатку не пройшло через конфлікт системного openrsync з Homebrewrsync3.5.2, а не через код. Команда з PATH=/usr/bin:/bin:/usr/sbin:/sbin успішно експортує IPA. Не змінювали глобальні програми чи профілі користувача.

Initial export failed due to system openrsync/Homebrewrsync3.5.2 mismatch, not app code. A command-scoped system PATH exports the IPA successfully; no global tools or user profiles changed.

Основна мова має бути English (U.S.) за прямою вимогою власника. [Англійські поля / English metadata](app-store-english81.md) готові; фактичне поле App Store ще не змінене. Primary must be English (U.S.) per owner; English fields prepared, actual App Store setting unchanged.

## Остаточна перевірка екранів / Final screen verification

Переглянуто справжнє відображення KeyboardLanguagesView англійською та українською. Український заголовок було обрізано; скорочено до «Підключення», повторне відображення збережене без обрізання. Тимчасовий тест видалений, проєкт згенеровано заново. [EN](evidence/keyboard81/setup81-en.png), [UK](evidence/keyboard81/setup81-uk.png).

Inspected the actual view rendered in both languages. Shortened the truncated Ukrainian title and rendered again. Temporary screenshot test removed and project regenerated. These isolated-view images verify layout, not a signed-in account or a loaded StoreKit catalog.

| Було / Before | Стало / After |
| --- | --- |
| Повторені абзаци в налаштуваннях і навчанні / Repeated setup paragraphs | Спільні три кроки, одна кнопка налаштувань / Three shared steps and one Settings button |
| Довідка й перелік мов постійно відкриті / Long help and language list | Додаткові відомості згорнуті / Help and languages collapsed |
| Обрізаний український заголовок / Truncated Ukrainian title | «Підключення» повністю видно / Short title fully visible |
| Пояснення перекладу через терміни розкладки / Technical translation helper | Просте пояснення: залиште вимкненим для мови диктування / Plain leave-off instruction |
| При видаленні не пояснено оплату / No cancellation warning | Спільне попередження: спочатку скасувати підписку Apple / Cancel Apple subscription before deleting |
| Тариф з технічною назвою / Raw plan title | Tacet Basic або Tacet Pro / Named plan |
| Екрана купівлі не було / No purchase screen | Окремий вибір місячного/річного тарифу, відновлення й керування / Separate purchase, restore and manage screen |

Тимчасовий застосунок перевірки видалено; параметри навчання, слова, початкові п’ять клавіатур і параметри застосунку відновлено. Чужі пристрої акаунта не витіснялися. [Квитанція / Receipt](evidence/keyboard81/cleanup81.json).

Temporary host removed; learning, vocabulary, original five keyboards and app preferences restored. No existing account device was replaced.

## Межі оцінки / Assessment limits

Функціональність перевірених змін клавіатури: 9/10; підтримуваність: 8/10; переглянуті екрани підключення: 9/10; швидкість локального рушія: 9/10. Це інженерна оцінка, а не підтвердження 10/10 у всіх застосунках на фізичному iPhone. Готовність платежів до подання лишається непідтвердженою до справжньої тестової покупки й відновлення.

Verified keyboard functionality 9/10; maintainability 8/10; inspected setup UX 9/10; local engine performance 9/10. These are engineering judgments, not universal physical-device proof. Purchase submission readiness remains pending real Sandbox purchase and restore.

## Завантаження / Upload

Apple прийняла остаточну 1.0 (81) і почала обробку. Це не доказ доступності в TestFlight чи подання на модерацію. На iPhone встановлено той самий остаточний архів; номер 81 окремо прочитано після встановлення. Подання 80 збережене. [Квитанція завантаження / Upload receipt](evidence/keyboard81/upload81.json), [iPhone](evidence/keyboard81/installed81.json), [пакет / artifact](evidence/keyboard81/artifact81.json).

Apple accepted final build81 and began processing; internal TestFlight availability and new App Review submission remain unverified. Final archive installed on iPhone and version independently reread. Queued80 preserved. [Супровід і подальші кроки / Operations and remaining steps](keyboard81-operations.md).
