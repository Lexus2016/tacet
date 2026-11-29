# Build81 operations / Супровід версії81

## Running service / Чинна служба

- Host: `osoba`; container: `tacet-plan-iap81`; bound only to `127.0.0.1:18789`.
- Source: `/opt/tacet-plan-pilot/releases/iap81`; immutable container mount `/app:ro`.
- Existing account database remains in `/opt/tacet-plan-pilot/data`; do not copy a stale backup over it.
- Private configuration: `/opt/tacet-plan-pilot/iap81.env` (600). Apple private key is mounted at `/data/apple/purchase.p8` (600); neither belongs in git, logs or the app.
- Required variables: `TACET_APPLE_KEY_PATH`, `TACET_APPLE_KEY_ID`, `TACET_APPLE_ISSUER_ID`. Preserve all existing provider keys, route choices and mail configuration.
- Public notifications: `https://tacetapi.murable.ai/v1/billing/apple/notifications`, Version2, both environments.
- Nginx routes both `/v1/billing/apple/...` and `/pilot/v1/billing/apple/...` to18789. Existing account/auth routes now use18789; unrelated gateway18787 is preserved.

Сервер `osoba`, контейнер `tacet-plan-iap81`, локальний порт18789. Ключ і приватні параметри лишаються поза кодом. Наявну базу й налаштування джерел збережено; не відновлювати стару базу поверх нових покупок чи використання.

## Cheap checks / Швидка перевірка

```sh
curl -fsS https://tacetapi.murable.ai/healthz
curl -s -o /dev/null -w '%{http_code}\n' https://tacetapi.murable.ai/v1/billing/apple/account
```

Expected: health200; account401 without sign-in. A forged notification returns400, never grants a plan. Existing Sandbox TEST receipt is `evidence/keyboard81/apple-notification.json`; do not generate another TEST merely to repeat this evidence.

Очікується200для стану сервера й401для запиту покупки без входу. Підроблене повідомлення не повинно змінювати тариф.

## Rollback / Повернення попередньої служби

Old `tacet-plan-pilot` on18788 is retained. First inspect its running state and the current nginx file. Backup: `/opt/tacet-plan-pilot/nginx-before-iap81.conf`; live file: `/etc/nginx/sites-available/tacetapi.murable.ai`.

If rollback is necessary, copy the current nginx file to a new timestamped backup, restore the pre81 nginx configuration, run `nginx -t`, reload nginx, then recheck `/healthz` and sign-in. Keep the current account database: new tables are additive. The old service does not support Apple purchases, so restoring it also removes payment routes; report that limitation. Do not stop iap81 until the traffic change is verified. Do not restore `before-iap81.sqlite` after any new user activity.

Попередній контейнер збережено на18788. Відкат повертає маршрути nginx після резервного копіювання й перевірки налаштувань; база лишається чинною. Старий код не підтримує покупки Apple. Не підміняти базу старою копією після нових дій користувачів.

## Required before submission / Потрібно перед поданням

1. Verify build81 appears in App Store Connect and is available to the internal TestFlight group. Upload acceptance is not processing success.
2. In TestFlight, sign in to the intended Tacet account and open Choose a plan. Verify all four real products, localized prices and monthly/yearly selection.
3. Perform a Sandbox purchase (Apple must identify it as a test/no-charge purchase), verify the server-updated plan, shared account minutes, and Restore purchases. Never use a production charge as a test. Native cancellation/unfinished/retry scenarios still need device validation.
4. Check inactive keyboard microphone with Full Access on iPhone: instruction appears, host remains open, Tacet is not launched. Existing build80 language identifiers must stay unchanged.
5. Capture actual loaded purchase-screen screenshots. Add English app metadata/screenshots; verify Primary Language explicitly. See `app-store-english81.md` for Apple constraints.
6. In App Privacy, disclose purchase history linked to account for app functionality (not tracking), matching the actual transaction/account storage and the public policy.
7. Submit the four existing products with the first ready app version. Replace queued80 only when81 is ready. Preserve manual release and verify Apple's submission receipt/status.

Перевірити доступність81у TestFlight, справжню тестову покупку й відновлення, мікрофон із повним доступом, англійські поля, опис покупок у приватності й подання наявних чотирьох продуктів. Зберегти ручний випуск. Не створювати дублікати продуктів чи ключа.

## Artifacts / Матеріали

Final archive in this session: `/tmp/tacet-payments81-ship.xcarchive`; export: `/tmp/tacet-payments81-ship-export/Tacet.ipa`. Temporary paths are local artifacts, not durable distribution. Tracked receipts and source fingerprints: `evidence/keyboard81/`. Actual iPhone physical UI/purchase behavior is separate from installation proof. StoreKit remains in the host app; keyboard targets do not link it.

Архів і пакет тимчасові; збережені квитанції й контрольні суми є в репозиторії. Встановлення не замінює фізичну перевірку покупки чи відчуття натискань.

## CI compatibility / Сумісність автоматичної перевірки

Build81 source release is commit `bffeaf4581de7748c617552cc378f01cefa1e4b2`. Subsequent maintenance selects stable Xcode26.6 on macOS26 for GitHub and makes the existing `self.evaluated` member reference explicit in `CloudAvailability.blocked()`. The latter avoids a Swift26.6 diagnostic failure caused by the local binding sharing its name; it preserves the same lock and runtime behavior. Those maintenance edits are not a new iPhone upload. Verify the latest GitHub run before calling CI green.

Джерело завантаженої81 — зміна `bffeaf45`. Наступні правки стосуються середовища GitHub і явного звернення до поля перевірки мережі без зміни поведінки. Це не нове завантаження iPhone. Результат останнього запуску GitHub перевіряється окремо.
