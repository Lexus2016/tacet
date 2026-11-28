# Мовні підказки клавіатури / Keyboard language intelligence

## Результат / Outcome

Покращити покриття мов, виправлення та доповнення без затримки набору й мережевих запитів. Зберегти захист полів і попередні виправлення входу, навчання та відгуку. Перевага над Apple потребує окремого порівняння на справжньому телефоні.

Improve multilingual coverage, correction and completion without keystroke network requests or typing latency. Preserve host-field safety and previous auth, onboarding and haptic fixes. Beating Apple requires a separate same-device comparison.

## Критерії / Acceptance

- [x] Відтворювані мовні пакети, числові частоти, походження, ліцензії та контрольні суми. Reproducible weighted language packs with provenance, licenses and checksums.
- [x] Швидкий обмежений пошук; виміряні затримка й пам’ять. Bounded indexed lookup with measured latency and memory.
- [x] Власні слова/виправлення, додатковий словник Apple, локальне навчання та очищення. Custom entries, Apple supplementary vocabulary, local selection learning and reset controls.
- [x] Перевірки мов, апострофів, діакритики, пошкоджених пакетів та актуальності поля. Tests for languages, apostrophes, accents, corrupt packs and current-field safety.
- [x] Перевірка справжньої клавіатури імітатора й установлення локальної підписаної версії. Actual simulator keyboard checks and verified local signed installation.

- [x] Повний особистий словник не гальмує набір; головний потік не викликає системний пошук для справного пакета. Full personal vocabulary stays responsive; no main-thread system spelling calls with a valid native pack.

## Обмеження / Constraints

Дані обираються за ліцензією конкретного пакета. Сирі дані ВЕСУМ із некомерційною умовою не імпортуються; можливий лише дозволений словник Hunspell. Усі бази мають власні повідомлення про авторство. Особистий словник не містить історії повідомлень; навчання відбувається на явному виборі підказки, його можна вимкнути й очистити. Публічний випуск не входить у цю роботу.

Use each package's actual license. Do not import noncommercial VESUM source data; use only its separately licensed Hunspell distribution. Retain attribution. Personal data contains selected vocabulary rather than message history; learning can be disabled and reset. Public distribution is outside this work.

## Побудова / Design

Заздалегідь підготовлене дерево символів зберігає слова й частоти у незмінному компактному файлі. Клавіатура відкриває лише активну мову. Доповнення знаходяться за префіксом і частотою; виправлення — обмеженим обходом дерева. Загальний словник, ручні доповнення, додаткові системні слова й особисте навчання залишаються окремими шарами.

A prebuilt immutable Unicode trie stores words and frequencies in a compact file. Only the active language is opened. Prefix completion uses frequency bounds; correction uses a bounded trie traversal. Bundled, manual, system supplementary and learned vocabulary remain separate layers.

## Перевірка / Verification

Реалізацію та локальні перевірки завершено; докази й межі наведені в [keyboard-dictionaries-validation.md](keyboard-dictionaries-validation.md). Відчуття натискань на фізичному iPhone й повне багатомовне голосове навчання потребують перевірки на телефоні.

Implementation and local checks are complete; evidence and limits are in [keyboard-dictionaries-validation.md](keyboard-dictionaries-validation.md). Physical iPhone touch feel and the full multilingual voice tour remain device checks.
