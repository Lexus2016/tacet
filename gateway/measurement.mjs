import { createHash, randomBytes } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import { GatewayError } from './routing.mjs';

const day = 86400_000;
export const consentVersion = '2026-12-03';
const site = 'https://lexus2016.github.io/tacet/';
const uuid = value => typeof value === 'string' && /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(value);
const hash = value => createHash('sha256').update(value).digest('hex');
const bad = () => new GatewayError(400, 'invalid_measurement', 'Invalid measurement request / Некоректний запит вимірювання');
const schema = `
  CREATE TABLE IF NOT EXISTS measurement_installations (
    id TEXT PRIMARY KEY, account TEXT NOT NULL, device TEXT NOT NULL, first_open INTEGER NOT NULL,
    eligible INTEGER NOT NULL, consent INTEGER NOT NULL, grant_id TEXT, consent_since INTEGER NOT NULL, updated INTEGER NOT NULL,
    visitor TEXT, attribution TEXT, UNIQUE(account,device)
  ) STRICT;
  CREATE TABLE IF NOT EXISTS measurement_nonces (
    hash TEXT PRIMARY KEY, installation TEXT NOT NULL, expires INTEGER NOT NULL
  ) STRICT;
  CREATE TABLE IF NOT EXISTS measurement_outbox (
    id TEXT PRIMARY KEY, account TEXT, installation TEXT, visitor TEXT, payload TEXT,
    created INTEGER NOT NULL, next INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0,
    state TEXT NOT NULL DEFAULT 'pending', error TEXT
  ) STRICT;
  CREATE INDEX IF NOT EXISTS measurement_outbox_pending ON measurement_outbox(state,next);
  CREATE TABLE IF NOT EXISTS measurement_visitors (id TEXT PRIMARY KEY, consent INTEGER NOT NULL, updated INTEGER NOT NULL) STRICT;
  CREATE TABLE IF NOT EXISTS measurement_withdrawals (grant_hash TEXT PRIMARY KEY, account TEXT NOT NULL) STRICT;
`;

export function metaSettings(env) {
  if (!env.TACET_META_CAPI_TOKEN) return;
  if (!/^[0-9]{8,30}$/.test(env.TACET_META_DATASET_ID ?? '') || !/^[A-Za-z0-9_.-]{20,4096}$/.test(env.TACET_META_CAPI_TOKEN)) {
    throw new TypeError('Invalid Meta settings / Некоректні параметри Meta');
  }
  return { token: env.TACET_META_CAPI_TOKEN, dataset: env.TACET_META_DATASET_ID };
}

function initialize(db) { db.exec('PRAGMA busy_timeout=3000;' + schema); }

function enqueue(db, event, { account = null, installation = null, visitor = null, next }, now) {
  db.prepare(`INSERT OR IGNORE INTO measurement_outbox(id,account,installation,visitor,payload,created,next)
    VALUES (?,?,?,?,?,?,?)`).run(event.event_id, account, installation, visitor, JSON.stringify(event), now, next ?? now);
}

function userData(record) {
  const attribution = record.attribution ? JSON.parse(record.attribution) : {};
  return { external_id: [record.visitor ?? hash('tacet-installation:' + record.id)],
    ...(attribution.fbc && { fbc: attribution.fbc }),
    ...(attribution.ua && { client_user_agent: attribution.ua }) };
}

// Called in the same payment transaction; Meta network failures never touch billing.
// Викликається у транзакції оплати; мережеві збої Meta не впливають на підписку.
export function capturePaidInvoice(db, account, invoice, live, now) {
  if (!live || !db.prepare("SELECT 1 FROM sqlite_master WHERE name='measurement_installations'").get()) return;
  const record = db.prepare(`SELECT * FROM measurement_installations WHERE account=? AND consent=1 AND updated>?
    ORDER BY updated DESC LIMIT 1`).get(account, now - day);
  if (!record || invoice.amount_paid <= 0 || !Number.isSafeInteger(invoice.amount_paid) ||
      invoice.currency !== 'usd' || !invoice.status_transitions?.paid_at) return;
  const time = invoice.status_transitions.paid_at;
  if (time * 1000 < now - 7 * day || time * 1000 > now + 60_000 || time * 1000 + 999 < record.consent_since) return;
  const renewal = invoice.billing_reason === 'subscription_cycle';
  enqueue(db, { event_name: 'Purchase', event_time: time, event_id: 'tacet-purchase:' + invoice.id,
    action_source: renewal ? 'system_generated' : 'other', user_data: userData(record),
    custom_data: { value: invoice.amount_paid / 100, currency: invoice.currency.toUpperCase(),
      order_id: invoice.id, platform: 'macos', subscription_renewal: renewal } },
  { account, installation: record.id, visitor: record.visitor }, now);
}

export function openMeasurement({ path, settings, now = Date.now, fetchMeta = fetch }) {
  if (!path || !settings) return;
  const db = new DatabaseSync(path);
  initialize(db);
  let closed = false, draining;
  const limits = new Map();
  const byID = db.prepare('SELECT * FROM measurement_installations WHERE id=?');
  const owner = db.prepare('SELECT 1 FROM login_accounts WHERE id=?');
  function transaction(work) {
    db.exec('BEGIN IMMEDIATE');
    try { const result = work(); db.exec('COMMIT'); return result; }
    catch (error) { db.exec('ROLLBACK'); throw error; }
  }
  function guard(client) {
    if (!client?.managed || client.platform !== 'macos' || client.review || !owner.get(client.account)) {
      throw new GatewayError(403, 'mac_required', 'Mac sign-in required / Потрібен вхід з Mac');
    }
  }
  function rate(source, withdrawal = false) {
    const time = now(), bucket = Math.floor(time / 600_000);
    if (limits.size > 2000) for (const [key, value] of limits) if (value.bucket !== bucket) limits.delete(key);
    const prefix = withdrawal ? 'withdrawal:' : '';
    for (const key of withdrawal ? [prefix + hash(source)] : [hash(source), 'global']) {
      const value = limits.get(key)?.bucket === bucket ? limits.get(key) : { bucket, count: 0 };
      value.count++;
      if (limits.size >= 3000 && !limits.has(key)) limits.delete(limits.keys().next().value);
      limits.set(key, value);
      if (value.count > (key === prefix + 'global' ? 1000 : 80)) {
        throw new GatewayError(429, 'measurement_limit', 'Try later / Спробуйте пізніше', { retryAfter: 600_000 });
      }
    }
  }
  function attribution(input) {
    const data = {};
    if (input?.fbc !== undefined) {
      const match = /^fb\.1\.(\d{13})\.([A-Za-z0-9_-]{1,500})$/.exec(input.fbc);
      if (match && +match[1] <= now() + 60_000 && +match[1] >= now() - 30 * day) data.fbc = input.fbc;
    }
    for (const key of ['utm_source','utm_medium','utm_campaign','utm_term','utm_content','utm_id']) {
      if (typeof input?.[key] === 'string' && /^[\p{L}\p{N}_.: -]{1,200}$/u.test(input[key])) data[key] = input[key];
    }
    return data;
  }
  function eventUser(visitor, data, ua) {
    return { external_id: [visitor], ...(data.fbc && { fbc: data.fbc }),
      ...(ua && { client_user_agent: ua.slice(0, 512) }) };
  }
  function currentConsent(row) {
    if (row.installation) {
      const install = byID.get(row.installation);
      if (!install?.consent || !owner.get(install.account) ||
          !db.prepare('SELECT 1 FROM login_devices WHERE account=? AND id=?').get(install.account,install.device)) return 'revoked';
      if (install.updated < now() - day) return 'deferred';
    }
    return !row.visitor || db.prepare('SELECT consent FROM measurement_visitors WHERE id=?').get(row.visitor)?.consent === 1 ? 'active' : 'revoked';
  }
  function scrub(where, value) {
    db.prepare(`UPDATE measurement_outbox SET payload=NULL,state=CASE WHEN state='sent' THEN state ELSE 'revoked' END
      WHERE ${where}=?`).run(value);
  }
  function launchEvents(record) {
    const time = now();
    if (!record.consent || !record.eligible || record.first_open < time - 7 * day) return;
    // One first opening per authenticated device, even after preferences are reset.
    // Один перший запуск на пристрій, навіть після скидання налаштувань.
    const event = { event_name: 'FirstLaunch', event_time: Math.floor(record.first_open / 1000),
      event_id: 'tacet-first:' + record.id, action_source: 'other',
      user_data: userData(record), custom_data: { platform: 'macos' } };
    enqueue(db, event, { account: record.account, installation: record.id, visitor: record.visitor, next: time + 600_000 }, time);
    const registration = db.prepare('SELECT * FROM login_registrations WHERE account=?').get(record.account);
    if (registration && registration.device === record.device && registration.created >= record.first_open &&
        registration.created >= time - 7 * day && !registration.review) {
      enqueue(db, { ...event, event_name: 'CompleteRegistration', event_time: Math.floor(registration.created / 1000),
        event_id: 'tacet-registration:' + hash(record.account) },
      { account: record.account, installation: record.id, visitor: record.visitor, next: time + 600_000 }, time);
    }
  }
  function install(client, input) {
    guard(client);
    if (!uuid(input?.installationID) || typeof input.consent !== 'boolean' || input.version !== consentVersion ||
        !Number.isSafeInteger(input.firstOpen) || input.firstOpen <= 0 || input.firstOpen > now() + 60_000 ||
        typeof input.isNew !== 'boolean' || input.consent && !uuid(input.grantID)) throw bad();
    let id = input.installationID.toLowerCase();
    return transaction(() => {
      const device = db.prepare('SELECT * FROM measurement_installations WHERE account=? AND device=?').get(client.account, client.device);
      if (device) id = device.id;
      const existing = byID.get(id);
      if (existing && (existing.account !== client.account || existing.device !== client.device)) {
        throw new GatewayError(409, 'installation_exists', 'Installation already registered / Встановлення вже зареєстровано');
      }
      // Only a new explicit grant may undo a withdrawal; a heartbeat cannot.
      // Лише новий явний дозвіл скасовує відкликання; фонове з'єднання цього не робить.
      const grant = uuid(input.grantID) ? input.grantID.toLowerCase() : null;
      const withdrawn = grant && db.prepare('SELECT 1 FROM measurement_withdrawals WHERE grant_hash=?').get(hash(grant));
      if (input.consent && withdrawn) return { ok: true, installationID: id, consent: false, connected: false };
      if (existing?.grant_id && existing.grant_id !== grant) {
        db.prepare('INSERT OR IGNORE INTO measurement_withdrawals VALUES (?,?)').run(hash(existing.grant_id),client.account);
      }
      const consent = input.consent && !withdrawn && (!existing || existing.consent || existing.grant_id !== grant);
      db.prepare(`INSERT INTO measurement_installations(id,account,device,first_open,eligible,consent,grant_id,consent_since,updated) VALUES (?,?,?,?,?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET consent_since=CASE WHEN grant_id IS NOT excluded.grant_id THEN excluded.consent_since ELSE consent_since END,
          consent=excluded.consent,grant_id=excluded.grant_id,updated=excluded.updated`).run(
        id, client.account, client.device, input.firstOpen, Number(input.isNew), Number(consent), grant, now(), now());
      if (!input.consent) {
        for (const row of db.prepare('SELECT id,grant_id FROM measurement_installations WHERE account=?').all(client.account)) {
          db.prepare('DELETE FROM measurement_nonces WHERE installation=?').run(row.id);
          if (row.grant_id) db.prepare('INSERT OR IGNORE INTO measurement_withdrawals VALUES (?,?)').run(hash(row.grant_id),client.account);
        }
        db.prepare('UPDATE measurement_installations SET consent=0,visitor=NULL,attribution=NULL WHERE account=?').run(client.account);
        scrub('account', client.account);
      } else if (consent) launchEvents(byID.get(id));
      return { ok: true, installationID: id, consent: Boolean(consent), connected: Boolean(consent && byID.get(id).visitor) };
    });
  }
  function bridge(client, input) {
    guard(client);
    const record = uuid(input?.installationID) && byID.get(input.installationID.toLowerCase());
    if (!record || record.account !== client.account || record.device !== client.device || !record.consent) throw bad();
    db.prepare('DELETE FROM measurement_nonces WHERE installation=? OR expires<=?').run(record.id, now());
    const nonce = randomBytes(32).toString('base64url');
    db.prepare('INSERT INTO measurement_nonces VALUES (?,?,?)').run(hash(nonce), record.id, now() + 600_000);
    const locale = ['en','uk','de','es','fr','it','pl','pt','ru','cs','hi','zh-Hans'].includes(input.locale) ? input.locale : 'en';
    return { url: site + locale + '/connect.html#' + nonce };
  }
  function claim(input, ua) {
    if (typeof input?.nonce !== 'string' || !/^[A-Za-z0-9_-]{43}$/.test(input.nonce) ||
        typeof input.consent !== 'boolean' || input.version !== consentVersion || !uuid(input.visitorID)) throw bad();
    const data = attribution(input.attribution);
    const visitor = hash('tacet-visitor:' + input.visitorID.toLowerCase());
    return transaction(() => {
      const pending = db.prepare('DELETE FROM measurement_nonces WHERE hash=? AND expires>? RETURNING installation')
        .get(hash(input.nonce), now());
      const record = pending && byID.get(pending.installation);
      const campaign = value => Object.keys(value || {}).some(key => key === 'fbc' || key.startsWith('utm_'));
      if (record?.consent && input.consent && record.updated > now() - day && owner.get(record.account) &&
          db.prepare('SELECT consent FROM measurement_visitors WHERE id=?').get(visitor)?.consent !== 0) {
        // A tagless reconnect can confirm the same visit, but cannot replace another campaign.
        // Повтор без міток підтверджує те саме відвідування, але не замінює чужу кампанію.
        if (campaign(JSON.parse(record.attribution || '{}')) && !campaign(data)) {
          return { ok: true, connected: record.visitor === visitor, ...(record.visitor === visitor && { attributed: true }) };
        }
        db.prepare(`INSERT INTO measurement_visitors VALUES (?,1,?) ON CONFLICT(id) DO UPDATE SET updated=excluded.updated`).run(visitor, now());
        db.prepare('UPDATE measurement_installations SET visitor=?,attribution=? WHERE id=?')
          .run(visitor, JSON.stringify({ ...data, ...(ua && { ua: ua.slice(0, 512) }) }), record.id);
        const updated = byID.get(record.id);
        for (const row of db.prepare("SELECT id,payload FROM measurement_outbox WHERE installation=? AND state='pending'").all(record.id)) {
          const event = JSON.parse(row.payload);
          event.user_data = userData(updated);
          db.prepare('UPDATE measurement_outbox SET visitor=?,payload=?,next=? WHERE id=?').run(visitor, JSON.stringify(event), now(), row.id);
        }
        return { ok: true, connected: true, attributed: campaign(data) };
      }
      return { ok: true, connected: false };
    });
  }
  function website(input, ua) {
    if (!uuid(input?.visitorID) || !uuid(input.eventID) || input.consent !== true || input.version !== consentVersion ||
        !['PageView','MacDownloadClick'].includes(input.name) || typeof input.page !== 'string' ||
        !/^https:\/\/lexus2016\.github\.io\/tacet\/(?:[a-z]{2}|zh-Hans)\/(?:|index\.html|iphone\.html|support\.html|privacy\.html|terms\.html|billing\.html)$/.test(input.page)) throw bad();
    const data = attribution(input.attribution), time = now();
    const visitor = hash('tacet-visitor:' + input.visitorID.toLowerCase());
    return transaction(() => {
      if (db.prepare('SELECT consent FROM measurement_visitors WHERE id=?').get(visitor)?.consent === 0) return { ok: true };
      db.prepare('INSERT INTO measurement_visitors VALUES (?,1,?) ON CONFLICT(id) DO UPDATE SET updated=excluded.updated').run(visitor,time);
      enqueue(db, { event_name: input.name, event_time: Math.floor(time/1000), event_id: 'tacet-site:' + input.eventID.toLowerCase(),
        action_source: 'website', event_source_url: input.page, user_data: eventUser(visitor,data,ua),
        custom_data: { platform: 'website' } }, { visitor }, time);
      return { ok: true };
    });
  }
  function revoke(input) {
    if (!uuid(input?.visitorID)) throw bad();
    const visitor = hash('tacet-visitor:' + input.visitorID.toLowerCase());
    return transaction(() => {
      db.prepare('INSERT INTO measurement_visitors VALUES (?,0,?) ON CONFLICT(id) DO UPDATE SET consent=0,updated=excluded.updated').run(visitor,now());
      for (const row of db.prepare('SELECT id,grant_id,account FROM measurement_installations WHERE visitor=?').all(visitor)) {
        db.prepare('DELETE FROM measurement_nonces WHERE installation=?').run(row.id);
        if (row.grant_id) db.prepare('INSERT OR IGNORE INTO measurement_withdrawals VALUES (?,?)').run(hash(row.grant_id),row.account);
        scrub('installation',row.id);
      }
      db.prepare('UPDATE measurement_installations SET consent=0,visitor=NULL,attribution=NULL WHERE visitor=?').run(visitor);
      scrub('visitor',visitor);
      return { ok: true };
    });
  }
  async function drain() {
    if (closed) return;
    if (draining) return draining;
    draining = (async () => {
      const time = now();
      db.prepare('DELETE FROM measurement_nonces WHERE expires<=?').run(time);
      db.prepare('DELETE FROM measurement_outbox WHERE created<?').run(time - 30 * day);
      const expiredVisitors = db.prepare('SELECT id FROM measurement_visitors WHERE updated<?').all(time - 30 * day);
      for (const visitor of expiredVisitors) {
        const installs = db.prepare('SELECT id FROM measurement_installations WHERE visitor=?').all(visitor.id);
        db.prepare('UPDATE measurement_installations SET attribution=NULL,visitor=NULL WHERE visitor=?').run(visitor.id);
        for (const install of installs) {
          for (const row of db.prepare("SELECT id,payload FROM measurement_outbox WHERE installation=? AND state='pending'").all(install.id)) {
            const event = JSON.parse(row.payload); event.user_data = userData(byID.get(install.id));
            db.prepare('UPDATE measurement_outbox SET visitor=NULL,payload=? WHERE id=?').run(JSON.stringify(event),row.id);
          }
        }
      }
      db.prepare('DELETE FROM measurement_installations WHERE updated<?').run(time - 30 * day);
      db.prepare('DELETE FROM measurement_visitors WHERE updated<?').run(time - 30 * day);
      const rows = db.prepare("SELECT * FROM measurement_outbox WHERE state='pending' AND next<=? ORDER BY next LIMIT 25").all(time);
      for (const row of rows) {
        if (closed) break;
        const event = JSON.parse(row.payload);
        if (event.event_time * 1000 < now() - 7 * day) {
          db.prepare("UPDATE measurement_outbox SET state='expired',payload=NULL WHERE id=?").run(row.id); continue;
        }
        const consent = currentConsent(row);
        if (consent === 'revoked') { scrub('id',row.id); continue; }
        if (consent === 'deferred') {
          db.prepare('UPDATE measurement_outbox SET next=? WHERE id=?').run(now() + 3600_000,row.id); continue;
        }
        let response, body;
        try {
          response = await fetchMeta(`https://graph.facebook.com/v25.0/${settings.dataset}/events`, {
            method: 'POST', headers: { authorization: 'Bearer ' + settings.token, 'content-type': 'application/json' },
            body: JSON.stringify({ data: [event] }), signal: AbortSignal.timeout(10_000), redirect: 'error' });
          body = await response.json();
        } catch { /* Retry without logging credentials or payloads. / Повтор без журналювання ключів чи даних. */ }
        if (closed) break;
        const success = response?.ok && body?.events_received === 1;
        const retry = !response || response.status === 429 || response.status >= 500 || body?.error?.is_transient === true ||
          [4,17,613].includes(body?.error?.code) || response?.ok && !Number.isInteger(body?.events_received);
        if (!success && response && !retry) {
          // A configuration fault must not burn the queue. / Помилка конфігурації не знищує чергу.
          db.prepare("UPDATE measurement_outbox SET next=?,error=? WHERE state='pending'")
            .run(now() + 900_000,String(body?.error?.code ?? response.status));
          break;
        }
        const state = success ? 'sent' : 'pending';
        db.prepare(`UPDATE measurement_outbox SET state=?,attempts=attempts+1,next=?,error=?,
          payload=CASE WHEN ?='pending' THEN payload ELSE NULL END WHERE id=? AND state='pending'`).run(
          state, now() + Math.min(6 * 3600_000, 30_000 * 2 ** row.attempts),
          success ? null : String(body?.error?.code ?? response?.status ?? 'network'), state,row.id);
      }
    })().finally(() => { draining = undefined; });
    return draining;
  }
  const timer = setInterval(() => { drain().catch(() => console.error('Measurement queue error / Помилка черги вимірювання')); }, 15_000);
  timer.unref();
  return { rate, install, bridge, claim, website, revoke, drain,
    status(client, input) {
      guard(client);
      const record = uuid(input?.installationID) && byID.get(input.installationID.toLowerCase());
      return { connected: Boolean(record?.account === client.account && record.device === client.device && record.consent && record.visitor) };
    },
    async close() { closed = true; clearInterval(timer); try { await draining; } finally { db.close(); } },
  };
}

// Erase marketing data alongside the account in its existing transaction.
// Видалення рекламних даних разом з акаунтом у чинній транзакції.
export function eraseMeasurement(db, account) {
  if (!db.prepare("SELECT 1 FROM sqlite_master WHERE name='measurement_installations'").get()) return;
  for (const row of db.prepare('SELECT DISTINCT visitor FROM measurement_installations WHERE account=? AND visitor IS NOT NULL').all(account)) {
    db.prepare('DELETE FROM measurement_outbox WHERE visitor=? AND account IS NULL').run(row.visitor);
    db.prepare('DELETE FROM measurement_visitors WHERE id=? AND NOT EXISTS (SELECT 1 FROM measurement_installations WHERE visitor=? AND account<>?)')
      .run(row.visitor,row.visitor,account);
  }
  db.prepare('DELETE FROM measurement_nonces WHERE installation IN (SELECT id FROM measurement_installations WHERE account=?)').run(account);
  db.prepare('DELETE FROM measurement_outbox WHERE account=?').run(account);
  db.prepare('DELETE FROM measurement_installations WHERE account=?').run(account);
  db.prepare('DELETE FROM measurement_withdrawals WHERE account=?').run(account);
}
