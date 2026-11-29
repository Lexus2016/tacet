# Current premium review package / Поточний комплект для перегляду

Current delivery: 12 localized 30-second films with licensed music and on-screen instructions; 11 include narration and full SRT (all except Chinese). Ten new voices cost 253 credits, balance 1140 → 887; prior English 25, total 278. All 592 words preserved. Current evidence: `promo-v2/finish/REVIEW.md`, `promo-v2/evidence/finished/final-validation.json`, `promo-v2/evidence/narration-spend.json`. No Apple upload. Joint listening/iPhone review and Chinese narration remain open.

Поточний комплект: 12 роликів із музикою й місцевими написами; 11 із диктором та повними субтитрами. Китайський поки без диктора. Десять нових голосів коштували 253 кредити, баланс 1140 → 887; разом із попереднім англійським — 278. Усі 592 слова збережено. Перед завантаженням до Apple — наш спільний перегляд і прослуховування на iPhone. Нові 30-секундні рекламні приклади відрізняються від окремих 18-секундних записів справжніх дій для Apple.

## Current internal assessment / Поточна внутрішня оцінка

Asset functionality 9/10 (Chinese narration missing); script maintainability 9/10 (one reproducible pipeline and exact receipts); usability 8/10 (readable reviewed frames, but human listening and phone comprehension unverified); shipping-code performance 10/10 for this change scope (no app code modified). These assess coverage and implementation, not subjective film quality, conversion or public-release readiness. No criterion below 8; final owner review is still required.

Повнота матеріалів 9/10: китайського диктора немає. Зрозумілість і підтримка сценаріїв 9/10: один відтворюваний шлях і точні результати. Зручність 8/10: кадри читабельні, але людське прослуховування й розуміння на телефоні ще не перевірені. Вплив цієї зміни на швидкість продукту 10/10: код застосунку не змінено. Це оцінка обсягу й виконання, а не доказ якості сприйняття чи готовності до публічного випуску.

## Earlier preparation record / Попередній перебіг підготовки

Internal ratings:visual coverage9/10,maintainability9/10,readability9/10,product performance10/10. Full narrated12-language/public-store readiness remains unverified; not rated10/10. These are internal judgments,not audience or conversion evidence.

Внутрішня оцінка:повнота зображення9/10,підтримка9/10,читабельність9/10,вплив на швидкість продукту10/10. Повну озвучку12мовами й готовність публічного випуску не підтверджено; оцінку10/10дляцього не ставимо.

## Previous checks / Попередні перевірки

# Quality evidence / Підтвердження якості

## Local package / Місцевий комплект

- Functionality:10/10 against asset delivery criteria —12 locales,60 fields,144 screenshots,4 original videos plus12 revised silent visual drafts. Counts, exact exported copy, original hashes, dimensions, codecs and text fit verified by `scripts/store-validate.py` and the renderer.
- Maintainability:9/10 — one editable copy source, reproducible scripts, original captures and clear manifests. Native recapture still depends on the documented Xcode/simulator/mobilecli environment, rather than a one-command clean-machine setup.
- User experience:9/10 — all 12locale sheets opened; EN/UK plus Hindi/Chinese full-size critical examples inspected. Video headings corrected after visual review; fresh reviewer found no P0/P1. Translations have agent review, not native-speaker certification. The revised promo explains voice typing, edits and chosen translation with labelled illustrative examples; it does not claim live recognition footage.
- Performance:10/10 for this change's product impact — no shipping app or keyboard source changed; marketing is outside app targets.18 s and30s H.264 videos remain small; rendering/screenshot tooling does not run during typing. This is not a new physical-device latency measurement.

- Повнота комплекту:10/10 за вимірюваними критеріями —12 мов,60 полів,144 знімки,4 початкові ролики й12нових візуальних чернеток; кількості, суми, розміри, формат і вміщення тексту перевірені.
- Підтримуваність:9/10 — одне джерело текстів, сценарії відтворення й походження; для повторного нативного знімання ще потрібне описане середовище Xcodeта симулятора.
- Зручність матеріалів:9/10 — усі мовні аркуші переглянуто, критичні приклади повністю відкрито; накладання у відео виправлено. Переклади не мають окремого засвідчення носіями мов, а живе диктування в ролику не демонструється.
- Вплив на швидкість продукту:10/10 — код застосунку й клавіатури не змінювався, матеріали поза складанням. Це не нове вимірювання затримки на фізичному пристрої.

## Public release / Публічний випуск

Not10/10 and not claimed ready to submit: actual saved Apple metadata,84 availability/selection, initial subscription attachment, an actual Sandbox purchase with server entitlement and a fresh reviewer login remain unverified. See HANDOFF.md for exact steps. An accepted upload is not an App Review submission. Technical local checks cannot replace those proofs.

Не10/10 для публічного випуску: не підтверджено збережені поля Apple, вибір84, приєднання перших підписок, справжню тестову покупку з правами на сервері та свіжий вхід рецензента. Точні кроки в HANDOFF.md. Прийняте завантаження не дорівнює поданню на модерацію; місцеві перевірки не замінюють цих доказів.

## Inspection record / Запис перегляду

Full locale sheets: en,uk,de,es,fr,it,pl,pt,ru,cs,hi,zh. Full-size examples: EN voice/languages; UK edit/words; Hindi voice; Chinese Pinyin words. Original examples additionally inspected for UK/German/English. Both video beat/phone sheets and all four seams opened. English social and Ukrainian App Store final MP4 frames decoded and viewed. HyperFrames check reports in evidence have zero errors and one deliberate silent-film warning per locale.

Переглянуто аркуші всіх12мов, повнорозмірні приклади EN/UK/HI/ZH, оригінали та обидва мовні відеомонтажі. Переходи відкрито окремо. Кадри кінцевих файлів перевірено після декодування. Звіти з нульовими помилками збережено; відсутність звуку навмисна.

## Revised12-language promo / Оновлена реклама12мовами

The original tutorial failed the owner’s benefit test despite passing technical checks. Revised30s films explain voice typing in the first5s, then cleaning one thought, selected-text voice editing and explicitly chosen translation. All12 have native localized examples and commands. Zero lint/runtime/layout/contrast errors in all12 reports. Fresh visual reviewer opened EN/UK/HI/ZH phone/beat/all seam sheets and found noP0/P1. Root opened all12phone sheets and all12updated screenshot grids, full-size Hindi/Chinese critical examples. Final video hashes, decoded frames and gallery checks live under promo-v2/evidence. Audio remains absent pending priced consent. Native-speaker certification and end-user comprehension tests are not claimed.

Current scope ratings: functional visual coverage9/10; maintainability9/10; usability8/10 (silent first speech example and no audience study); product performance10/10 (no app code change). These are internal assessments, not proof of conversion uplift or launch readiness. Audio is an explicit unfinished optional stage; do not call these finished narrated films.

Початковий навчальний ролик не пояснював користі. Нові30с сюжети за5с пояснюють голосовий набір, далі показують оформлення думки, голосове редагування й переклад за вибором.12мов мають місцеві приклади й команди. Технічних помилок немає. Незалежний перегляд чотирьох мов не виявив суттєвих проблем, кореневий агент відкрив усі12телефонних аркушів та12аркушів зображень. Контрольні суми й декодовані кадри — у promo-v2/evidence. Озвучення потребує згоди; перевірку носіями мов і дослідження розуміння аудиторією не заявляємо.

Оцінка поточного обсягу: повнота зображення9/10, підтримка9/10, зручність8/10 (немає звуку й дослідження аудиторії), вплив на швидкість продукту10/10 (код не змінено). Це внутрішня оцінка, а не доказ зростання встановлень чи готовності публічного випуску.

Extended independent visual pass: reviewer opened all48additional sheets for DE/ES/FR/IT/PL/PT/RU/CS (phone, beats, all4seams per language). NoP0/P1 found; headings/examples fit, edit commands match changes, all8translation requests lead to English. Across both passes all12locales now have independent source-sheet visual review. This does not certify naturalness by native speakers.

Додатковий незалежний огляд охопив48аркушів решти8мов: телефон, сцени й усі4переходи. Суттєвих проблем не знайдено. Обидва огляди разом охоплюють усі12мов; перевірку природності носіями мов не заявляємо.
