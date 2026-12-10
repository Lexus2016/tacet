import { createHash, createHmac, randomBytes, randomInt, randomUUID, timingSafeEqual } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import { catalog } from './account-plans.mjs';
import { GatewayError } from './routing.mjs';

const minute = 60_000;
const hour = 60 * minute;
const day = 24 * hour;
// Technical accounts (a person who skipped email sign-in). Creation is limited per source address
// and, as the real circuit breaker against cost, for the whole service; carrier networks share
// addresses, so the per-source figures are generous.
// Технічні акаунти (людина пропустила вхід за поштою). Створення обмежене для адреси джерела й, як
// справжній запобіжник витрат, для всього сервісу; мобільні мережі ділять адреси, тож ліміт щедрий.
const technicalPerSourceHour = 20;
const technicalPerSourceDay = 60;
const technicalPerServiceHour = 500;
// A lost reply to the very first request is retried within seconds; later a known device signs in by email.
const technicalRetryWindow = 10 * minute;
const opaque = () => randomBytes(32).toString('base64url');
const digest = value => createHash('sha256').update(value).digest('hex');
const isOpaque = value => typeof value === 'string' && /^[A-Za-z0-9_-]{43}$/.test(value);
const isUUID = value => typeof value === 'string' && /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(value);
const platforms = new Set(['macos', 'ios', 'windows', 'android']);
const badCode = () => new GatewayError(401, 'invalid_code', 'The code is invalid or has expired');
const blockedAccount = () => new GatewayError(403, 'account_blocked', 'This account is blocked. Contact Tacet support.');
const unknownDevice = () => new GatewayError(404, 'device_not_found', 'This device is no longer connected');
const unavailable = () => new GatewayError(503, 'login_unavailable', 'Could not send the sign-in code');

function emailAddress(value) {
  const email = typeof value === 'string' ? value.trim().toLowerCase() : '';
  if (email.length > 254 || !/^[a-z0-9!#$%&'*+\/=?^_`{|}~-]+(?:\.[a-z0-9!#$%&'*+\/=?^_`{|}~-]+)*@(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$/.test(email) ||
      email.indexOf('@') > 64) {
    throw new GatewayError(400, 'invalid_email', 'Enter a valid email address');
  }
  return email;
}

function deviceFields(input) {
  const name = typeof input?.deviceName === 'string' ? input.deviceName.trim() : '';
  if (!isUUID(input?.deviceID) || !platforms.has(input?.platform) || !name || name.length > 80 || /[\p{Cc}\p{Cf}]/u.test(name)) {
    throw new GatewayError(400, 'invalid_device', 'Enter a valid device name and platform');
  }
  return { id: input.deviceID.toLowerCase(), name, platform: input.platform };
}

export function openAccountLogin({ path, sendCode, secret, now = Date.now, allowedEmails, reviewer, isBlocked = () => false }) {
  if (!path || typeof sendCode !== 'function' || typeof secret !== 'string' || Buffer.byteLength(secret) < 32) {
    throw new TypeError('Email login needs a database, mail delivery and a secret / Для входу потрібні база, пошта й секрет');
  }
  // App Review cannot read mail, so one named address signs in with a fixed code. It sends no mail,
  // is not counted against send limits, and exists only while the operator keeps the file in place.
  // Рецензент Apple не читає пошту, тож одна названа адреса входить зі сталим кодом. Лист не
  // надсилається, ліміти надсилань не рахуються, а доступ існує, лише поки оператор тримає файл.
  const review = reviewer && /^\d{6}$/.test(String(reviewer.code))
    ? { email: emailAddress(reviewer.email), code: String(reviewer.code) } : undefined;
  const allowed = allowedEmails?.length ? new Set(allowedEmails.map(emailAddress)) : undefined;
  // An account without an email is never on a pilot allow-list. / Акаунта без пошти немає в списку пілота.
  const eligible = email => !allowed || (email != null && allowed.has(email));
  const db = new DatabaseSync(path);
  db.exec(`
    PRAGMA busy_timeout = 3000;
    CREATE TABLE IF NOT EXISTS login_accounts (id TEXT PRIMARY KEY, email TEXT) STRICT;
    CREATE TABLE IF NOT EXISTS login_registrations (
      account TEXT PRIMARY KEY, device TEXT NOT NULL, created INTEGER NOT NULL, review INTEGER NOT NULL
    ) STRICT;
    CREATE TABLE IF NOT EXISTS login_devices (
      account TEXT NOT NULL, id TEXT NOT NULL, name TEXT NOT NULL, platform TEXT NOT NULL,
      token TEXT NOT NULL UNIQUE, last_login INTEGER NOT NULL, PRIMARY KEY (account, id)
    ) STRICT;
    CREATE TABLE IF NOT EXISTS login_codes (
      id TEXT PRIMARY KEY, email TEXT NOT NULL, code TEXT NOT NULL, expires INTEGER NOT NULL,
      attempts INTEGER NOT NULL DEFAULT 0, ready INTEGER NOT NULL DEFAULT 0
    ) STRICT;
    CREATE INDEX IF NOT EXISTS login_codes_email ON login_codes(email);
    CREATE TABLE IF NOT EXISTS login_tickets (
      id TEXT PRIMARY KEY, account TEXT NOT NULL, device TEXT NOT NULL, name TEXT NOT NULL,
      platform TEXT NOT NULL, expires INTEGER NOT NULL
    ) STRICT;
    CREATE TABLE IF NOT EXISTS login_sends (email TEXT NOT NULL, source TEXT NOT NULL, time INTEGER NOT NULL) STRICT;
    CREATE INDEX IF NOT EXISTS login_sends_time ON login_sends(time);
    CREATE INDEX IF NOT EXISTS login_sends_email ON login_sends(email, time);
    CREATE INDEX IF NOT EXISTS login_sends_source ON login_sends(source, time);
    CREATE TABLE IF NOT EXISTS login_anonymous (
      device TEXT PRIMARY KEY, account TEXT NOT NULL UNIQUE, created INTEGER NOT NULL
    ) STRICT;
    CREATE TABLE IF NOT EXISTS login_anonymous_creations (source TEXT NOT NULL, time INTEGER NOT NULL) STRICT;
    CREATE INDEX IF NOT EXISTS login_anonymous_creations_source ON login_anonymous_creations(source, time);
    CREATE INDEX IF NOT EXISTS login_anonymous_creations_time ON login_anonymous_creations(time);
  `);
  // Databases made before technical accounts keep `email TEXT NOT NULL UNIQUE`; rebuild the table once so
  // an account may have no email. Nothing references it by foreign key, and the copy keeps every row.
  // Бази, створені до технічних акаунтів, мають `email NOT NULL UNIQUE`; один раз перебудовуємо таблицю,
  // щоб акаунт міг не мати пошти. Зовнішніх ключів на неї немає, а копія зберігає всі рядки.
  if (db.prepare(`SELECT "notnull" AS required FROM pragma_table_info('login_accounts') WHERE name = 'email'`).get()?.required) {
    db.exec('BEGIN IMMEDIATE');
    try {
      db.exec(`
        CREATE TABLE login_accounts_rebuilt (id TEXT PRIMARY KEY, email TEXT) STRICT;
        INSERT INTO login_accounts_rebuilt (id, email) SELECT id, email FROM login_accounts;
        DROP TABLE login_accounts;
        ALTER TABLE login_accounts_rebuilt RENAME TO login_accounts;
        CREATE UNIQUE INDEX login_accounts_email ON login_accounts(email) WHERE email IS NOT NULL;
      `);
      // The unique index is part of the same commit: another process on the same file (an older
      // container still running) must never see the table without it.
      // Унікальний індекс входить у той самий коміт: інший процес на цьому файлі (старий контейнер,
      // що ще працює) не має бачити таблицю без нього.
      db.exec('COMMIT');
    } catch (error) {
      db.exec('ROLLBACK');
      throw error;
    }
  }
  db.exec('CREATE UNIQUE INDEX IF NOT EXISTS login_accounts_email ON login_accounts(email) WHERE email IS NOT NULL');

  const removeExpiredCodes = db.prepare('DELETE FROM login_codes WHERE expires <= ?');
  const removeExpiredTickets = db.prepare('DELETE FROM login_tickets WHERE expires <= ?');
  const removeOldSends = db.prepare('DELETE FROM login_sends WHERE time <= ?');
  const emailSends = db.prepare('SELECT COUNT(*) AS count, MAX(time) AS last FROM login_sends WHERE email = ? AND time > ?');
  const sourceSends = db.prepare('SELECT COUNT(*) AS count FROM login_sends WHERE source = ? AND time > ?');
  const allSends = db.prepare('SELECT COUNT(*) AS count FROM login_sends WHERE time > ?');
  const addSend = db.prepare('INSERT INTO login_sends VALUES (?, ?, ?)');
  const invalidateCodes = db.prepare('DELETE FROM login_codes WHERE email = ?');
  const addCode = db.prepare('INSERT INTO login_codes (id, email, code, expires) VALUES (?, ?, ?, ?)');
  const readyCode = db.prepare('UPDATE login_codes SET ready = 1 WHERE id = ?');
  const removeCode = db.prepare('DELETE FROM login_codes WHERE id = ?');
  const tryCode = db.prepare(`UPDATE login_codes SET attempts = attempts + 1
    WHERE id = ? AND ready = 1 AND expires > ? AND attempts < 5 RETURNING email, code`);
  const findAccount = db.prepare('SELECT id, email FROM login_accounts WHERE email = ?');
  const accountByID = db.prepare('SELECT email FROM login_accounts WHERE id = ?');
  const addAccount = db.prepare('INSERT INTO login_accounts VALUES (?, ?)');
  const getPlan = db.prepare('SELECT plan FROM pilot_account_plan WHERE account = ?');
  const listDevices = db.prepare('SELECT id, name, platform FROM login_devices WHERE account = ? ORDER BY last_login DESC, id');
  const getDevice = db.prepare('SELECT id FROM login_devices WHERE account = ? AND id = ?');
  const removeDevice = db.prepare('DELETE FROM login_devices WHERE account = ? AND id = ?');
  const saveDevice = db.prepare(`INSERT INTO login_devices VALUES (?, ?, ?, ?, ?, ?)
    ON CONFLICT(account, id) DO UPDATE SET name = excluded.name, platform = excluded.platform,
      token = excluded.token, last_login = excluded.last_login`);
  const identifyDevice = db.prepare(`SELECT d.account, d.id AS device, d.platform, a.email FROM login_devices d
    JOIN login_accounts a ON a.id = d.account WHERE d.token = ?`);
  const addTicket = db.prepare('INSERT INTO login_tickets VALUES (?, ?, ?, ?, ?, ?)');
  const findTicket = db.prepare('SELECT * FROM login_tickets WHERE id = ? AND expires > ?');
  const removeTicket = db.prepare('DELETE FROM login_tickets WHERE id = ?');
  const findTechnical = db.prepare('SELECT account, created FROM login_anonymous WHERE device = ?');
  const isTechnical = db.prepare('SELECT 1 FROM login_anonymous WHERE account = ?');
  const addTechnical = db.prepare('INSERT INTO login_anonymous VALUES (?, ?, ?)');
  const removeTechnical = db.prepare('DELETE FROM login_anonymous WHERE account = ?');
  const addTechnicalAccount = db.prepare('INSERT INTO login_accounts (id, email) VALUES (?, NULL)');
  const claimEmail = db.prepare('UPDATE login_accounts SET email = ? WHERE id = ? AND email IS NULL');
  const removeOtherDevices = db.prepare('DELETE FROM login_devices WHERE account = ? AND id <> ?');
  const removeAllDevices = db.prepare('DELETE FROM login_devices WHERE account = ?');
  const addRegistration = db.prepare('INSERT INTO login_registrations VALUES (?, ?, ?, ?)');
  const removeOldCreations = db.prepare('DELETE FROM login_anonymous_creations WHERE time <= ?');
  const creationsFromSource = db.prepare('SELECT COUNT(*) AS count FROM login_anonymous_creations WHERE source = ? AND time > ?');
  const creationsInTotal = db.prepare('SELECT COUNT(*) AS count FROM login_anonymous_creations WHERE time > ?');
  const addCreation = db.prepare('INSERT INTO login_anonymous_creations VALUES (?, ?)');

  function transaction(work) {
    db.exec('BEGIN IMMEDIATE');
    try {
      const value = work();
      db.exec('COMMIT');
      return value;
    } catch (error) {
      db.exec('ROLLBACK');
      throw error;
    }
  }

  function codeDigest(id, email, code) {
    return createHmac('sha256', secret).update(JSON.stringify([id, email, code])).digest('hex');
  }

  function devices(account, current) {
    return listDevices.all(account).map(device => ({ ...device, current: device.id === current }));
  }

  function limit(account) {
    const plan = getPlan.get(account)?.plan;
    return (Object.hasOwn(catalog, plan) ? catalog[plan] : catalog.free).devices;
  }

  function connect(account, device, time) {
    const token = `tacet_device_${opaque()}`;
    saveDevice.run(account, device.id, device.name, device.platform, digest(token), time);
    return { token };
  }

  // The hashed source addresses of both limiters are dropped after a day whether or not anyone signs in
  // again: at start and then every hour. The privacy policy says "about a day".
  // Хеші адрес джерела обох лімітів зникають через добу, навіть якщо ніхто більше не входить:
  // при запуску й далі щогодини. Політика приватності каже «приблизно добу».
  function purgeSources() {
    const cutoff = now() - day;
    removeOldSends.run(cutoff);
    removeOldCreations.run(cutoff);
  }
  purgeSources();
  const purgeTimer = setInterval(purgeSources, hour);
  purgeTimer.unref?.();

  return {
    async start(value, source) {
      const email = emailAddress(value);
      const challengeID = opaque();
      if (review && email === review.email) {
        const time = now();
        transaction(() => {
          removeExpiredCodes.run(time);
          invalidateCodes.run(email);
          addCode.run(challengeID, email, codeDigest(challengeID, email, review.code), time + 60 * minute);
          readyCode.run(challengeID);
        });
        return { challengeID };
      }
      if (!eligible(email)) return { challengeID };
      const code = String(randomInt(1_000_000)).padStart(6, '0');
      const time = now();
      const emailKey = digest(email);
      const sourceKey = digest(source);
      transaction(() => {
        removeOldSends.run(time - day);
        removeExpiredCodes.run(time);
        removeExpiredTickets.run(time);
        const recent = emailSends.get(emailKey, time - hour);
        if (recent.count >= 5 || recent.last > time - minute || sourceSends.get(sourceKey, time - hour).count >= 25 ||
            allSends.get(time - hour).count >= 600) {
          throw new GatewayError(429, 'code_rate_limit', 'Wait before requesting another sign-in code', { retryAfter: minute });
        }
        addSend.run(emailKey, sourceKey, time);
        invalidateCodes.run(email);
        addCode.run(challengeID, email, codeDigest(challengeID, email, code), time + 10 * minute);
      });
      try {
        await sendCode({ email, code });
        readyCode.run(challengeID);
      } catch {
        removeCode.run(challengeID);
        throw unavailable();
      }
      return { challengeID };
    },

    // `caller` is the client holding the bearer token of this request, if any. When it is the technical
    // account of this very device, verifying an email turns that account into the email account.
    // `caller` — клієнт із токеном цього запиту, якщо він є. Якщо це технічний акаунт самого цього
    // пристрою, підтвердження пошти перетворює його на акаунт із поштою.
    verify(input, caller) {
      if (!isOpaque(input?.challengeID) || typeof input.code !== 'string' || !/^\d{6}$/.test(input.code)) throw badCode();
      const device = deviceFields(input);
      const time = now();
      const result = transaction(() => {
        const challenge = tryCode.get(input.challengeID, time);
        if (!challenge || !eligible(challenge.email) || !timingSafeEqual(Buffer.from(challenge.code, 'hex'),
          Buffer.from(codeDigest(input.challengeID, challenge.email, input.code), 'hex'))) return undefined;
        removeCode.run(input.challengeID);
        const technical = caller?.anonymous && caller.device === device.id && isTechnical.get(caller.account)
          ? caller.account : undefined;
        let account = findAccount.get(challenge.email)?.id;
        if (!account && technical) {
          // The email becomes the identifier of the technical account: its usage and used free allowance
          // stay with it, and no other device keeps a key to it.
          // Пошта стає ідентифікатором технічного акаунта: його використання й витрачений безплатний запас
          // лишаються з ним, а інші пристрої ключа до нього не мають.
          claimEmail.run(challenge.email, technical);
          removeTechnical.run(technical);
          removeOtherDevices.run(technical, device.id);
          addRegistration.run(technical, device.id, time, Number(challenge.email === review?.email));
          account = technical;
        } else if (!account) {
          account = `acct_${randomUUID()}`;
          addAccount.run(account, challenge.email);
          addRegistration.run(account, device.id, time, Number(challenge.email === review?.email));
        } else if (technical) {
          // The email already has an account: this device joins it, and the technical account is retired
          // so it cannot be signed in to again.
          // Пошта вже має акаунт: пристрій приєднується до нього, а технічний акаунт закривається.
          removeAllDevices.run(technical);
          removeTechnical.run(technical);
        }
        // A blocked account gets no new device keys. / Заблокований акаунт не отримує нових ключів пристроїв.
        if (isBlocked(account)) throw blockedAccount();
        const existing = devices(account, device.id);
        if (existing.some(entry => entry.current) || existing.length < limit(account)) return connect(account, device, time);
        const ticket = opaque();
        addTicket.run(digest(ticket), account, device.id, device.name, device.platform, time + 5 * minute);
        return { ticket, devices: existing };
      });
      if (!result) throw badCode();
      return result;
    },

    // First run without an email: a technical account bound to this installation's device identifier.
    // The same token format as email sign-in, so plans, usage and routing need no change. A device that
    // already has one is signed in by email instead, except for a retry of the very first request.
    // Перший запуск без пошти: технічний акаунт, прив'язаний до ідентифікатора пристрою цього
    // встановлення. Той самий формат токена, що й для входу за поштою, тож тарифи, облік і маршрутизація
    // не змінюються. Пристрій, який уже має такий акаунт, входить за поштою, окрім повтору першого запиту.
    anonymous(input, source) {
      // A pilot allow-list names the addresses that may sign in; there is nobody to admit without one.
      // Список дозволених адрес пілота називає тих, кому можна входити; без пошти пускати нікого.
      if (allowed) throw new GatewayError(403, 'anonymous_unavailable', 'Sign in with your email');
      const device = deviceFields(input);
      if (device.platform !== 'ios') {
        throw new GatewayError(400, 'invalid_device', 'Only the iPhone app can continue without an email');
      }
      const time = now();
      const sourceKey = digest(typeof source === 'string' ? source : '');
      return transaction(() => {
        const known = findTechnical.get(device.id);
        if (known) {
          if (time - known.created > technicalRetryWindow) {
            throw new GatewayError(409, 'device_exists', 'This device already has a Tacet account. Sign in with your email.');
          }
          if (isBlocked(known.account)) throw blockedAccount();
          return { ...connect(known.account, device, time), anonymous: true };
        }
        removeOldCreations.run(time - day);
        if (creationsFromSource.get(sourceKey, time - hour).count >= technicalPerSourceHour ||
            creationsFromSource.get(sourceKey, time - day).count >= technicalPerSourceDay ||
            creationsInTotal.get(time - hour).count >= technicalPerServiceHour) {
          throw new GatewayError(429, 'anonymous_rate_limit', 'Wait before starting again', { retryAfter: minute });
        }
        addCreation.run(sourceKey, time);
        const account = `acct_${randomUUID()}`;
        addTechnicalAccount.run(account);
        addTechnical.run(device.id, account, time);
        return { ...connect(account, device, time), anonymous: true };
      });
    },

    replace(input) {
      if (!isOpaque(input?.ticket)) throw badCode();
      if (!isUUID(input.replaceDeviceID)) throw unknownDevice();
      const time = now();
      const hash = digest(input.ticket);
      return transaction(() => {
        const verified = findTicket.get(hash, time);
        if (!verified) throw badCode();
        const accountEmail = accountByID.get(verified.account)?.email;
        if (!accountEmail || !eligible(accountEmail)) throw badCode();
        const { account, device: id, name, platform } = verified;
        if (isBlocked(account)) throw blockedAccount();
        const existing = devices(account, id);
        if (!getDevice.get(account, input.replaceDeviceID.toLowerCase())) throw unknownDevice();
        if (!existing.some(entry => entry.current)) {
          const capacity = limit(account);
          if (existing.length > capacity) throw new GatewayError(409, 'device_limit', 'Disconnect more devices to continue');
          if (existing.length === capacity) removeDevice.run(account, input.replaceDeviceID.toLowerCase());
        }
        removeTicket.run(hash);
        return connect(account, { id, name, platform }, time);
      });
    },

    identify(header) {
      const token = /^Bearer (tacet_device_[A-Za-z0-9_-]{43})$/.exec(header ?? '')?.[1];
      if (!token) return undefined;
      const row = identifyDevice.get(digest(token));
      // The App Review account is marked so the apps can offer it a way past the first-run tour.
      // Акаунт рецензента App Review позначено, щоб застосунки могли дати йому шлях повз знайомство.
      if (row && eligible(row.email)) {
        return { account: row.account, platform: row.platform, device: row.device, managed: true,
                 // No email: the technical account of someone who skipped sign-in; it cannot buy a plan.
                 // Без пошти: технічний акаунт того, хто пропустив вхід; тариф він купити не може.
                 ...(row.email === null && { anonymous: true }),
                 ...(review && row.email === review.email && { review: true }) };
      }
    },

    /** Whether a person may continue without an email (not during a pilot with an allow-list). */
    canSkipEmail: !allowed,

    // `anonymous` is present only for a technical account, so the answer for an ordinary one is unchanged.
    // `anonymous` є лише для технічного акаунта, тож відповідь для звичайного не змінюється.
    devices: client => ({ devices: devices(client.account, client.device), ...(client.anonymous && { anonymous: true }) }),

    revoke(client, device) {
      if (!isUUID(device) || !removeDevice.run(client.account, device.toLowerCase()).changes) throw unknownDevice();
      return { ok: true };
    },

    close: () => { clearInterval(purgeTimer); db.close(); },
  };
}
