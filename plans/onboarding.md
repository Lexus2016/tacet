# Обов’язковий онбординг Tacet / Mandatory Tacet onboarding

## Мета

Користувач, який дійшов до застосунку, вже знає всі його режими, бо кожен виконав власноруч. Кроки не можна пропустити: люди проскакують пояснення і потім не здогадуються, який функціонал мають.

## Рішення

- Онбординг обов’язковий, без кнопки «Пропустити».
- Доки користувач не увійшов в акаунт і не пройшов онбординг, застосунком користуватися не можна: спершу вхід за поштою, потім онбординг, і лише тоді основний екран та диктування.
- Виняток, погоджений власником: звичайний набір на клавіатурі iPhone працює і без входу, як вимагає Apple. До входу й онбордингу заблоковані голосові функції та обробка тексту: диктування, виправлення, переклад і правки.
- Диктування й обробка тексту під час онбордингу не рахуються у ліміти тарифу.
- Онбординг показує всі режими роботи, корисні користувачеві; перелік нижче складено за кодом і документацією, і він є контрольним списком.

## Режими, які має показати онбординг

Спільні для Mac і iPhone:

1. **Диктування.** Сказати фразу й отримати текст у полі.
2. **Автоматичне виправлення.** Той самий текст до і після: пунктуація, великі літери, обмовки.
3. **Диктування різними мовами.** Мова визначається для кожного диктування; показати дві фрази різними мовами поспіль.
4. **Переклад під час диктування.** Говорити однією мовою, отримати текст іншою (Mac: мова результату; iPhone: «Перекладати мовою клавіатури»).
5. **Голосова правка виділеного.** Виділити текст і сказати «Напиши коротше» або «Зроби тон дружнішим».
6. **Переклад виділеного.** Виділити текст і сказати «Переклади іспанською».

Лише Mac:

7. **Клавіша диктування.** Утримання правої ⌘; власна комбінація; режим «натиснути для початку й завершення».
8. **Вставлення.** Автоматичне вставлення в активне поле або копіювання в буфер, якщо його вимкнено.
9. **Історія.** Початковий і оброблений текст, прослуховування запису, повторне розпізнавання, текст, який не вдалося вставити.
10. **Індикатор і звуки.** Що показує індикатор запису, його теми й розташування, приглушення фонового звуку.

Лише iPhone:

11. **Увімкнення клавіатури.** Додати клавіатуру Tacet і дозволити повний доступ, із поясненням, навіщо.
12. **Сесія диктування.** Мікрофон на клавіатурі, 15-хвилинна сесія, повернення до свого поля, кнопка дії та команда Shortcuts.
13. **Клавіатура.** Мови й перемикання, утримання літери для варіантів, цифри й символи, підказки та виправлення слів, рух курсора утриманням пробілу, швидке видалення.

Поза онбордингом, за рішенням: режим на пристрої та «Тариф і використання». Їх користувач побачить під час роботи — у момент, коли вичерпається ліміт або зникне зв’язок.

## План

1. Звірити перелік із застосунком перед дизайном: кожен режим отримує власний крок, нічого не об’єднувати заради швидкості.
2. Кожен крок — це дія, а не текст для читання: онбординг показує, що зробити, і переходить далі лише після того, як користувач справді це зробив у вбудованому тренувальному полі.
3. Дозволи й налаштування (мікрофон, універсальний доступ на Mac, клавіатура й повний доступ на iPhone) вбудувати в ті кроки, де вони вперше потрібні.
4. Зробити на шлюзі окремий облік запитів онбордингу, які не списують ліміт. Звільнення має бути обмежене на боці сервера (кількість запитів і тривалість аудіо на акаунт), інакше це обхід тарифу.
5. Зберігати пройдені кроки, щоб перерваний онбординг продовжувався з місця зупинки. Основний екран відкривається лише після останнього кроку.
6. Нова можливість у наступній версії додає власний крок, який побачать і чинні користувачі. Онбординг можна пройти повторно з налаштувань.
7. Перевірити на людях, які не бачили застосунку: час проходження, кроки, на яких застрягають, і чи можуть вони після онбордингу без підказок виконати кожну дію.

## Відновлення входу на iPhone / iPhone sign-in recovery

- Перед навчанням перевіряємо збережений ключ запитом читання `GET /v1/models`. Наявність ключа сама по собі не означає чинний вхід: старий ключ пілота або відкликаний доступ можуть отримати відповідь `401`.
- Без ключа або після `401` спершу відкривається вхід за поштою. Перевірка, вхід, згода й навчання використовують одне повноекранне представлення; форма входу не може опинитися під навчанням.
- Втрата доступу під час диктування завершує сесію й повертає до входу. Крок навчання зберігається; повторний вхід повертає до незавершеної вправи. Обов’язкові вправи не пропускаються.
- Збій мережі або недоступний сервер не скасовують наявний вхід: це зберігає можливість диктувати на пристрої. Ключі й акаунт автоматично не видаляються.

Validate an existing credential with read-only `GET /v1/models` before the tour. Missing or rejected (`401`) credentials open sign-in first. One full-screen presentation hosts checking, sign-in, consent and the mandatory tour, so sign-in cannot appear behind the tour. A typed authentication failure during dictation ends the session and returns to sign-in without resetting the unfinished step. Transient network/server failures preserve existing access for on-device dictation; credentials and accounts are not automatically deleted.

## Налаштування та клавіатура вправ / Exercise settings and keyboard

- Перемикач перекладу навчання зберігається окремо від налаштувань користувача. Переклад доступний лише у вправі про переклад після явного ввімкнення; інші вправи визначають мову мовлення автоматично.
- Пояснення, результати та тренувальне поле прокручуються разом. Постійна кнопка «Сховати клавіатуру» лишається в заголовку, кнопки переходу — під вмістом. Прокручування відразу ховає клавіатуру.
- Завершена вправа ховає клавіатуру після фактичного вставлення результату в поле, щоб не перервати вставлення диктанту. Завершення редагування виконується після оновлення екрана, щоб система повернула повну висоту.
- Фінальна вправа дозволяє виправлення та правопис у справжньому текстовому полі й указує мову потрібної розкладки. Перевірено натискання підказки «Привіт» для «Приввіт» у встановленій клавіатурі: слово замінюється, клавіатура ховається, завершення стає доступним.

Training owns a separate translation switch and never mutates the user's preference. Only the translation exercise may translate after its switch is enabled; speech language is detected automatically in other exercises. Instructions, results and the practice field share a scroll view; a fixed hide-keyboard action and navigation remain reachable. Scrolling dismisses immediately. A completed exercise dismisses only after the host receives the inserted text, asynchronously after the UI update so keyboard height is restored. The typing field enables correction/spell checking and names the required layout; the actual installed keyboard's Ukrainian correction was tapped through to an enabled Finish button in the simulator.

## Відкриті питання

- Тринадцять обов’язкових кроків подовжують шлях до першого використання. Межу тривалості визначити після перевірки з п. 7.
- README для Mac досі описує провайдерів і порядок рушіїв, яких у застосунку вже немає; оновити разом з онбордингом.

## English

The app cannot be used until the user has signed in and completed onboarding: sign-in first, then onboarding, then the main screen and dictation (agreed exception: plain typing on the iPhone keyboard keeps working without sign-in, as App Review requires; voice and text-processing features stay locked). Onboarding is mandatory with no skip, its dictation and text requests do not count against plan allowances, and it must show every mode useful to the user. The checklist above has thirteen modes: six shared (dictation, automatic correction, per-dictation language, translation while dictating, voice edit of a selection, translation of a selection), four Mac-only (dictation key, pasting, history, indicator and sounds) and three iPhone-only (enabling the keyboard, the dictation session, keyboard features). On-device mode and Plan and usage are left out by decision: the user meets them while working. Each step is completed by doing the action in a practice field. The gateway needs a separately counted, server-capped onboarding allowance so the exemption is not a way around the plan. Persist progress, add a step for every new capability, and test with first-time users.
