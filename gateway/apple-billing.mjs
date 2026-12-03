import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { AppStoreServerAPIClient, SignedDataVerifier, Environment } from '@apple/app-store-server-library';
import { paidEntitlements } from './paid-entitlements.mjs';
export { allowancePeriod as appleAllowancePeriod } from './paid-entitlements.mjs';
import { GatewayError } from './routing.mjs';

export const appleProducts = Object.freeze({
  'ua.rawira.tacet.basic.monthly': { plan: 'basic', yearly: false },
  'ua.rawira.tacet.basic.yearly': { plan: 'basic', yearly: true },
  'ua.rawira.tacet.pro.monthly': { plan: 'pro', yearly: false },
  'ua.rawira.tacet.pro.yearly': { plan: 'pro', yearly: true },
});
const bundleId = 'ua.rawira.tacet.ios';
const appAppleId = 6839115501;
const unavailable = () => new GatewayError(503, 'apple_unavailable', 'Apple purchase verification is temporarily unavailable. Try restoring purchases shortly.');
const invalid = () => new GatewayError(400, 'invalid_apple_purchase', 'Apple could not verify this Tacet purchase.');
const wrongAccount = () => new GatewayError(409, 'apple_account_mismatch', 'This Apple subscription belongs to another Tacet account. Sign in to the original account to restore it.');

// Bound the Apple API call without changing its authentication or response validation.
// Обмежуємо час запиту Apple, не змінюючи перевірку доступу чи відповіді.
class AppleClient extends AppStoreServerAPIClient {
  constructor(key, keyId, issuer, environment) {
    super(key, keyId, issuer, bundleId, environment);
    this.origin = environment === Environment.PRODUCTION ? 'https://api.storekit.apple.com' : 'https://api.storekit-sandbox.apple.com';
  }
  makeFetchRequest(path, query, method, body, headers) {
    return fetch(`${this.origin}${path}?${query}`, { method, body, headers, signal: AbortSignal.timeout(8_000) });
  }
}

export function appleServices({ keyPath, keyId, issuerId }) {
  if (!keyPath && !keyId && !issuerId) return undefined;
  if (!keyPath || !keyId || !issuerId) throw new TypeError('Incomplete Apple purchase configuration / Неповні параметри покупок Apple');
  const key = readFileSync(keyPath, 'utf8');
  const roots = ['G2', 'G3'].map(name => readFileSync(new URL(`./apple-roots/AppleRootCA-${name}.der`, import.meta.url)));
  return Object.fromEntries([Environment.PRODUCTION, Environment.SANDBOX].map(environment => [environment, {
    verifier: new SignedDataVerifier(roots, true, environment, bundleId, appAppleId),
    client: new AppleClient(key, keyId, issuerId, environment),
  }]));
}

export function openAppleBilling({ path, services, now = Date.now }) {
  if (!services) return undefined;
  const db = new DatabaseSync(path);
  db.exec(`PRAGMA busy_timeout = 3000;
    CREATE TABLE IF NOT EXISTS apple_accounts (account TEXT PRIMARY KEY, token TEXT NOT NULL UNIQUE) STRICT;
    CREATE TABLE IF NOT EXISTS apple_transactions (
      environment TEXT NOT NULL, id TEXT NOT NULL, original TEXT NOT NULL, account TEXT NOT NULL,
      PRIMARY KEY (environment, id)) STRICT;
  `);
  const readToken = db.prepare('SELECT token FROM apple_accounts WHERE account = ?');
  const readOwner = db.prepare('SELECT account FROM apple_accounts WHERE token = ?');
  const accountExists = db.prepare('SELECT 1 FROM login_accounts WHERE id = ?');
  const { apply, period, refresh } = paidEntitlements(db, now);
  const webSubscription = db.prepare('SELECT 1 FROM stripe_subscriptions WHERE account=? AND active=1 AND expires>? LIMIT 1');
  const subscription = db.prepare('SELECT * FROM apple_subscriptions WHERE environment = ? AND original = ?');
  const locks = new Map();
  async function locked(account, action) {
    if (locks.size >= 64 && !locks.has(account)) throw unavailable();
    const previous = locks.get(account) ?? Promise.resolve();
    const work = previous.catch(() => {}).then(action);
    locks.set(account, work);
    try { return await work; } finally { if (locks.get(account) === work) locks.delete(account); }
  }
  function transaction(action) {
    db.exec('BEGIN IMMEDIATE');
    try { const result = action(); db.exec('COMMIT'); return result; }
    catch (error) { db.exec('ROLLBACK'); throw error; }
  }
  function token(account) {
    if (!accountExists.get(account)) throw wrongAccount();
    let value = readToken.get(account)?.token;
    if (!value) {
      value = randomUUID();
      db.prepare('INSERT INTO apple_accounts VALUES (?, ?)').run(account, value);
    }
    return value;
  }
  async function verified(method, signed) {
    if (typeof signed !== 'string' || signed.length < 40 || signed.length > 32_768) throw invalid();
    for (const [environment, service] of Object.entries(services)) {
      try { return { environment, value: await service.verifier[method](signed) }; }
      catch { /* Try the other Apple environment. / Перевіряємо інше середовище Apple. */ }
    }
    throw invalid();
  }
  async function reconcile(environment, original, account, device) {
    const service = services[environment];
    let response;
    try { response = await service.client.getAllSubscriptionStatuses(original); }
    catch { throw unavailable(); }
    const items = response.data?.flatMap(group => group.lastTransactions ?? []) ?? [];
    const item = items.find(item => item.originalTransactionId === original);
    if (!item?.signedTransactionInfo) throw unavailable();
    const payload = await service.verifier.verifyAndDecodeTransaction(item.signedTransactionInfo).catch(() => { throw invalid(); });
    if (payload.originalTransactionId !== original || !appleProducts[payload.productId]
        || payload.type !== 'Auto-Renewable Subscription' || payload.inAppOwnershipType !== 'PURCHASED') throw invalid();
    if (payload.appAccountToken?.toLowerCase() !== token(account)) throw wrongAccount();
    if (![payload.purchaseDate, payload.expiresDate].every(Number.isSafeInteger) || typeof payload.transactionId !== 'string' || !payload.transactionId) throw invalid();
    const owner = subscription.get(environment, original)?.account;
    if (owner && owner !== account) throw wrongAccount();
    // A current Apple status, not a device's old receipt, decides access after refunds and upgrades.
    // Доступ після повернення чи зміни тарифу визначає поточний стан Apple, а не стара квитанція пристрою.
    const active = item.status === 1 && !payload.revocationDate && !payload.isUpgraded && payload.expiresDate > now();
    transaction(() => {
      if (!accountExists.get(account)) throw wrongAccount();
      db.prepare(`INSERT INTO apple_subscriptions VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(environment, original) DO UPDATE SET product=excluded.product, purchased=excluded.purchased,
        expires=excluded.expires, active=excluded.active, checked=excluded.checked`).run(environment, original, account,
        payload.productId, payload.purchaseDate, payload.expiresDate, Number(active), now());
      const added = db.prepare('INSERT OR IGNORE INTO apple_transactions VALUES (?, ?, ?, ?)')
        .run(environment, payload.transactionId, original, account).changes;
      if (added && environment === 'Production' && Number.isSafeInteger(payload.price) && /^[A-Z]{3}$/.test(payload.currency ?? '')) {
        db.prepare(`INSERT INTO account_payments (account, time, amount_cents, currency, method, reference, note, recorded)
          VALUES (?, ?, ?, ?, 'Apple App Store', ?, '', ?)`).run(account, payload.purchaseDate, Math.round(payload.price / 10),
          payload.currency, `apple:${environment}:${payload.transactionId}`, now());
      }
      apply(account, device);
    });
    return { accepted: true, active, product: payload.productId };
  }
  return {
    period, refresh,
    catalog(client) {
      const products = webSubscription.get(client.account, now()) ? [] : Object.keys(appleProducts);
      return { appAccountToken: token(client.account), products };
    },
    async purchase(client, signed) {
      const { environment, value } = await verified('verifyAndDecodeTransaction', signed);
      if (!appleProducts[value.productId] || value.appAccountToken?.toLowerCase() !== token(client.account)
          || !value.originalTransactionId) throw wrongAccount();
      return locked(client.account, () => reconcile(environment, value.originalTransactionId, client.account, client.device));
    },
    async notification(signed) {
      const { environment, value } = await verified('verifyAndDecodeNotification', signed);
      if (value.notificationType === 'TEST') return { ok: true };
      const info = value.data?.signedTransactionInfo;
      if (!info) return { ok: true };
      const payload = await services[environment].verifier.verifyAndDecodeTransaction(info).catch(() => { throw invalid(); });
      const account = typeof payload.appAccountToken === 'string' ? readOwner.get(payload.appAccountToken.toLowerCase())?.account : undefined;
      if (!account || !accountExists.get(account)) return { ok: true };
      await locked(account, () => reconcile(environment, payload.originalTransactionId, account));
      return { ok: true };
    },
    close() { db.close(); },
  };
}
