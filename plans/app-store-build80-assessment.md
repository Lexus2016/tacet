# Модерація App Store: збірка 80 / App Store review: build80

Дата / Date: 2026-11-29.

Рекомендація: доцільно подати новий виправлений пакет після його приймання Apple та перевірки входу рецензента. Схвалення можна отримати з ручним випуском, щоб окремо обрати момент появи в магазині. Успішне завантаження TestFlight саме по собі не подає застосунок на модерацію App Store.

Recommendation: submit the corrected package after Apple accepts it and reviewer sign-in is verified. Keep manual release so approval and public availability remain separate. A successful TestFlight upload does not itself submit an App Store version for review.

## Перевірено зараз / Checked now

- Підписані тести iOS для виправлення підказок успішні. Пакет79 експортований, але Apple відхилила мовні ідентифікатори; у80 вони виправляються. Apple прийняла завантаження80 (`Upload succeeded`) і підтвердила оброблення; його завершення ще не перевірене. Signed iOS suggestion tests passed. Package79 exported but Apple's validation rejected nested language identifiers;80 corrects them; Apple accepted its upload and confirmed processing, with processing completion unverified.
- У коді є згода на сторонню хмарну обробку, відкликання згоди, посилання на політику приватності та видалення акаунта. Політика описує локальну роботу клавіатури й умови зберігання постачальниками, включно з можливими30днями Groq. Ця перевірка коду не доводить фактичну роботу входу чи видалення в бойовому середовищі. Source contains third-party processing consent/withdrawal, privacy link and account deletion. The policy distinguishes local typing and provider retention, including possible30-day Groq logging. Static inspection does not verify production sign-in/deletion.

## Попередній запис, не поточна перевірка / Historical record, not live verification

За записом від27.11 картку1.0 підготували зі збіркою67, ручним випуском, українськими знімками, даними приватності та доступом рецензента. Чи вона вже подана, які дані зараз збережені, чи чинний доступ рецензента й статус європейських торгових відомостей — у цьому сеансі не підтверджено. Доступ засобом керування браузером до App Store Connect заборонений правилом середовища; його не обходили.

A Nov27 record says version1.0 was prepared with build67, manual release, Ukrainian screenshots, privacy declarations and reviewer access. Current submission state, saved metadata, reviewer credentials validity and EU trader status are unverified in this session. Computer-use access to App Store Connect was prohibited by environment URL policy; no bypass was used.

## Конкретний шлях / Concrete path

1. Після завершення оброблення80 в Apple вибрати саме **1.0 (80)** у картці потрібної версії; попередню67 не лишати випадково. Якщо1.0 вже подана або випущена, спочатку звірити її стан, а не подавати повторно. After Apple processes80, select **1.0 (80)** for the appropriate app version, replacing67 if still selected. If1.0 is already submitted/released, inspect that state before changing anything.
2. Перевірити незастарілі зображення клавіатури, дані приватності й чинний тестовий вхід. Рецензент має пройти вхід без особистої поштової скриньки власника та перевірити диктування/клавіатуру. Verify current keyboard screenshots, privacy data and a working non-expiring reviewer sign-in that requires no access to the owner's mailbox.
3. Залишити ручний випуск. Після перевірки картки скористатися `Add for Review`, потім `Submit for Review`; підтвердженням подання є `Waiting for Review` або `In Review`. Retain manual release. After inspecting metadata, use `Add for Review`, then `Submit for Review`; confirm `Waiting for Review` or `In Review`.

У цьому сеансі подання App Store **не виконане** й поточний стан картки **не перевірений**. Автоматично ставити позначку «готово до модерації» за результатами лише тестів клавіатури було б неправильно.

App Store submission **has not been performed**, and the live listing **has not been verified**. Keyboard test results alone cannot establish complete review readiness.

Офіційні вимоги / Official requirements: [вибір збірки / choose build](https://developer.apple.com/help/app-store-connect/manage-builds/choose-a-build-to-submit), [дані рецензента / review information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information), [ручний випуск / manual release](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option).
