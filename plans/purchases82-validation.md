# Purchase screen82 / Екран покупок82

Date / Дата:2026-11-29. Source release82 / Виправлення82.

## Requirements and changes / Вимоги й зміни

| Before / Було | After / Стало |
| --- | --- |
| Allowance text cut off device count / Обрізана кількість пристроїв | Unlimited wrapping and ideal vertical height at the existing font size / Перенос без зменшення шрифту |
| Whole purchase UI in one Form row, mixing automatic actions and links / Усі кнопки й посилання в одному рядку | Separate native Form sections/rows and explicit secondary button style / Незалежні рядки й явний стиль кнопок |
| Long subscribe label could shrink or clip / Довгий напис кнопки | Centered multiline label and large touch area / Перенос і збільшена зона натискання |
| Restore result could be missed below the controls / Результат відновлення легко пропустити | Explicit result alert, including no active purchase and failure / Окреме видиме повідомлення |
| Legal links shared an HStack in the same interaction row / Правові посилання разом | Independent Terms and Privacy rows / Окремий рядок для кожного посилання |
| English below Ukrainian on legal pages / Англійська нижче української | English-only terms/privacy, same public URLs / Тільки англійська за тими самими адресами |

The Apple authentication prompt for explicit Restore is expected: [AppStore.sync](https://developer.apple.com/documentation/storekit/appstore/sync()). Opening a website during Restore is a separate UI bug. The previous combined Form row is consistent with container-dependent automatic button behavior; the fix removes that interaction ambiguity rather than changing StoreKit authentication.

Запит входу Apple при явному відновленні передбачений документацією. Відкриття сайту — окрема помилка натискання. Раніше весь екран був одним рядком Formз автоматичною поведінкою кнопок; тепер кожна дія має свій рядок. Вхід Appleне обходиться.

## Verification / Перевірка

- Full iOS suite:79 total,76 passed,3 skipped,0 failed. Повний набір iOS:79 загалом,76 успішних,3 пропущених,0 помилок.
- Two temporary QA tests passed and were removed before the release archive. Два тимчасові тести перегляду пройшли й прибрані до збирання архіву.
- Native simulator tap on the actual MobilePurchasesView Restore control produced the result alert. An injected SwiftUI OpenURL observer recorded zero opened links. This checks hit routing and visible feedback, not a successful Apple entitlement restoration. Натискання справжньої кнопки показало повідомлення про результат; спостерігач не зафіксував жодного відкритого посилання. Це перевірка натискань і повідомлення, а не успішного відновлення підписки Apple.
- Eight actual MobilePurchaseOption renders generated: EN/UK ×393pt normal or320pt accessibility1 ×month/year. Inspected normal/month and accessibility/year in both languages. Captured text and prices are QA inputs; these are not loaded StoreKit product/review screenshots. Вісім відображень компонента; переглянуто звичайний і збільшений шрифт двома мовами. Дані тестові, не видавати знімки за каталог Apple.
- English main content of each legal page matches its prior English section exactly; Ukrainian sections, language chooser and bilingual navigation labels removed. Англійський основний текст збережено дослівно; українські розділи й перемикач прибрано.
- Signed package82 passed12-language extension checks. Підписаний комплект82пройшов перевірку12мовних клавіатур.

Evidence / Докази: [checks](evidence/purchases82/checks.json), [interaction](evidence/purchases82/interaction.json), [package](evidence/purchases82/package82.json), [UK normal](evidence/purchases82/purchase82-uk-normal-month.png), [UK large](evidence/purchases82/purchase82-uk-large-year.png), [EN normal](evidence/purchases82/purchase82-en-normal-month.png), [EN large](evidence/purchases82/purchase82-en-large-year.png).

## Remaining release gates / Подальша перевірка

Real no-charge TestFlight purchase and Restore still required, followed by server entitlement/ledger confirmation. Build81 catalog loaded with prices on user’s iPhone; the user also reported website navigation during Restore. No successful paid entitlement is claimed from that report. Native physical82 confirmation remains separate from simulator proof. App Store primary-language setting and first product submission remain pending; queued80 is preserved. [Own-app activation question](keyboard-app-opening-review.md) is researched separately and does not silently restore the old launch implementation in82.

Ще потрібні справжня тестова покупка й відновлення в TestFlightта підтвердження тарифу на сервері. Каталог81з цінами користувач побачив на iPhone; успішної покупки це не підтверджує. Перевірка82на фізичному телефоні окрема. Основна англійська мова App Storeй подання перших продуктів ще не завершені; подання80збережене.

Apple accepted82 and began processing; internal TestFlight availability is not yet independently verified. Final82 archive installed on the iPhone and version reread. Appleприйняла82й почала обробку; доступність TestFlightще не перевірена. Остаточний архів82встановлено на iPhone, номер окремо прочитано. [Upload](evidence/purchases82/upload82.json), [installation](evidence/purchases82/installed82.json).
