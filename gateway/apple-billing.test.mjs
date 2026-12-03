import assert from 'node:assert/strict';
import { randomUUID, generateKeyPairSync } from 'node:crypto';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import test from 'node:test';
import { appleAllowancePeriod, appleServices, openAppleBilling } from './apple-billing.mjs';
import { openAccountPlans } from './account-plans.mjs';

async function fixture(t) {
  const dir = await mkdtemp(join(tmpdir(), 'tacet-apple-'));
  const path = join(dir, 'usage.sqlite');
  let now = Date.UTC(2026, 10, 29, 12);
  let billing;
  const plans = openAccountPlans({ path, managed: true, now: () => now, subscriptionPeriod: account => billing?.period(account) });
  const db = new DatabaseSync(path);
  db.exec(`CREATE TABLE login_accounts (id TEXT PRIMARY KEY);
    CREATE TABLE account_state (account TEXT PRIMARY KEY, created INTEGER, last_active INTEGER, plan_source TEXT, plan_until INTEGER);
    CREATE TABLE account_payments (account TEXT, time INTEGER, amount_cents INTEGER, currency TEXT, method TEXT, reference TEXT, note TEXT, recorded INTEGER);`);
  for (const id of ['owner', 'other']) db.prepare('INSERT INTO login_accounts VALUES (?)').run(id);
  const client = { account: 'owner', device: randomUUID(), managed: true };
  let payload, current, status = 1, apiError = false;
  const signed = 'signed-test-input'.repeat(4);
  const notifications = 'signed-notification-input'.repeat(4);
  const services = { Production: {
    verifier: {
      async verifyAndDecodeTransaction(input) { if (input !== signed) throw Error('bad signature'); return structuredClone(payload); },
      async verifyAndDecodeNotification(input) { if (input !== notifications) throw Error('bad signature'); return { data: { signedTransactionInfo: signed } }; },
    },
    client: { async getAllSubscriptionStatuses(original) {
      if (apiError) throw Error('offline');
      const incoming = structuredClone(current ?? payload);
      assert.equal(original, incoming.originalTransactionId);
      payload = incoming;
      return { data: [{ lastTransactions: [{ originalTransactionId: original, status, signedTransactionInfo: signed }] }] };
    } },
  } };
  billing = openAppleBilling({ path, services, now: () => now });
  const catalog = billing.catalog(client);
  payload = { transactionId: '10001', originalTransactionId: '10000', productId: catalog.products[0],
    appAccountToken: catalog.appAccountToken, type: 'Auto-Renewable Subscription', inAppOwnershipType: 'PURCHASED',
    purchaseDate: now, expiresDate: now + 31 * 86400_000, price: 4990, currency: 'USD' };
  t.after(async () => { billing.close(); plans.close(); db.close(); await rm(dir, { recursive: true, force: true }); });
  return { db, billing, plans, client, catalog, signed, notifications, get payload() { return payload; },
    set current(value) { current = value; }, set status(value) { status = value; }, set apiError(value) { apiError = value; },
    advance(ms) { now += ms; }, time: () => now };
}

test('Apple purchase binds account, transfers free minutes once and deduplicates receipts', async t => {
  const f = await fixture(t);
  f.db.prepare("INSERT INTO free_allowance(scope,id,audio) VALUES ('account','owner',1200)").run();
  assert.equal(f.catalog.products.length, 4);
  assert.equal(f.billing.catalog(f.client).appAccountToken, f.catalog.appAccountToken);
  await Promise.all([f.billing.purchase(f.client, f.signed), f.billing.purchase(f.client, f.signed)]);
  const plan = f.plans.get(f.client);
  assert.equal(plan.plan, 'basic');
  assert.equal(plan.limits.audioSeconds, 36000 + 4800);
  assert.equal(f.db.prepare('SELECT COUNT(*) n FROM account_payments').get().n, 1);
  assert.equal(f.db.prepare('SELECT COUNT(*) n FROM apple_transactions').get().n, 1);
  assert.equal(f.db.prepare("SELECT audio FROM free_allowance WHERE scope='account' AND id='owner'").get().audio, 6000);
  assert.equal(plan.audioResetsAt, new Date(Date.UTC(2026, 11, 29, 12)).toISOString());
});

test('wrong account, changed token and invalid signatures cannot grant access', async t => {
  const f = await fixture(t);
  await assert.rejects(f.billing.purchase({ ...f.client, account: 'other' }, f.signed), error => error.status === 409);
  await assert.rejects(f.billing.purchase(f.client, 'forged'.repeat(12)), error => error.status === 400);
  f.payload.appAccountToken = randomUUID();
  await assert.rejects(f.billing.purchase(f.client, f.signed), error => error.status === 409);
  assert.equal(f.plans.get(f.client).plan, 'free');
});

test('current Apple status defeats old-receipt replay after refund, expiry or upgrade', async t => {
  const f = await fixture(t);
  await f.billing.purchase(f.client, f.signed);
  f.current = { ...f.payload, revocationDate: f.time() };
  f.status = 5;
  await f.billing.notification(f.notifications);
  assert.equal(f.plans.get(f.client).plan, 'free');
  delete f.payload.revocationDate;
  await f.billing.purchase(f.client, f.signed);
  assert.equal(f.plans.get(f.client).plan, 'free');
  assert.equal(f.db.prepare('SELECT COUNT(*) n FROM account_payments').get().n, 1);
  f.current = { ...f.payload, revocationDate: undefined, productId: 'ua.rawira.tacet.pro.monthly', transactionId: '10002' };
  f.status = 1;
  await f.billing.notification(f.notifications);
  assert.equal(f.plans.get(f.client).plan, 'pro');
  f.advance(32 * 86400_000);
  assert.equal(f.billing.period('owner'), undefined);
});

test('failed Apple lookup leaves access unchanged; deleted accounts are not resurrected', async t => {
  const f = await fixture(t);
  f.apiError = true;
  await assert.rejects(f.billing.purchase(f.client, f.signed), error => error.status === 503);
  assert.equal(f.plans.get(f.client).plan, 'free');
  f.apiError = false;
  await f.billing.purchase(f.client, f.signed);
  f.db.prepare('DELETE FROM login_accounts WHERE id = ?').run('owner');
  f.db.prepare('DELETE FROM pilot_account_plan WHERE account = ?').run('owner');
  await f.billing.notification(f.notifications);
  assert.equal(f.db.prepare('SELECT COUNT(*) n FROM pilot_account_plan').get().n, 0);
});

test('annual plan refreshes monthly without restoring consumed free credit and retains calendar reporting', async t => {
  const f = await fixture(t);
  f.payload.productId = 'ua.rawira.tacet.pro.yearly';
  f.payload.expiresDate = f.time() + 365 * 86400_000;
  await f.billing.purchase(f.client, f.signed);
  const finish = f.plans.reserve(f.client, 'text', { max_tokens: 10, messages: [{ role: 'user', content: 'hello' }] });
  finish({ usage: { prompt_tokens: 3, completion_tokens: 2 } });
  assert.equal(f.plans.get(f.client).used.textTokens, 5);
  assert.equal(f.db.prepare("SELECT text FROM pilot_account_quota WHERE account='owner' AND month='2026-11'").get().text, 5);
  f.advance(32 * 86400_000);
  assert.equal(f.plans.get(f.client).used.textTokens, 0);
  assert.equal(f.plans.get(f.client).limits.audioSeconds, 120000);
});

test('anniversary periods clamp short months without drifting and stop at expiration', () => {
  const jan = Date.UTC(2027, 0, 31, 12), feb = Date.UTC(2027, 1, 28, 12), mar = Date.UTC(2027, 2, 31, 12);
  assert.deepEqual(appleAllowancePeriod(jan, Date.UTC(2028, 0, 31), feb), { start: feb, end: mar });
  assert.equal(appleAllowancePeriod(jan, feb + 1000, feb).end, feb + 1000);
  assert.equal(appleAllowancePeriod(jan, mar, feb - 1).start, jan);
});

test('November 30 purchase still has the same allowance on December 1 and ends at the signed expiry', () => {
  const purchased = Date.UTC(2026, 10, 30, 15, 35);
  const nextDay = Date.UTC(2026, 11, 1, 15, 35);
  const productionEnd = Date.UTC(2026, 11, 30, 15, 35);
  assert.deepEqual(appleAllowancePeriod(purchased, productionEnd, nextDay), { start: purchased, end: productionEnd });
  assert.deepEqual(appleAllowancePeriod(purchased, nextDay, nextDay - 1), { start: purchased, end: nextDay });
});

test('real Apple signature verifier rejects unsigned and untrusted transaction chains', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'tacet-apple-signature-'));
  const keyPath = join(dir, 'test-key.txt');
  const { privateKey } = generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
  await writeFile(keyPath, privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600 });
  t.after(() => rm(dir, { recursive: true, force: true }));
  const services = appleServices({ keyPath, keyId: 'TESTKEY', issuerId: randomUUID() });
  for (const service of Object.values(services)) {
    await assert.rejects(service.verifier.verifyAndDecodeTransaction('eyJhbGciOiJub25lIn0.eyJidW5kbGVJZCI6InVhLnJhd2lyYS50YWNldC5pb3MifQ.'));
    await assert.rejects(service.verifier.verifyAndDecodeNotification('forged-notification'));
  }
});

test('iPhone cannot start a duplicate purchase while this account has an active Mac subscription', async t => {
  const f = await fixture(t);
  f.db.prepare('INSERT INTO stripe_subscriptions VALUES (?,?,?,?,?,?,?,?)')
    .run('sub_web', f.client.account, 'basic', 'Production', f.time(), f.time() + 60000, 1, 'invoice_web');
  assert.deepEqual(f.billing.catalog(f.client).products, []);
  f.advance(60001);
  assert.equal(f.billing.catalog(f.client).products.length, 4);
});
