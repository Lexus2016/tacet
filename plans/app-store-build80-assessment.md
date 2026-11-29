# Модерація App Store: збірка 80 / App Store review: build 80

Дата / Date: 2026-11-29.

**Версію 1.0 (80) подано на модерацію App Store; статус Waiting for Review.** Подання виконане один раз 29.11.2026 о 14:43 Europe/Madrid. Apple показала `1 Item Submitted`; квитанцію та картку версії після подання перечитано окремо. Ручний випуск збережений: схвалення ще очікується, публічного випуску не виконано.

**Version 1.0 (80) submitted to App Store review; status Waiting for Review.** Submitted once on 2026-11-29 at 14:43 Europe/Madrid. Apple displayed `1 Item Submitted`; submission receipt and version page were separately reread. Manual release remains enabled: approval is pending and no public release was performed.

Квитанція / Receipt: [подання Apple / Apple submission](https://appstoreconnect.apple.com/apps/6839115501/distribution/reviewsubmissions/details/2f88a92a-8a8f-423a-8fda-d56b3cf04002). Ідентифікатор / ID: `2f88a92a-8a8f-423a-8fda-d56b3cf04002`. [Доказ без приватних значень / Sanitized evidence](evidence/keyboard-final-audit/appstore80.json).

## Перевірено / Verified

- Apple відхилила 79 через вкладені мовні ідентифікатори. У 80 виправлено 11 ідентифікаторів, англійський збережено. Завантаження 80 прийняте, оброблення завершене. Apple rejected 79's nested language identifiers; 80 corrects eleven IDs and retains English identity. Upload accepted and processing completed.
- На фізичному iPhone встановлено 1.0 (80), номер окремо прочитано. Підписані тести: 75 загалом, 72 успішні, 3 пропущені, 0 помилок. Physical iPhone installation 1.0 (80) independently reread. Signed tests: 75 total, 72 passed, 3 skipped, 0 failed. [Звіт / Audit](keyboard-final-audit.md).
- **Tacet Internal: 1.0 (80), Testing**. **Tacet Public Beta: 1.0 (80), Waiting for Review** після одного подання на перевірку зовнішнього тестування. Попередня 0.1.0 (29) збережена. Зовнішнє встановлення 80 очікує схвалення Apple. Internal 80 Testing; external 80 submitted once for Beta App Review and Waiting for Review; previous 29 preserved. External installation 80 awaits approval. [Доказ / Evidence](evidence/keyboard-final-audit/testflight80.json).
- У TestFlight збережені й перечитані посилання приватності, обов'язковість входу, актуальний опис та інструкції рецензента. Використано той самий наявний спеціальний обліковий запис, що й у картці App Store; приватні значення не включені до звіту. TestFlight privacy URL, sign-in requirement, current description and reviewer instructions saved and reloaded. Existing dedicated App Store reviewer credentials reused; no private values included in evidence.
- У картці App Store збережені 6 знімків, нові інструкції для 80, той самий обліковий запис і ручний випуск. Кандидата перечитано перед поданням; після подання знову підтверджені 80 та ручний випуск. App Store listing retains six screenshots, updated 80 instructions, unchanged reviewer account and manual release. Candidate reloaded before submission; build 80 and manual release reread afterward.

## Історія заміни / Replacement history

Коли користувач відкрив потрібну вкладку Safari, керування нею працювало. Попередній загальний висновок про неможливість браузерного доступу був надто широким і замінений поточною перевіркою; обхід обмежень не застосовувався.

Safari control worked after the user opened the intended tab. The earlier blanket browser-access prohibition conclusion was too broad and was superseded by the current successful check; no restriction bypass was used.

Початкова жива версія 1.0 зі збіркою 67 вже очікувала перевірки. Її залишили в черзі до готовності 80, потім скасували старе подання для заміни, зберегли 80 й оновлені інструкції та створили нове подання. Наявну сторонню чернетку не змінювали. Квитанція нового подання містить один елемент — App Version 1.0 (80).

The initial live version 1.0 with build 67 was already Waiting for Review. It stayed queued until 80 was ready, then its submission was canceled for replacement, 80 and updated instructions saved, and a new submission created. An existing unrelated draft was preserved. The new receipt contains one item: App Version 1.0 (80).

## Межі перевірки / Verification limits

Приймання подання Apple не означає схвалення. Фактичний вхід рецензента й видалення акаунта в бойовому середовищі в цьому кроці не перевірялися. У коді раніше перевірені згода на сторонню хмарну обробку, відкликання згоди, політика приватності й видалення акаунта; це окремий статичний доказ. Загальна інженерна оцінка клавіатури залишається 9/10 із мовними обмеженнями, описаними в основному звіті.

Apple submission acceptance is not approval. Production reviewer sign-in and account deletion were not exercised in this step. Source had previously been checked for third-party processing consent/withdrawal, privacy policy and account deletion; this remains separate static evidence. Overall keyboard engineering assessment remains 9/10, with language coverage limits documented in the main audit.

Офіційні вимоги / Official requirements: [вибір збірки / choose build](https://developer.apple.com/help/app-store-connect/manage-builds/choose-a-build-to-submit), [дані рецензента / review information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information), [ручний випуск / manual release](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option).
