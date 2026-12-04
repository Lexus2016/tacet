# Готовність Tacet до продажу · 30 листопада 2026

## iPhone

Apple прийняла збірку 1.0 (85). У кабінеті TestFlight перевірено статус Testing у Tacet Internal, один внутрішній тестувальник. На під’єднаному iPhone 15 Pro встановлено 85 без видалення застосунку. Пристрій заблокував запуск. Для тестової покупки відкрийте саме TestFlight, установіть 85 звідти й перевірте в системному вікні Apple, що оплата тестова. Після покупки звірте тариф і хвилини, відновіть покупку, перевірте голос на фізичному мікрофоні й вхід у той самий акаунт на Mac. Станом на перевірку серверна таблиця підтверджених транзакцій Apple порожня. [Квитанція](evidence/launch85/apple.json)

Договір Paid Apps Agreement активний. У черзі Waiting for Review — 1.0 (80), увімкнено ручний випуск. Група Tacet Plans має чотири продукти, кожен у стані Prepare for Submission. Перед заміною чинного подання пройдіть тестову покупку. Тоді приєднайте 85, усі чотири підписки та матеріали з архіву. Перевірте знімки й поля для рецензента кожного продукту. У технічному акаунті рецензента зайняті обидва місця Free, два iPhone без позначок тестових пристроїв. Потрібно визначити, який сеанс можна від’єднати. Вхід рецензента на чистому пристрої ще очікує перевірки. [Аудит](app-store-audit85.md)

Під час повторної перевірки iPhone був розблокований. На телефоні встановлено Tacet 1.0 (85) з ознакою збірки розробника (`builtByDeveloper: true`) та TestFlight 4.4.1. TestFlight відкрито на фізичному телефоні. Встановлення версії з TestFlight, тестова покупка й відновлення потребують підтвердження на телефоні. Актуальний пакет матеріалів — [редакція 2 для збірки 85](../dist/Tacet-iPhone-1.0-85-AppStore-r2.zip).

The unlocked iPhone reported a developer-installed build 85. TestFlight launched successfully. A TestFlight installation and a verified purchase and restore remain outstanding.

## macOS

Кандидат 2.0.1 (20001) зібрано зі знімка коду f93c1198 для Apple Silicon та Intel. Обидва образи пройшли підпис Developer ID, нотаризацію Apple, перевірку вкладеної квитанції та перевірку Gatekeeper. Підписи оновлень Sparkle перевірено. Файли в Downloads/Tacet-Mac-2.0.1-Candidate. Публічна версія на час перевірки — 2.0.0. [Контрольні суми](evidence/launch85/mac.json)

Код сервера збережено у гілці launch/stripe-mac-2.0.1 на ревізії 712263ce. В окремому каталозі сервера osoba підготовлено /opt/tacet-plan-pilot/releases/mac201-712263ce. У тимчасовому контейнері на тому самому образі Node, що використовує чинна служба, пройшли 52 тести. Справжній трафік обслуговує tacet-plan-iap81. На Mac пройшли 100 тестів. [Параметри Stripe](../gateway/README.md#mac-subscriptions--передплати-на-mac)

Тестовий Stripe створив усі чотири сторінки оплати, повторне відкриття повертало той самий сеанс. Портал керування відкривається. Для перевірки платіжної частини підписку створено через API Stripe з тестовим платіжним засобом. Підписані події Stripe надійшли через локальне пересилання в HTTP-обробник Tacet. Після першої покупки Basic сервер видав 700 хвилин, після річної Pro — 2100, з урахуванням 100 невикористаних безплатних. Два авторизовані клієнти з ознаками Mac та iPhone отримали той самий тариф. Повне повернення прибрало платний доступ. Введення картки покупцем на сторінці оплати й доставка подій на публічну адресу продавця ще потребують окремої перевірки. [Платіж](evidence/launch85/stripe-delivery.json) · [Сторінки оплати](evidence/launch85/stripe-checkout.json)

Якщо один із двох оплачених тарифів закінчився, сервер зберігає другий чинний тариф. На 100 000 синтетичних акаунтів 95% локальних читань тарифу й хвилин завершилися за 0,068 мс. Це вимір читання бази на одній машині. [Вимірювання](evidence/launch85/quota-benchmark.jsonl)

## Перехід до продажів

1. Власник підтвердив спільний робочий профіль Hrok.Bot для продажу Tacet на Mac. Для продуктів Tacet Basic і Tacet Pro вказати назву у виписці TACET та вибрати окрему конфігурацію кабінету Tacet. На вибраному рахунку звірити дані продавця, податки, чотири ціни, квитанції, портал і скасування наприкінці оплаченого періоду. Тестовий ключ не використовувати у робочому середовищі.
2. Увімкнути Stripe на підготовленому сервері з ключем обраного продавця та секретом його сповіщень. Перед перемиканням звірити наявний маршрут nginx: він виділяє адреси Apple, для Stripe потрібно зареєструвати публічний /v1/billing/stripe/webhook та авторизовані checkout/portal. Перевірити відповідь сервера, підпис і доставку без пересилання CLI. Встановити кандидат із образу на Mac, пройти покупку через інтерфейс і звірити платіж та хвилини. Реальне списання потребує погодження суми та платіжного засобу.
3. Випустити перевірений Mac-кандидат і подати перевірену версію iPhone з ручним випуском. Після появи публічної картки додати на сторінку iPhone пряме посилання магазину. Для першої кампанії звірити на реальному телефоні шлях від оголошення та виміряти переходи, встановлення й оплати з дотриманням обмежень платформи. [Сторінка iPhone](https://lexus2016.github.io/tacet/iphone.html) · [Повернення після оплати](https://lexus2016.github.io/tacet/billing.html)

Під час діагностики тестовий ключ з’явився у службовому виводі. Перевірено відсутність активних тестових підписок і відкритих сеансів оплати, усі чотири тестові продукти архівовано, локальний профіль CLI очищено. Сервіс відмовив у видаленні тимчасового середовища без входу власника. За умовами створення воно спливає 7 грудня 2026, якщо його не прив’язувати до акаунта. Для наступних перевірок використовуйте новий тестовий ключ.

**English release handoff.** iPhone build 85 is available to the owner in internal TestFlight, while build 80 remains in manual-release review. The paid agreement is active. Mac 2.0.1 is signed and notarized for both architectures. Stripe sandbox payment, refund and signed event delivery were verified against an isolated gateway. Desktop production activation uses the owner-approved Hrok.Bot merchant and still requires authenticated live setup and storefront verification. Apple purchase and restore, reviewer access, public release and campaign attribution remain open.

## Перевірка передплати на iPhone та кандидат 86

30 листопада на чинному сервері підтверджено дві транзакції Apple у Sandbox. Запис Pro Monthly має початок 30.11.2026 о 15:35:01 UTC та завершення 01.12.2026 о 15:35:01 UTC. На момент перевірки записів передплати Apple у Production та зареєстрованих оплат Apple у таблиці платежів було нуль. Користувач підтвердив відновлення тарифу на телефоні. Місячна передплата App Store триває до відповідної дати наступного місяця й може мати 28–31 день. TestFlight прискорює поновлення. [Правила строку](https://developer.apple.com/help/app-store-connect/reference/in-app-purchases-and-subscriptions/auto-renewable-subscription-information/) · [Умови тестування](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testing-subscriptions-and-in-app-purchases-in-testflight/)

Кандидат 86 читає чинний тариф і налаштування поновлення через StoreKit. Користувач із передплатою бачить її стан і системне керування. Розділ тарифів iPhone більше не запускає підготовку Solo. На телефоні було видно чотири каталоги моделей Parakeet і словник. Причину запису файлів під час попереднього оновлення встановити за поточним станом неможливо. Тест StoreKit перевірив придбання Basic, підвищення до Pro, відкладене зниження та скасування. 78 тестів iOS пройшли, три перевірки з окремими вимогами до обладнання та конфігурації пропущено. Пройшли дев’ять тестів серверної інтеграції Apple.

The server recorded two Sandbox transactions and a 24-hour test Pro period. Build 86 distinguishes current access, next renewal and cancellation, and removes the iPhone plan screen’s model-download trigger. The simulator StoreKit subscription lifecycle test passed. Hardware verification of the updated paywall remains open.

У робочому каталозі Hrok.Bot створено Tacet Basic ($4.99 на місяць, $39.99 на рік) і Tacet Pro ($9.99 на місяць, $79.99 на рік). На обох продуктах задано TACET для банківської виписки. Ціни у USD перечитано в картках продуктів. Наступний крок — підключити серверний ключ, окремий кабінет та підписані сповіщення Stripe. Створення ціни не підтверджує продажу.

Live Hrok.Bot catalog verified for both products and four USD prices. Gateway deployment, live webhook delivery and a storefront purchase remain open.

## Оновлення після ввімкнення робочої оплати

Робочий сервер Tacet приймає сповіщення Stripe. Для події завершення неоплаченого сеансу Stripe показав Delivered і код 200. Перевірка пошкодженого підпису дала 400. Чотири робочі ціни перевірено через окремі неоплачені сеанси Stripe. Поточна сторінка завантаження Mac веде на 2.0.0. Контрольні суми кандидата 2.0.1 збігаються для обох архітектур. Купівля з інтерфейсу Mac із подальшим наданням доступу ще потребує перевірки. У групі Tacet Internal збірка iPhone 1.0 (87) має статус Testing.

Production Stripe delivery for an expired unpaid checkout returned HTTP 200. Invalid signatures returned 400. Public Mac downloads still point to 2.0.0. The 2.0.1 candidate matches its release checksums. A paid production entitlement from the Mac UI and the build 87 physical-device subscription lifecycle remain unverified.

## Випуск Mac 2.0.1 та перевірка збереження Solo

Mac 2.0.1 опубліковано для Apple Silicon та Intel. Шість файлів, завантажених із загальнодоступного випуску, збіглися з перевіреним кандидатом. Посилання обох архітектур перевірено на всіх 12 мовних сторінках. На iPhone 15 Pro зі збіркою 87 збережено перелік 23 файлів Solo та їхній час зміни. Раніше у версії 86 спостерігалося неповне завантаження. Причину того першого зникнення не встановлено. На симуляторі встановлення збірки 88 поверх попередньої версії з повною моделлю зберегло кожен байт і час зміни всіх файлів.

Mac 2.0.1 was published for both architectures. Public artifact hashes and localized download links were verified. The iPhone 87 baseline and simulator upgrade observations are in plans/evidence/solo88.

## Подання iPhone 1.0 (88)

Після підтвердження власника збірку 80 відкликано. У картці версії збережено збірку 88 та ручний випуск. Для чотирьох передплат додано зображення та інструкції для рецензента. Стан на момент заміни — повторне подання ще не відправлено.

Build 80 was withdrawn with owner approval. Build 88 was saved with manual release. Review images and instructions were added for four subscriptions. Resubmission was still pending at the time of replacement.

У кабінеті Apple підтверджено чернетку з шести позицій — 1.0 (88), група Tacet Plans та чотири передплати. Кнопка подання активна. Додано локалізовані відео для всіх 12 мов та по шість нових знімків для 11 мов. Українська картка зберігає попередні шість знімків. Додано локалізовані адреси політики конфіденційності. У всіх чотирьох товарах доступні 12 мов. Сервер підтвердив налаштований код рецензента та два зареєстровані пристрої. В інструкції Apple описано вибір пристрою під час входу.

Apple displayed six items ready for submission including build 88 and all four subscriptions. Twelve previews were attached. Eleven locales have new screenshots. Ukrainian retains the six previous screenshots pending the owner's decision. Each product has twelve localizations. The review account has its configured code and two devices; review notes describe the device-selection flow.

Apple підтвердила «6 Items Submitted» та «1.0 Waiting for Review». Збірка 88, ручний випуск, чотири передплати та їхня група. Перечитано новий вступ усіх 12 описів. Замінено шість українських знімків у порядку 01–06 та перевірено українське відео.

Apple confirmed six items submitted and version 1.0 waiting for review. Build 88 remains on manual release. All twelve revised description openings were verified. The Ukrainian preview and six replacement screenshots were confirmed in the store editor.
