# Crisp keyboard feedback84 / Чіткий відгук клавіатури84

## Requirement / Вимога

The owner reports a heavy feeling and clarifies that the vibration feels long, not weak. A stronger but shorter click is acceptable.

Власник повідомляє про важке натискання й уточнює, що вібрація затягується. Сильніший, але коротший клац прийнятний.

## Plan and checks / План та перевірки

1. Inspect touch events and haptic lifecycle; check current UIKit documentation.
2. Try the system rigid profile at unchanged0.66 intensity; retain quieter0.25 deletion repeats and preparation. Keep typing, layout and prediction paths unchanged.
3. Build signed84, check the package, install and independently read its version.
4. Ask the owner to compare the tactile result on the iPhone before a wider TestFlight upload. Inspect diff and scan for secrets before committing/pushing.

1. Перевірити події дотиків, життєвий цикл та актуальну документацію UIKit.
2. Спробувати чіткий системний профіль rigid зі сталою силою0.66; лишити тихіші повтори видалення0.25 та підготовку. Набір, розміри й підказки не змінювати.
3. Скласти підписану84, перевірити пакет, установити та окремо прочитати номер.
4. Отримати оцінку власника на iPhone перед ширшим завантаженням у TestFlight. Оглянути зміни й перевірити секрети перед збереженням та відправленням.

## Findings / Знахідки

Normal keys already emit one pulse on touchDown, no release pulse. Suggestions, globe and dictation use one touchDown callback; deletion holds deliberately repeat with lower intensity. The recent intensity increases0.45→0.55→0.66 did not change the profile.

Звичайні клавіші вже дають один імпульс при дотику, без імпульсу при відпусканні. Підказки, глобус і мікрофон теж реагують один раз; утримання видалення навмисно повторює слабший відгук. Попередні збільшення0.45→0.55→0.66 не змінювали профілю.

Apple documents rigid as having low compression/elasticity. This is a sharper system-profile candidate, not a guaranteed millisecond reduction. UIKit exposes intensity and profile, not a duration parameter. Keep prepare() after impact to warm the next input, with no periodic preparation or new engine.

Apple описує rigid як профіль із малою стисливістю та пружністю. Це варіант чіткішого відгуку, а не гарантоване скорочення на певну кількість мілісекунд. UIKit дає силу й профіль, без параметра тривалості. Після імпульсу лишаємо prepare(), без періодичного підігрівання чи нового рушія.

Sources / Джерела:
- https://developer.apple.com/documentation/uikit/uiimpactfeedbackgenerator/feedbackstyle
- https://developer.apple.com/documentation/uikit/uiimpactfeedbackgenerator/impactoccurred(intensity:)
- https://developer.apple.com/documentation/uikit/uifeedbackgenerator/prepare()

| Before / Було | After candidate / Стало у варіанті |
| --- | --- |
| light system profile at0.66 / Профіль light із силою0.66 | rigid system profile at0.66 / Профіль rigid із силою0.66 |

## Completion / Готовність

Signed Release84 and package verification passed. Installation succeeded; an independent devicectl app list returned1.0/84. Physical tactile assessment remains pending. Independent agy advice accepted the minimal change as a physical A/B candidate, not a guaranteed duration fix; it warns about perceived strength and repeated-deletion feel. No exact physical pulse duration, touch latency or successful subjective fix is claimed yet. No new mirror test for a two-branch constant change; compilation and physical assessment are the relevant checks.

Підписане складання Release84 та перевірка пакета успішні. Установлення завершене; окремий список devicectl повернув1.0/84. Очікується оцінка відчуття. Незалежна порада agy визнала мінімальну зміну доречним варіантом для порівняння на телефоні, без гарантії тривалості; застерегла про силу й відчуття повторного видалення. Точної тривалості, затримки чи виправленого відчуття поки не заявляємо. Для зміни сталої у двох гілках не додаємо тест, що повторює код: потрібні складання й оцінка на пристрої.

[Independent advice / Незалежна порада](evidence/haptics84/peer-advice.md).

Evidence / Докази: [package](evidence/haptics84/package84.json), [signed artifact](evidence/haptics84/artifact84.json), [installation](evidence/haptics84/installed84.json), [source](evidence/haptics84/source84.json).

The owner was asked to switch away/back to Tacet and assess isolated taps, fast typing and hold-to-delete. No TestFlight upload84 has been initiated; retain83 there until physical feedback. No new typing loop, haptic timer, network or storage call was added to input handling. Source diff shows only profile/comments and build number.

Власникові надіслано перевірку: перемкнутися з Tacet і назад, спробувати окремі дотики, швидкий набір та утримання видалення. Завантаження84 у TestFlight не запускалося; до оцінки відчуття там лишається83. До набору не додано циклу, таймера вібрації, мережевого запиту чи читання сховища. Зміни коду містять лише профіль, пояснення та номер збірки.

Engineering assessment / Інженерна оцінка: functionality8/10 within compiled-event checks; code quality9/10; performance9/10 within unchanged input-path scope. Physical feel has no honest numeric score before owner feedback. No new full test run was needed for this isolated parameter change; the signed archive compiles all keyboard targets and the package checker verifies the result.

Оцінка в перевірених межах: функціональність8/10 за складанням і оглядом подій; якість коду9/10; швидкість9/10 у межах незміненого шляху введення. Фізичне відчуття не має чесної числової оцінки до відповіді власника. Повний повтор усіх тестів для зміни параметра не потрібен; підписаний архів складає всі мовні клавіатури, перевірка пакета звіряє результат.
