# Mac campaign measurement restoration / Відновлення вимірювання кампаній Mac

Date / Дата: 2026-12-03.

Subsequent correction: the additional advertising card has been removed from Mac landing pages at the owner’s request. The original appearance banner, its text and behavior remain unchanged. Advertising controls remain on the privacy page; its first-banner acceptance does not grant undisclosed advertising permission. / Подальше виправлення: на вимогу власника додатковий рекламний блок прибрано зі сторінок Mac. Початковий банер оформлення, його текст і поведінка незмінні. Рекламний вибір залишається на сторінці приватності; прийняття початкового банера не надає непоясненого рекламного дозволу.


## Result / Результат

Independent optional advertising controls are available beside Mac downloads and on the privacy page in all 12 languages. The appearance banner HTML, copy and CSS remain unchanged on 91 entry pages. Downloads work without advertising consent. / Окремий добровільний дозвіл доступний біля завантаження Mac та на сторінці приватності всіма 12 мовами. Розмітка, текст і стилі банера оформлення незмінні на 91 сторінці. Завантаження працює без рекламної згоди.

A connection uses only an existing permitted browser visit, ignores connection URL campaign parameters and requires an actual successful server receipt. Tagless reconnects preserve existing campaigns. Revocations are individually queued until server confirmation; late events cannot reactivate a withdrawn visit. Regrant creates a new browser identifier. / Зв’язування використовує лише вже збережене дозволене відвідування, ігнорує рекламні параметри адреси зв’язування та вимагає підтвердження сервера. Повтор без міток зберігає кампанію. Відкликання зберігаються окремо до підтвердження сервера; запізнілі події не поновлюють відкликаний дозвіл. Новий дозвіл створює новий ідентифікатор браузера.

The preceding website release already corrected the Mac download links to 2.0.2; this restoration retains them. / Попереднє оновлення сайту вже виправило посилання на Mac 2.0.2; це виправлення їх зберігає.

## Verification / Перевірка

Run `node --test gateway/*.test.mjs site/*.test.mjs`: 108 passed, zero failed or skipped. The integrated browser-script/SQLite test uses synthetic data and mocked Meta, including original landing tags, consent, download, native installation registration, nonce connection, launch, registration, withdrawal and regrant. / Команда перевірки: 108 успішних тестів, без помилок і пропусків. Інтеграційний тест справжніх сценаріїв браузера з SQLite використовує вигадані дані та заміну Meta; перевіряє мітки переходу, дозвіл, завантаження, реєстрацію встановлення, зв’язування одноразовим кодом, запуск, реєстрацію, відкликання й повторний дозвіл.

The production gateway module was backed up and replaced without changing container configuration, authentication, payment configuration or schema. Exact SHA256: `8a604b8c273ecfc34f6efe17cfcb28344c8ce50684ae345d3104f02185e7135d`. Health, authentication and cross-origin checks passed. / Робочий модуль сервера збережено в резервній копії та замінено без змін конфігурації контейнера, входу, оплат або структури бази. Точна контрольна сума наведена вище. Перевірки працездатності, входу та дозволених джерел запитів успішні.

## Limits / Межі перевірки

No real advertising events, installations or payments were generated for testing. A physical clean Mac installation and real campaign attribution in Meta remain unverified. Browser visual inspection was unavailable because both native access and browser host failed; generated markup, language catalogs and responsive styles were inspected instead. / Реальні рекламні події, встановлення та оплати для перевірки не створювалися. Чисте встановлення на фізичний Mac та зв’язування реальної кампанії в Meta ще не підтверджені. Візуальна перевірка браузером недоступна через збій засобів доступу; перевірено згенеровану розмітку, переклади та адаптивні стилі.
