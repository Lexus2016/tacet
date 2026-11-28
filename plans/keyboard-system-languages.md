# Окремі мовні клавіатури iOS / Separate iOS language keyboards

## Мета / Goal

Користувач додає потрібні мови Tacet у налаштуваннях iOS та перемикає їх стандартною кнопкою глобуса, без внутрішнього перемикача. Зберегти виправлення, диктування й швидкість попередньої версії 72.

Users add Tacet languages in iOS Settings and switch with the system globe without an internal language picker. Preserve build 72 correction, dictation and responsiveness.

## Критерії / Acceptance

- [x] 12 окремих клавіатур з правильною мовою й назвою. Twelve correctly named/language-tagged extensions.
- [x] Фіксована мова, стандартний список iOS, без внутрішнього перемикача. Fixed language and native switching only. Назва мови на пробілі видима 1 секунду після появи, плавно згасає, далі клавіша порожня. Space shows the language for 1 second after appearance, fades, then stays blank.
- [x] Кожен мовний пакет копіюється один раз; навчання й власні слова збережено. Each language pack copied once; learning/manual vocabulary preserved.
- [x] Налаштування й початкове навчання пояснюють системне додавання; старий запис працює як EN. Settings/tour explain system installation; existing entry becomes EN.
- [x] Підписані перевірки, справжнє системне перемикання імітатора та вимір швидкості. Signed tests, real simulator system switching and measured performance.
- [x] Локальна підписана збірка встановлена й номер перевірений окремо. Signed local build installed and metadata independently verified.

## План і ризики / Plan and risks

1. Шаблон цілі збірки та 12 мовних входів; тільки власні ресурси в кожному. Configure reusable XcodeGen templates and twelve targets with own resources only.
2. Мова з метаданих розширення; вилучити внутрішнє меню, зберегти системну кнопку. Read immutable extension language, remove internal picker, retain system input-mode API.
3. Замінити внутрішні перемикачі інструкцією iOS; початкове навчання використовує фактично додані мови, якщо їх можна визначити. Replace app toggles with system Settings guide; tour prefers observed installed languages.
4. Перевірити метадані, комплект ресурсів, мовні виправлення, диктування й повернення в поле; виміряти доступне перемикання та пошук. Validate packaging/resources/corrections/dictation bridge and measure available switching/lookup paths.
5. Локальна підписана збірка 74 та встановлення, без публічного випуску. Signed local build 74 installation; no public release.

Основні ризики: повторення 51 МБбаз у кожному розширенні, неправильне успадкування старої мови, дублювання меню, старе навчання вимагає недодану мову, окреме підписання 12 цілей, холодний запуск iOS. Перевіряти кожен зібраний комплект, не лише вихідний шаблон. Збережені налаштування й особисті дані не очищати. Додавання мов користувач підтверджує у системі; застосунок не вмикає клавіатури за нього.

Risks: copying 51MB into every extension, stale saved layout overriding fixed language, duplicate switching UI, tour requiring an uninstalled language, twelve signing profiles and cold iOS startup. Inspect every built bundle, not just templates. Preserve saved preferences/personal data. Users enable keyboards themselves in Settings.

Документація / Documentation: https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard ; https://developer.apple.com/documentation/uikit/uiinputviewcontroller/handleinputmodelist(from:with:)

## Результати / Results

Завершено, включно з односекундною назвою мови на пробілі; локальна 74 встановлена й перевірена. Докази та межі: [keyboard-system-languages-validation.md](keyboard-system-languages-validation.md).

Completed including the one-second spacebar language label; local 74 installed and independently verified. Evidence and limits: [keyboard-system-languages-validation.md](keyboard-system-languages-validation.md).
