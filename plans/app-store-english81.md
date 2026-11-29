# English App Store metadata / Англійська картка App Store

Owner requirement: English is the primary language. English is already the app's source/base language; App Store Connect metadata is separate. Do not claim the primary-language setting was changed until independently verified.

Вимога власника: основна мова — англійська. Базова мова коду вже англійська, але картка App Store налаштовується окремо. Не вважати поле Primary Language зміненим до окремої перевірки.

## Canonical copy84 / Актуальні тексти84

The canonical editable source is `marketing/app-store84/locales.json`. Use `metadata/en-US/` exported by `python3 scripts/store-export-metadata.py`, not historical81/83 copy. Preview all12 locales and screenshots in `marketing/app-store84/index.html`. Complete handoff: `marketing/app-store84/HANDOFF.md`.

Єдине актуальне джерело — `marketing/app-store84/locales.json`. Англійські поля готові в `metadata/en-US/`; експорт командою вище. Історичні тексти81/83 більше не використовувати. Галерея12 мов — `marketing/app-store84/index.html`, передавання — `HANDOFF.md`.

Support URL: https://lexus2016.github.io/tacet/support.html
Marketing URL: https://lexus2016.github.io/tacet/
Privacy URL: https://lexus2016.github.io/tacet/privacy.html

## Applying / Застосування

Add English (U.S.) localization in the version page and App Information, save the above metadata, and upload real English screenshots matching the Ukrainian screenshot sizes. After returning the version to an editable state, select English (U.S.) in App Information → Primary Language if Apple offers it. Apple's current guidance requires prior approval of the localization and screenshots before changing primary language; if blocked for that reason, submit English metadata/screenshots first and change primary language in a subsequent update. Preserve manual release.

Додати English (U.S.) у картці версії й App Information, зберегти ці поля та завантажити справжні англійські знімки такого самого розміру, як українські. У редагованому стані версії вибрати English (U.S.) в App Information → Primary Language, якщо Apple дозволяє. Чинна інструкція Apple вимагає попереднього схвалення локалізації та знімків; якщо саме це блокує зміну, спочатку подати англійські матеріали, а основну мову змінити в наступному оновленні. Ручний випуск зберегти.

Source / Джерело: https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information
