# Окремі мовні клавіатури / Separate language keyboards

Дата / Date: 2026-11-29. Версія перевірки / Verification build: **1.0 (74)**.

## Поведінка / Behavior

Один застосунок містить 12 окремих клавіатур: EN, UK, DE, ES, FR, IT, PL, PT, RU, CS, ZH-піньїнь та HI. Кожна має фіксовану мову, відповідні підказки й параметр мови диктування. Мови додає користувач у налаштуваннях iOS; натискання глобуса переходить до наступної, утримання відкриває стандартний список. Внутрішній перемикач вилучено. Старий ідентифікатор збережено для англійської, тому після оновлення інші мови потрібно додати окремо.

One app embeds 12 fixed-language keyboards. Each has its own layout, vocabulary and dictation-language hint. Users enable languages in iOS Settings, tap the system globe for next keyboard, or hold it for the native list. The internal picker is removed. The existing bundle ID is retained for English; other languages must be added separately after updating.

На прохання користувача пробіл не має постійного напису. Після фактичної появи клавіатури він показує назву мови 1 секунду, згасає 0,25 секунди й залишається порожнім. Напис не перехоплює дотики. Озвучення пробілу та мови для доступності збережено; перебудова клавіш не перезапускає відлік.

The spacebar has no permanent title. After viewDidAppear it shows the language for 1 second, fades over 0.25 seconds and stays blank. The label cannot intercept touches. Accessibility keeps Space and its language value; rebuilding keys does not restart the deadline.

Інструкції налаштування оновлено: замість внутрішніх перемикачів — перехід до налаштувань iPhone та перелік доступних мов. Навчальне завдання підбирається для фактично доданої мови, якщо iOS надає список. Для піньїню окремо пропонується набрати nihao та вибрати你好. Спостереження AppleKeyboards використовується лише як допомога для навчання, а не для керування клавіатурою; за відсутності списку залишається попередній запасний вибір.

Setup now explains system installation instead of in-app switches. The tour uses an observed enabled language when available, including a Pinyin-specific exercise. AppleKeyboards observation is advisory only, not the input engine or a public enabled-list API guarantee; unavailable observation retains the legacy fallback.

## Комплект і перевірки / Packaging and checks

У зібраному застосунку перевірено 12 розширень,11 алфавітних пакетів рівно по одному та одну базу піньїню. Ліцензії зберігаються один раз у застосунку. Власні слова й навчання використовують попереднє спільне захищене сховище; нових груп доступу не додано. Українська, російська й гінді правильно мають IsASCIICapable=false; латинські та піньїнь — true. Назви містять лише мову, бо iOS сама додає назву застосунку; у системі видно «Українська — Tacet».

Built app inspection verifies 12 extensions, each of 11 alphabetic packs exactly once and one Pinyin database. Licenses live once in the app. Existing shared Keychain vocabulary/learning remains; no new access groups. IsASCIICapable is false for UK/RU/HI and true for Latin/Pinyin. Display names contain only the language because iOS appends the app name.

Повний підписаний набір iOS:65 перевірок,62 успішні,3 пропущені,0 помилок; повторено на остаточній 74. Нові перевірки охоплюють унікальні ідентифікатори, фіксовану мову, точне розпізнавання системних записів, ресурси кожного розширення та завершення навчального набору для кожної з 12 мов. Огляд коду й окремий огляд таймера пробілу — без підтверджених невиправлених проблем. Зовнішня консультація іншого постачальника не дала придатної відповіді; вона не зараховується як успішна перевірка.

Full signed iOS suite:65 tests,62 passed,3 skipped,0 failures, rerun on final 74. New cases cover identities, fixed language, exact system-list matching, per-extension resources and each of 12 tour exercises. Source review and narrow spacebar lifecycle review found no unresolved confirmed issues. Different-provider consultation did not yield a usable review and is not counted as a pass.

Повторити перевірку готового комплекту / Recheck built package:

```sh
python 3 scripts/keyboard-system-check.py /path/to/Tacet.app
```

## Швидкість / Performance

Після розподілу баз за розширеннями повний рушій з 2000 системних,256 ручних,по 256 вивченихслів та 128 контекстів EN/UK перевірено 2080 запитами. На Mac: медіана 0,302 мс,95%до 1,303 мс,максимум 1,593 мс; оброблення вибору 4,016 мс,наступний пошук 0,193 мс. Усі 104 різні відповіді збіглися з попередньою версією. Окремий комплект без баз у корені, лише в розширеннях, теж дав ідентичні відповіді. Це не затримка натискання на фізичному iPhone.

Full actor after resource separation:2080 queries with 2000 supplementary/256 manual/256 learnedwords/128 contexts per EN/UK. Mac median 0.302 ms,p 951.303 ms,max 1.593 ms; selectionCPU4.016 ms,nextmatch 0.193 ms. All 104 distinct responses match the previous final version, including a nested-resource-only host. These numbers exclude real Keychain/UI and are not physical iPhone touch latency.

## Системний інтерфейс / System UI

Через справжні налаштування імітатора додано українську та китайську. Список містив окремі English — Tacet, Українська — Tacet, 简体中文 · 拼音 — Tacet. Штатне меню глобуса показало ці записи; натискання перевело EN → UK → EN. Українська клавіатура виправила «Приввіт» на «Привіт » зі збереженням одного пробілу. На 74 у відео перевірено назву English на пробілі: повна видимість 1,000 с, згасання приблизно 0,233 с за кадрами 30 кадрів/с, потім порожня клавіша. Встановлений час анімації 0,25 с; похибка відео близько одного кадру. Після згасання клавіша вставила пробіл. Перевірено український екран інструкцій. Початкові п’ять клавіатур імітатора відновлено та звірено, тимчасовий застосунок видалено.

Real simulator Settings added UK/ZH and displayed distinct language entries. Native globe listed them and tapped EN → UK → EN. Actual UK extension corrected Приввіт → Привіт followed by one space. Build 74 video shows English fully visible for 1.000 s, fading for approximately 0.233 s at 30 fps, then a blank spacebar; configured fade 0.25 s, about one-frame video uncertainty. The blank key inserted a space. Ukrainian setup guide was visually checked. Original five simulator keyboards restored/compared and temporary host removed.

Точну затримку системного переходу або фізичного натискання на iPhone не виміряно. Інструментальні межі EN→UK≤1,757 с та UK→EN≤0,953 с включають понад пів секунди самої команди натискання та зчитування екрана; це не показники швидкості продукту. Обидва процеси вже існували; холодний системний запуск не підтверджено. Встановлення на iPhone не є доказом його фізичного відчуття.

Precise native-switch or iPhone touch latency remains unmeasured. Automation-inclusive bounds≤1.757 s/≤0.953 s include command/dump overhead and are not product latency figures. Both processes already existed; cold native launch is not established. Installation is not proof of physical touch feel.

Оцінка в межах перевіреного: функціональність 9/10, підтримуваність 8/10, зручність 9/10, швидкість локального рушія 9/10. Це інженерна оцінка, не дослідження користувачів на фізичному телефоні.

Engineering assessment within verified scope: functionality 9/10, maintainability 8/10, observed UX9/10, local actor speed 9/10; not a real-device user study.

## Джерела / Sources

- https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard
- https://developer.apple.com/documentation/uikit/uiinputviewcontroller/handleinputmodelist(from:with:)
- https://developer.apple.com/library/archive/documentation/General/Reference/InfoPlistKeyReference/Articles/AppExtensionKeys.html

Докази / Evidence: [evidence/keyboard-system-languages](evidence/keyboard-system-languages).

## Встановлення / Installation

Підписані застосунок і всі 12 розширень 1.0(74)перевірено та встановлено локально на підключенийiPhone 15 Pro. Незалежне читання встановлених застосунків підтвердило 74. Публічний випуск і зміна списку клавіатур фізичного телефона не виконувалися.

Signed app and all 12 extensions 1.0(74)verified and locally installed on the paired iPhone 15 Pro. Installed-app metadata independently confirms 74. No public release or physical-device enabled-keyboard-list changes performed.

## Перед збереженням змін / Pre-commit verification

Повторний прогін 2026-11-29:100 тестівmacOSуспішні;65 перевірокiOS,62 успішні,3 пропущені,0 помилок. Формувач:8 успішнихперевірок,11 пакетіві 80000 записівпіньїнюзвірено. Перевіркасекретівуспішна;діагностичнікопіїнепублікуютьідентифікаторителефонів. Номер 74 теперзафіксовановios/project.yml. Оригінальнеліцензійнетекстуваннязбереженопобайтово;винятокперевіркипробілівобмеженийLICENSES/. Чеснасукупнаоцінказаперевіренимисценаріями 9/10:для 10/10 бракуєфізичнихвимірів,зазначенихвище.

Rerun 2026-11-29:100 macOStests passed;65 iOStests,62 passed/3 skipped/0 failures. Builder 8 tests pass,11 packs and 80000Pinyinrecords verified. Secret scan passes; diagnostic copies omit device identifiers. Build 74 is recorded inios/project.yml. Upstream license bytes are preserved; whitespace exemption is limited toLICENSES/. Overall verified-scope assessment 9/10;10/10 needs the physical measurements described above.
