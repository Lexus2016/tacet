# Подання Tacet 1.0 (85) · Current submission

Поточний комплект та порядок подання викладено у [звіті для збірки 85](../../plans/app-store-audit85.md). Для Apple використовуйте [галерею](index.html), п’ять полів із кожної папки [metadata](metadata/), [знімки](screenshots/), англійські [інструкції рецензенту](review-notes-en.txt) і 12 озвучених [роликів для завантаження](upload/). Попередні 11 озвучених рекламних оригіналів збережено, для китайського додано мандаринську начитку. [Перевірка обох комплектів](preview85/REVIEW.md). Матеріали нижче описують попередні етапи 84.

Use the [build 85 release audit](../../plans/app-store-audit85.md) for the current binary, upload files, URLs and submission checks. All twelve locales have narrated App Store previews. The advertising set retains eleven original narrated masters and adds a Mandarin track. The chronology below concerns build 84.

---

# 2026-11-29 · Historical delivery / Попередній комплект

Current delivery: 12 localized 30-second films with licensed music and on-screen instructions; 11 include narration and full SRT (all except Chinese). Ten new voices cost 253 credits, balance 1140 → 887; prior English 25, total 278. All 592 words preserved. Current evidence: `promo-v2/finish/REVIEW.md`, `promo-v2/evidence/finished/final-validation.json`, `promo-v2/evidence/narration-spend.json`. No Apple upload. Joint listening/iPhone review and Chinese narration remain open.

Поточний комплект: 12 роликів із музикою й місцевими написами; 11 із диктором та повними субтитрами. Китайський поки без диктора. Десять нових голосів коштували 253 кредити, баланс 1140 → 887; разом із попереднім англійським — 278. Усі 592 слова збережено. Перед завантаженням до Apple — наш спільний перегляд і прослуховування на iPhone. Нові 30-секундні рекламні приклади відрізняються від окремих 18-секундних записів справжніх дій для Apple.

## Earlier preparation record / Попередній перебіг підготовки

Reproduce sound / Відтворення звуку:

```sh
python3 scripts/store-promo-finish.py en
# Check, snapshot and render / Перевірити,переглянути й скласти:
# /tmp/tacet-premium-en -> promo-v2/renders/tacet-en-timed.mp4
python3 scripts/store-promo-master.py
python3 scripts/store-finished-validate.py
node scripts/store-gallery.mjs
node scripts/store-gallery-validate.mjs
```

The next section records the original package and Apple checklist; the current final filenames above supersede its silent-promo state. / Далі початковий комплект і порядок дійApple; наведені вище кінцеві файли замінюють стан німих рекламних чернеток.

# Tacet84 store package / Матеріали магазину Tacet84

## Ready locally / Готове місцево

Open `index.html` for the full gallery. `locales.json` is the single editable source for copy. `metadata/<locale>/` contains five paste-ready fields. `screenshots/<locale>/<size>/` contains six numbered images in each of1320×2868 and1206×2622. Use one size consistently within each corresponding Apple device slot. Screenshots are fictional examples with the actual84keyboard; they do not measure speech accuracy.

Відкрийте `index.html`: усі знімки й описи в одній галереї. Єдине редаговане джерело текстів — `locales.json`. У `metadata/<locale>/` п’ять готових полів, у `screenshots/<locale>/<size>/` — шість пронумерованих знімків кожного розміру. Для відповідної категорії пристрою в Apple обирайте однаковий розмір. Приклади вигадані, інтерфейс справжній; знімки не вимірюють точності розпізнавання.

Short videos: `video/renders/tacet-en-app-store.mp4` and `tacet-uk-app-store.mp4`,18 seconds,886×1920,30 fps,H.264. `*-social.mp4` are1080×1920. They show actual spelling correction and language switching; no synthetic voice result. Silent by design for muted autoplay. Editable HyperFrames source, source recordings, action manifests and review are under `video/`.

Короткі ролики: англійський і український,18 с,886×1920,30 кадрів/с; варіанти для поширення —1080×1920. Справжнє виправлення й перемикання мови, без підставлених голосових відповідей. Без звуку для автоматичного відтворення. Джерела, записи дій і перевірки — у `video/`.

## Apply in Apple / Застосувати в Apple

1. Verify84has finished processing and is selectable. Preserve the existing80submission until the replacement is ready; do not cancel it merely because an upload succeeded. Keep manual release.
2. Add English (U.S.) and the desired supported localizations. Paste the five fields from each corresponding `metadata` folder. Upload01–06 screenshots in order into the matching device-size slot. Upload the matching EN/UK App Preview. All12 locales also have a separate30s illustrative promotional explainer under promo-v2/renders. Those are sound promotional explainers and must NOT be uploaded as App Preview without an Apple-format/editorial compliance pass. Keep the real-interaction EN/UK previews distinct.
3. Set support URL `https://lexus2016.github.io/tacet/support.html`, marketing URL `https://lexus2016.github.io/tacet/`, privacy URL `https://lexus2016.github.io/tacet/privacy.html`. Terms/Privacy public pages are English. Do not change public URLs just to localize screenshots.
4. Select English (U.S.) as Primary Language when Apple permits it. Apple's guidance may require that localization and matching-size screenshots to have been approved first. If blocked for that reason, submit the English localization first and change Primary Language after approval. Do not claim it changed until saved and re-read.
5. Verify actual Sandbox purchase, server-confirmed plan/quota and Restore Purchases on the installed84. Confirm no-active-subscription messaging when appropriate. Check all four initial subscription products are attached to this first version if not yet approved. Product visibility alone does not verify a purchase.
6. Verify fresh reviewer sign-in using the secured existing account, with available device slots and functioning tour skip. Enter credentials only in Apple's dedicated fields. Paste `marketing/app-store84/review-notes-en.txt` (from this package root: `review-notes-en.txt`) into the review notes, select84and verify attached subscriptions. The containing-app microphone activation is disclosed; Apple approval remains Apple's decision.
7. Re-read saved English fields, image/video processing status, selected84, subscriptions, reviewer fields and manual release. Save a confirmation receipt before submitting. If80must be withdrawn to edit, do so only now with 84and all checks ready. Submit, then verify Waiting for Review/In Review for84; upload/processing/TestFlight are separate statuses.

1. Переконатися, що84оброблено й можна вибрати. Зберігати подання80до готовності заміни. Залишити ручний випуск.
2. Додати English (U.S.) та потрібні мови, вставити відповідні поля, завантажити знімки01–06 у потрібний розмір. Справжні відеозаписи для Apple є англійською й українською. Нові рекламні30с ролики є всіма12мовами в promo-v2/renders; вони зі звуком і містять позначені ілюстративні приклади. Їх не завантажувати як відео Apple без окремої перевірки формату й правил.
3. Вставити наведені адреси підтримки, сторінки й приватності. Правові сторінки англійською.
4. Основна мова — English (U.S.). Якщо Apple вимагає спочатку схвалити англійські матеріали, пройти цей крок і змінити основну мову після схвалення. Перечитати збережене значення.
5. На84перевірити справжню тестову покупку, підтвердження тарифу й хвилин сервером та відновлення. Перевірити приєднання чотирьох перших підписок до версії. Видимі ціни ще не доводять успішну покупку.
6. Перевірити свіжий вхід рецензента й вільні місця для його пристрою. Пароль вводити лише у спеціальних полях Apple. Вставити англійські примітки, вибрати84та підписки. Запуск власного застосунку описаний чесно; рішення про схвалення приймає Apple.
7. Перечитати збережені поля, стан зображень і роликів, номер збірки, підписки й ручний випуск. Тільки після готовності заміни відкликати80за необхідності. Після подання перевірити статус модерації саме84й зберегти підтвердження.

## Current boundary / Поточна межа

The last repository receipt confirms Apple accepted84for processing, not TestFlight availability or App Review submission. This task prepares local store assets; it does not confirm fields were changed in App Store Connect. The browser tool previously prohibited access to that administration page. No retry or workaround through another browser, automation, cookies or session extraction is authorized by this package. Apply via an officially supported authorized channel or the owner's final manual step. No pending80review is cancelled here.

Остання квитанція підтверджує прийняття84на обробку, а не готовність TestFlightчи подання на модерацію. Поля Apple в цій роботі не вважаються зміненими. Браузерний інструмент раніше заборонив доступ до адмінки; обходів іншим браузером чи автоматизацією немає. Готові матеріали застосовуються дозволеним офіційним каналом або останнім ручним кроком власника. Подання80не скасоване.

## Reproduce / Відтворити

From repository root / Із кореня репозиторію:

```sh
python3 scripts/store-export-metadata.py
node scripts/store-render.mjs
node scripts/store-gallery.mjs
python3 scripts/store-video-build.py en
```

In `video/`, use the installed HyperFrames skill launcher with CLI0.9.106 to check, snapshot and render. Generate Ukrainian sources with `python3 scripts/store-video-build.py uk` from the repo root, then check/snapshot/render again. Return the editable default to English afterward. Source movie normalization uses actual ranges0–4 s and6–20 s, concatenated and converted to30fps at886×1920. Add97px padding on each side for1080×1920 social files; no UI stretch. The `source-*.json` manifests describe native capture actions; `evidence/videos.json` records final dimensions, hashes and codec.

У `video/` використовувати засіб запуску навички HyperFrames із версією0.9.106. Для українського варіанта створити джерело командою вище з `uk`, перевірити й скласти. Після завершення повернути англійський варіант. Оригінальні ділянки0–4 с і6–20 с об’єднані, частота30кадрів/с. Для1080×1920 додано по97пікселів з боків без розтягування. Кінцеві розміри, контрольні суми й формат — в `evidence/videos.json`.

## References / Джерела

- https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications
- https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications
- https://developer.apple.com/app-store/review/guidelines/#accurate-metadata
- https://developer.apple.com/help/app-store-connect/manage-app-information/localize-app-information

## Revised localized promotion / Оновлена мовна реклама

promo-v2/copy.json and examples.json are the canonical12-language promo sources. One fictional thought becomes a polished message, voice-edit example and chosen translation. Each film1080×1920,30fps,30s; labeled illustrative, actual keyboard. Narration scripts prepared, current exports silent. No paid generation approved. Reproduce with scripts/store-promo-build.py, store-promo-batch.py check/snapshot/render, then store-promo-validate.py. Isolated temporary projects COPY assets: render intentionally blocks linked scripts outside project. Keep fonts and their licenses. Gallery places each locale's film beside its screenshots and description. See promo-v2/REVIEW.md and evidence/final-validation.json.

Єдині джерела нового сюжету — promo-v2/copy.json та examples.json.12роликів по30с показують оформлення думки, голосове редагування й переклад за вибором. Справжня клавіатура, ілюстративні результати; поточні файли без звуку. Тексти диктора готові, платної згоди ще немає. Сценарії відтворення й точна перевірка в scripts/store-promo-*. Галерея показує ролик, знімки й опис відповідною мовою. Нові матеріали не змінюють статусу модерації чи перевірки покупки.
