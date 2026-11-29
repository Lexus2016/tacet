# Виправлення попередніх слів / Revisiting misspelled words

Дата / Date: 2026-11-29. Збірка / Build: **1.0 (75)**.

Відтворена причина: доповнення займали обидва місця після початкового слова й приховували виправлення. Наприклад, для `workd` старий порядок давав `workday`, `workdays`, хоча словник знаходив `world`. При поверненні курсора до слова, виділенні або наявності наступного тексту тепер спершу показуються виправлення. Під час набору в кінці тексту продовження зберігають пріоритет. Ручні скорочення мають попередню перевагу.

Reproduced cause: completions occupied both alternatives and hid corrections. For `workd`, the old policy returned `workday` and `workdays`, despite finding `world`. Revisiting a word, selecting it or having trailing text now prioritizes corrections; end-of-document typing still prioritizes completions. Explicit replacements retain priority.

Легкий вібровідгук посилено з 0,45 до 0,55. Тип `.light` і підготовка генератора збережені; повторне видалення залишається тихішим. Розбір слова, захист від застарілої підказки й заміна тексту не змінювалися. Смуга підказок зберігає сталу висоту.

Light haptic intensity increased from 0.45 to 0.55. The `.light` style, preparation and quieter deletion repeats remain. Word parsing, stale-field guards, replacement behavior and reserved strip geometry are unchanged.

Перевірки / Checks:

- Повний підписаний набір iOS: 67 перевірок, 64 успішні, 3 пропущені, 0 помилок. Після додавання конкретного випадку `workd` повторено всі 10 перевірок словника; успішно. Full signed iOS suite: 67 tests, 64 passed, 3 skipped, zero failures. All 10 lexicon tests passed again after adding the specific `workd` regression.
- Кожне положення курсора для EN/UK, помилкова внутрішня літера, виділення, пробіл, кома, новий рядок, ручне скорочення та збережений порядок доповнень у кінці. Every caret position in EN/UK, interior substitution, selection, whitespace, comma, newline, explicit replacement and end-of-document completion priority.
- Шість фактичних замін через розширення в симуляторі: збережені наступні слова, пунктуація, новий рядок та емодзі. Український приклад: `Моя клпвіатура працює добре.` → `Моя клавіатура працює добре.`. Six actual simulator extension replacements preserved following words, punctuation, newline and emoji. See [simulator-corrections.json](evidence/keyboard-interior-corrections/simulator-corrections.json).
- 2080 запитів рушія на Mac: 95% до 1,179 мс, максимум 1,443 мс, без звернень до сховища на повторних пошуках. Це не вимір від пальця до символу на iPhone. 2080 actor queries on Mac: p95 1.179 ms, maximum 1.443 ms, zero warm storage calls; excludes physical iPhone touch-to-text latency. See [local-search-summary.json](evidence/keyboard-interior-corrections/local-search-summary.json).
- Підписаний комплект із 12 мовними розширеннями перевірено та встановлено на iPhone. Номер установленої версії окремо прочитано: 1.0 (75). Signed package with 12 extensions checked, installed on iPhone, and independently confirmed as 1.0 (75).
- Налаштування й навчання симулятора відновлено та звірено; тимчасову українську клавіатуру й тестовий застосунок прибрано. Simulator settings/learning restored and compared; temporary UK keyboard and QA host removed.

Огляд через `consult-peer` не виконано через місячний ліміт Claude; зовнішнього підтвердження не заявлено. Власний огляд змін і перевірки не виявили відкритих помилок. Інженерна оцінка в перевірених межах: функціональність 9/10, якість коду 9/10, зручність 8/10, швидкість 9/10. Силу вібрації рукою та фактичну затримку на фізичному iPhone не виміряно.

The `consult-peer` review was unavailable due to Claude's monthly limit; no external pass is claimed. Local diff review and tests found no unresolved defects. Engineering assessment within tested scope: functionality 9/10, maintainability 9/10, UX 8/10, performance 9/10. Physical haptic feel and physical touch latency remain unmeasured.

Локальні журнали / Local logs: `/tmp/tacet-interior-final75-tests.log`, `/tmp/tacet-interior-workd75-tests.log`, `/tmp/tacet-interior-device75.log`, `/tmp/tacet-interior-installed75.json`.
