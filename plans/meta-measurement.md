# Tacet advertising measurement / Рекламне вимірювання Tacet

## Completion contract / Критерії завершення

1. Required: verify the CAPI credential against dataset 2274332006477982 with a synthetic test event and retain a secret-free receipt. / Перевірити ключ тестовою подією та зберегти підтвердження без секретів.
2. Required: consent-gated, durable server events with stable IDs, retry limits, revocation and no payment dependency on Meta availability. / Серверні події лише за згодою, без дублів та впливу на оплату.
3. Required: website consent and campaign capture in all 12 locales; download clicks remain distinct from launches. / Згода та рекламні мітки у 12 мовах, кліки окремо від запусків.
4. Required: Mac launch detection excludes upgrades, persists offline work, and uses an explicit browser handoff to associate permitted campaign data. / Mac не рахує оновлення як встановлення, повторює запити після офлайну та явно зв'язує браузер.
5. Required: regression tests, independent review, deployment verification and an honest list of device/Ads Manager checks not executed. / Тести, незалежна перевірка, підтвердження розгортання та перелік неперевірених сценаріїв.

## Design and sequence / Рішення та послідовність

- Server module owns separate SQLite tables (no changes to positional inserts in existing tables). Authenticated macOS clients register a random installation UUID and current consent. Existing installations are marked as existing locally before normal settings initialization. Stable first-launch IDs derive from installation UUID; event time is the real first launch, never the consent time. / Окремі таблиці та випадковий ідентифікатор встановлення; час події відповідає справжньому запуску.
- Explicit consent, default off. No advertising request, ID storage or Meta script before consent. Revocation clears browser identifiers and pending server payloads. Account deletion removes measurement records. / Початково вимкнено; відкликання згоди й видалення акаунта видаляють рекламні дані.
- Browser handoff: authenticated app requests a 256-bit short-lived single-use nonce, opens localized static page with nonce in URL fragment; page removes fragment and posts permitted browser attribution to server. Nonce cannot authenticate, sign in, modify billing, or expose account information. App polls authenticated status. No custom URL scheme or modified download required. / Одноразовий короткоживучий код лише для рекламних міток, без доступу до акаунта чи платежів.
- Website events use action_source=website with an allowlisted canonical source URL. macOS events use action_source=other (Meta app source describes mobile apps); renewals use system_generated. Never claim Mac is iOS, never manufacture fbc. FirstLaunch is a custom event, not an Apple install. / Правдиве джерело подій, без підміни Mac під iOS.
- Registration is recorded in the login transaction in a new table; only new accounts qualify. Stripe paid invoices enqueue Purchase after verified payment, one event per invoice; renewals have a distinct flag and source. Outbox insertion retries independently from Stripe entitlement updates. / Реєстрація лише нових акаунтів; покупки після підтвердження Stripe, одна на рахунок, поновлення позначені окремо.
- All public measurement endpoints restrict origins and payloads; authenticated routes require macOS token, bounded rate limits and sizes. CAPI credential stays in server environment; never ships in static assets/native app. / Обмеження джерел запитів та розміру, ключ лише на сервері.
- Keep iOS 1.0.2 (90) in review. Registration/purchase SDK extension is a subsequent release unless explicitly approved otherwise. / Не знімати 90 із черги; розширені події iOS окремим випуском.

## Validation / Перевірка

- Unit/integration: absent/refused/revoked consent; old installs; duplicate/expired/cross-account nonce; repeated launch; offline/restart; duplicate invoice/webhook; Meta timeout/429/5xx/permanent failure; account deletion; origin/size/rate restrictions; live/test separation. / Згода, дублікати, прострочення, офлайн, повтори, збої, видалення та обмеження доступу.
- Website: generated 12-language catalogs and privacy copy, desktop/mobile banner, no network before consent; download and bridge journeys. / Усі мови, мобільний вигляд та відсутність рекламних запитів до згоди.
- Mac: pure state tests, build, consent UI, signed candidate; physical clean-install/browser/payment sequence remains explicitly unverified until performed. / Тести стану, складання й налаштування; чисте встановлення перевіряється окремо.
- Deployment: inspect actual container/nginx first, isolated copy and SQLite backup, health/auth/billing read checks after rollout. Preserve rollback image/config. / Перед викладкою перевірити чинний запуск, резервну копію та працездатність після змін.

## Evidence and status / Докази та стан

- 2026-12-03: authenticated Events Manager confirms ad account 2560978467764981, app 2398429157594549, dataset 2274332006477982. / Ідентифікатори підтверджено у кабінеті.
- `.build/meta-attribution/test-receipt.json`: CAPI HTTP 200, events_received=1, no messages. Synthetic integration event only; not a launch or purchase. / Сервер Meta прийняв контрольну подію, це не запуск і не покупка.
- `.build/meta-attribution/test-receipt-offline.json`: second code did not match action-source session; accepted but not visible in test UI. Do not equate transport acceptance with visible Events Manager confirmation. / Другий код не відповів каналу; приймання не дорівнює відображенню у кабінеті.
- Server deployed: `tacet-plan-meta-20261203`, port18792, release `/opt/tacet-plan-pilot/releases/meta-measurement-20261203`. Public health200, auth enabled, site preflight204, foreign origin403, native401 and Stripe checkout401 verified. / Сервер розгорнуто; публічні перевірки пройшли.
- Rollback: old `tacet-plan-stripe87` retained, `/opt/tacet-plan-pilot/nginx-before-meta-20261203.conf`, SQLite backup `before-meta-promote-20261203.sqlite`. / Старий контейнер, конфігурацію й резервну копію бази збережено.
- Consent review: separate explicit-grant UUIDs and persistent revoked-grant hashes prevent old heartbeats from resurrecting permission. Source caps are separate from withdrawals. Invalid click metadata is dropped, CAPI configuration faults pause the queue without erasing payloads. / Старий дозвіл не відновлює відкликану згоду; помилки налаштування не знищують чергу.
- Independent final server review: PASS with narrow follow-up to preserve superseded grants; follow-up fixed and regression-tested. / Незалежна перевірка сервера пройшла; додаткове зауваження щодо старого дозволу виправлено й перевірено тестом.
- Local checks: 78 combined JS tests (73 server,5 site), 103 initial Mac tests plus rerun of 3 changed measurement tests; 12 privacy policies and 12 connection pages verified from generated content. / Тести та мовні сторінки перевірено.
- Website published from commit `5ee75e43`; Pages deployment47105490194 succeeded. Verified36 public pages across12 locales and exact bytes of three shared scripts/styles. Desktop,390px and320px layouts inspected in Safari. / Сайт опубліковано; перевірено36сторінок та настільний/мобільний вигляд.
- Mac2.0.2 first candidate: both architectures signed, notarized and Sparkle signatures verified. Final localized-button adjustment compiled successfully; final packaging follows. / Перший кандидат обох архітектур підписано й перевірено Apple; остаточне виправлення перекладу кнопки успішно скомпільовано.
- Visible Events Manager row, real campaign attribution and physical clean-install/payment journey remain unverified. iOS90 still in review; its measurement is activation-only. / Відображення події в кабінеті та реальний рекламний шлях ще не доведено; iOS90 вимірює лише активацію й залишається в черзі.
