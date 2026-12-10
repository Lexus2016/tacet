import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import test from 'node:test';
import { createGateway } from './server.mjs';

async function fixture(t, extra = {}, gatewayOptions = {}) {
  const root = await mkdtemp(join(tmpdir(), 'tacet-login-'));
  const usagePath = join(root, 'usage.sqlite');
  const outbox = [];
  let time = Date.UTC(2026, 10, 25);
  const options = {
    ...gatewayOptions,
    configPath: join(root, 'routes.json'), usagePath, adminToken: 'test-administrator-key-only',
    apiKey: 'substitute-only', now: () => time,
    fetchUpstream: async () => Response.json({ choices: [{ message: { content: 'Вітаю!' }, finish_reason: 'stop' }],
      usage: { prompt_tokens: 10, completion_tokens: 5 } }),
    emailLogin: {
      secret: 'fixture only - at least thirty-two characters',
      sendCode: async message => { outbox.push(message); }, ...extra,
    },
  };
  let server;
  let base;
  async function restart() {
    if (server) await new Promise(resolve => server.close(resolve));
    server = createGateway(options);
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    base = `http://127.0.0.1:${server.address().port}/v1`;
  }
  t.after(async () => {
    if (server) await new Promise(resolve => server.close(resolve));
    await rm(root, { recursive: true, force: true });
  });
  await restart();

  async function request(path, { method, token, data } = {}) {
    const response = await fetch(`${base}${path}`, {
      method: method ?? (data ? 'POST' : 'GET'),
      headers: { ...(token && { authorization: `Bearer ${token}` }), ...(data && { 'content-type': 'application/json' }) },
      body: data && JSON.stringify(data),
    });
    return { status: response.status, body: await response.json() };
  }

  async function challenge(email) {
    const response = await request('/auth/code', { data: { email } });
    assert.equal(response.status, 200);
    return { challengeID: response.body.challengeID, code: outbox.at(-1)?.code };
  }

  const advance = ms => { time += ms; };
  const device = (deviceName = 'Laptop', platform = 'macos') => ({ deviceID: randomUUID(), deviceName, platform });
  async function connect(email, target) {
    advance(61_000);
    return request('/auth/verify', { data: { ...await challenge(email), ...target } });
  }

  return { outbox, usagePath, restart, request, challenge, advance, device, connect, time: () => time,
    get origin() { return base.slice(0, -3); } };
}

test('measurement HTTP boundary restricts origin, authentication and payload; login registration is once only', async t => {
  const f = await fixture(t, {}, { measurementSettings: { dataset: '123456789', token: 'synthetic-only' } });
  const target=f.device(); const result=await f.connect('measurement@example.invalid',target);
  assert.equal(result.status,200); const token=result.body.token;
  const input={installationID:randomUUID(),consent:false,version:'2026-12-03',firstOpen:f.time(),isNew:true};
  const send=(route,headers={},data=input,method='POST')=>fetch(f.origin+'/v1/measurement/'+route,{method,
    headers:{'content-type':'application/json',...headers},...(method==='POST'&&{body:JSON.stringify(data)})});
  assert.equal((await send('mac')).status,401);
  assert.equal((await send('mac',{authorization:'Bearer '+token})).status,200);
  assert.equal((await send('mac',{authorization:'Bearer '+token,origin:'https://evil.invalid'})).status,403);
  assert.equal((await send('site')).status,403);
  const preflight=await send('site',{origin:'https://lexus2016.github.io'},null,'OPTIONS');
  assert.equal(preflight.status,204);assert.equal(preflight.headers.get('access-control-allow-origin'),'https://lexus2016.github.io');
  assert.equal((await send('site',{origin:'https://evil.invalid'},null,'OPTIONS')).status,403);
  assert.equal((await send('site',{origin:'https://lexus2016.github.io'},{padding:'x'.repeat(5000)})).status,413);
  const db=new DatabaseSync(f.usagePath);
  assert.equal(db.prepare('SELECT count(*) n FROM login_registrations').get().n,1);
  await f.connect('measurement@example.invalid',target);
  assert.equal(db.prepare('SELECT count(*) n FROM login_registrations').get().n,1);
  db.close();
});

test('email login joins platforms, shares quota, rejects reuse and restores sessions after a restart', async t => {
  const f = await fixture(t);
  assert.deepEqual(await f.request('/auth/status'), { status: 200, body: { enabled: true, anonymous: true } });
  assert.equal((await f.request('/models')).status, 401);
  const mac = f.device();
  const form = { ...await f.challenge(' First@Example.test '), ...mac };
  assert.equal(f.outbox[0].email, 'first@example.test');
  const simultaneous = await Promise.all([f.request('/auth/verify', { data: form }), f.request('/auth/verify', { data: form })]);
  assert.deepEqual(simultaneous.map(result => result.status).sort(), [200, 401]);
  const macToken = simultaneous.find(result => result.status === 200).body.token;
  const phone = f.device('Phone', 'ios');
  const phoneToken = (await f.connect('first@example.test', phone)).body.token;
  await f.restart();
  assert.equal((await f.request('/models', { token: macToken })).status, 200);
  const before = await f.request('/account/plan', { token: phoneToken });
  // Only the App Review account is marked; an ordinary account is not.
  assert.equal(before.body.review, undefined);
  assert.deepEqual(before.body.limits, { priceCents: 0, audioSeconds: 6000, textTokens: 1_000_000, devices: 2 });
  assert.equal(before.body.canSwitch, false);
  assert.equal((await f.request('/account/plan', { method: 'PUT', token: phoneToken, data: { plan: 'pro' } })).status, 403);
  assert.equal((await f.request('/chat/completions', { token: macToken,
    data: { max_tokens: 550, messages: [{ role: 'user', content: 'Hello' }] } })).status, 200);
  assert.equal((await f.request('/account/plan', { token: phoneToken })).body.used.textTokens, 15);
});

const hello = { max_tokens: 550, messages: [{ role: 'user', content: 'Hello' }] };

test('an iPhone can skip email: one technical account per device, usable like any account but unable to buy a plan', async t => {
  const f = await fixture(t);
  const phone = f.device('Phone', 'ios');
  const first = await f.request('/auth/anonymous', { data: phone });
  assert.equal(first.status, 200);
  assert.equal(first.body.anonymous, true);
  const token = first.body.token;
  assert.equal((await f.request('/models', { token })).status, 200);
  assert.equal((await f.request('/chat/completions', { token, data: hello })).status, 200);
  const plan = await f.request('/account/plan', { token });
  assert.equal(plan.body.anonymous, true);
  assert.equal(plan.body.used.textTokens, 15);
  assert.deepEqual(plan.body.limits, { priceCents: 0, audioSeconds: 6000, textTokens: 1_000_000, devices: 2 });
  // The app learns from the device list that this is a technical account; an email account's list is unchanged.
  const list = await f.request('/account/devices', { token });
  assert.equal(list.body.anonymous, true);
  assert.equal(list.body.devices.length, 1);
  const emailList = await f.request('/account/devices', { token: (await f.connect('listed@example.test', f.device('Mac'))).body.token });
  assert.equal(Object.hasOwn(emailList.body, 'anonymous'), false);
  // A purchase needs an account that can be signed in to again.
  const purchase = await f.request('/billing/apple/transactions', { token, data: { signedTransaction: 'x' } });
  assert.equal(purchase.status, 403);
  assert.equal(purchase.body.error.code, 'email_required');
  // The catalog is refused too, so no purchase can start at Apple for an account that cannot keep it.
  const catalog = await f.request('/billing/apple/account', { token });
  assert.equal(catalog.status, 403);
  assert.equal(catalog.body.error.code, 'email_required');
  // Only an iPhone may skip email, and a malformed request is refused.
  assert.equal((await f.request('/auth/anonymous', { data: f.device('Laptop', 'macos') })).status, 400);
  assert.equal((await f.request('/auth/anonymous', { data: { deviceID: 'nope' } })).status, 400);
  // A lost reply to the first request is retried within minutes: a fresh token, the old one stops working.
  f.advance(5 * 60_000);
  const retry = await f.request('/auth/anonymous', { data: phone });
  assert.equal(retry.status, 200);
  assert.notEqual(retry.body.token, token);
  assert.equal((await f.request('/models', { token })).status, 401);
  assert.equal((await f.request('/account/plan', { token: retry.body.token })).body.used.textTokens, 15);
  // Later the same device is no longer given a token without proof: it signs in by email.
  f.advance(6 * 60_000);
  const again = await f.request('/auth/anonymous', { data: phone });
  assert.equal(again.status, 409);
  assert.equal(again.body.error.code, 'device_exists');
  // The owner can delete the technical account with a fixed word, and nothing of it is left behind.
  assert.equal((await f.request('/account', { method: 'DELETE', token: retry.body.token, data: {} })).body.error.code,
    'confirmation_required');
  assert.equal((await f.request('/account', { method: 'DELETE', token: retry.body.token, data: { confirm: 'x' } })).status, 400);
  assert.deepEqual((await f.request('/account', { method: 'DELETE', token: retry.body.token, data: { confirm: ' Delete ' } })).body,
    { ok: true });
  assert.equal((await f.request('/models', { token: retry.body.token })).status, 401);
  const db = new DatabaseSync(f.usagePath, { readOnly: true });
  assert.equal(db.prepare('SELECT COUNT(*) AS count FROM login_anonymous').get().count, 0);
  assert.equal(db.prepare('SELECT COUNT(*) AS count FROM login_accounts WHERE email IS NULL').get().count, 0);
  db.close();
});

test('deleting a technical account does not give its device a new free allowance, and the source hash is kept about a day', async t => {
  const f = await fixture(t);
  const phone = f.device('iPhone', 'ios');
  const first = (await f.request('/auth/anonymous', { data: phone })).body.token;
  assert.equal((await f.request('/chat/completions', { token: first, data: { ...hello, max_tokens: 100 } })).status, 200);
  assert.equal((await f.request('/account/plan', { token: first })).body.used.textTokens, 15);
  assert.equal((await f.request('/account', { method: 'DELETE', token: first, data: { confirm: 'delete' } })).status, 200);
  // The app offers "Continue without email" again after a deletion; the device brings its used minutes along.
  const second = await f.request('/auth/anonymous', { data: phone });
  assert.equal(second.status, 200);
  assert.notEqual(second.body.token, first);
  assert.equal((await f.request('/account/plan', { token: second.body.token })).body.used.textTokens, 15);
  // Only a one-way hash of the source is stored for the creation limit, and it is dropped after a day.
  const db = new DatabaseSync(f.usagePath, { readOnly: true });
  const rows = db.prepare('SELECT source, time FROM login_anonymous_creations').all();
  assert.equal(rows.length, 2);
  assert.ok(rows.every(row => /^[0-9a-f]{64}$/.test(row.source)));
  f.advance(25 * 60 * 60_000);
  assert.equal((await f.request('/auth/anonymous', { data: f.device('Another iPhone', 'ios') })).status, 200);
  const later = db.prepare('SELECT time FROM login_anonymous_creations').all();
  assert.equal(later.length, 1, 'creations older than a day are removed');
  db.close();
});

test('hashed source addresses of both limiters are dropped after a day even when nobody signs in again', async t => {
  const f = await fixture(t);
  assert.equal((await f.request('/auth/anonymous', { data: f.device('iPhone', 'ios') })).status, 200);
  await f.challenge('person@example.test');
  const count = table => {
    const db = new DatabaseSync(f.usagePath, { readOnly: true });
    try { return db.prepare(`SELECT COUNT(*) AS count FROM ${table}`).get().count; } finally { db.close(); }
  };
  assert.equal(count('login_anonymous_creations'), 1);
  assert.equal(count('login_sends'), 1);
  f.advance(25 * 60 * 60_000);
  await f.restart();
  assert.equal(count('login_anonymous_creations'), 0);
  assert.equal(count('login_sends'), 0);
});

test('the creation limit counts the forwarded address behind a trusted proxy and ignores the header otherwise', async t => {
  const create = async (f, ip) => (await fetch(`${f.origin}/v1/auth/anonymous`, {
    method: 'POST', headers: { 'content-type': 'application/json', 'x-real-ip': ip },
    body: JSON.stringify(f.device('iPhone', 'ios')),
  })).status;
  const behind = await fixture(t, { trustedProxies: ['127.0.0.1', '::1', '::ffff:127.0.0.1'] });
  for (let i = 0; i < 20; i += 1) assert.equal(await create(behind, '203.0.113.7'), 200);
  assert.equal(await create(behind, '203.0.113.7'), 429);
  assert.equal(await create(behind, '198.51.100.9'), 200, 'another visitor behind the same proxy is not affected');
  const open = await fixture(t);
  for (let i = 0; i < 20; i += 1) assert.equal(await create(open, `203.0.113.${i + 1}`), 200);
  assert.equal(await create(open, '198.51.100.9'), 429, 'a peer that is not a trusted proxy cannot choose its own source');
});

test('verifying an email from a technical account turns it into the email account and keeps its usage', async t => {
  const f = await fixture(t);
  const phone = f.device('Phone', 'ios');
  const technical = (await f.request('/auth/anonymous', { data: phone })).body.token;
  assert.equal((await f.request('/chat/completions', { token: technical, data: hello })).status, 200);
  const before = new DatabaseSync(f.usagePath, { readOnly: true });
  const account = before.prepare('SELECT account FROM login_anonymous').get().account;
  before.close();
  const upgraded = await f.request('/auth/verify', { token: technical, data: { ...await f.challenge('Person@Example.test'), ...phone } });
  assert.equal(upgraded.status, 200);
  const token = upgraded.body.token;
  const plan = await f.request('/account/plan', { token });
  assert.equal(plan.body.anonymous, false);
  assert.equal(plan.body.used.textTokens, 15);
  assert.equal((await f.request('/models', { token: technical })).status, 401);
  // The purchase gate is open now, and the email account is deleted with its email as usual.
  assert.notEqual((await f.request('/billing/apple/transactions', { token, data: { signedTransaction: 'x' } })).status, 403);
  const db = new DatabaseSync(f.usagePath, { readOnly: true });
  assert.deepEqual({ ...db.prepare('SELECT id, email FROM login_accounts').get() }, { id: account, email: 'person@example.test' });
  assert.equal(db.prepare('SELECT COUNT(*) AS count FROM login_anonymous').get().count, 0);
  assert.equal(db.prepare('SELECT COUNT(*) AS count FROM login_registrations WHERE account = ?').get(account).count, 1);
  db.close();
  assert.equal((await f.request('/account', { method: 'DELETE', token, data: { confirm: 'person@example.test' } })).status, 200);
  // The same email signs in again on a new account later: nothing of the old one carries over.
  const again = await f.connect('person@example.test', f.device('Phone 2', 'ios'));
  assert.equal(again.status, 200);
  assert.equal((await f.request('/account/plan', { token: again.body.token })).body.used.textTokens, 0);
});

test('an email that already has an account signs the device in to it, and the technical account is retired', async t => {
  const f = await fixture(t);
  const laptop = f.device('Laptop', 'macos');
  const owner = (await f.connect('owner@example.test', laptop)).body.token;
  assert.equal((await f.request('/chat/completions', { token: owner, data: hello })).status, 200);
  const phone = f.device('Phone', 'ios');
  const technical = (await f.request('/auth/anonymous', { data: phone })).body.token;
  assert.equal((await f.request('/chat/completions', { token: technical, data: { ...hello, max_tokens: 100 } })).status, 200);
  f.advance(61_000);
  const joined = await f.request('/auth/verify', { token: technical, data: { ...await f.challenge('owner@example.test'), ...phone } });
  assert.equal(joined.status, 200);
  const plan = await f.request('/account/plan', { token: joined.body.token });
  assert.equal(plan.body.anonymous, false);
  assert.equal(plan.body.used.textTokens, 15, 'the existing account keeps its own usage; the technical one is not merged');
  assert.equal((await f.request('/models', { token: technical })).status, 401);
  const db = new DatabaseSync(f.usagePath, { readOnly: true });
  assert.equal(db.prepare('SELECT COUNT(*) AS count FROM login_anonymous').get().count, 0);
  assert.equal(db.prepare('SELECT COUNT(*) AS count FROM login_devices WHERE id = ?').get(phone.deviceID).count, 1);
  db.close();
  // Someone else's technical token cannot be used to claim an email from a different device.
  const stranger = f.device('Other phone', 'ios');
  const strangerToken = (await f.request('/auth/anonymous', { data: stranger })).body.token;
  const elsewhere = await f.request('/auth/verify', { token: strangerToken,
    data: { ...await f.challenge('third@example.test'), ...f.device('Third', 'ios') } });
  assert.equal(elsewhere.status, 200);
  const db2 = new DatabaseSync(f.usagePath, { readOnly: true });
  assert.equal(db2.prepare('SELECT COUNT(*) AS count FROM login_anonymous').get().count, 1, 'the stranger device keeps its own technical account');
  db2.close();
});

test('technical accounts are created within limits and are unavailable during an allow-listed pilot', async t => {
  const f = await fixture(t);
  for (let index = 0; index < 20; index += 1) {
    assert.equal((await f.request('/auth/anonymous', { data: f.device(`Phone ${index}`, 'ios') })).status, 200);
  }
  const limited = await f.request('/auth/anonymous', { data: f.device('Phone 21', 'ios') });
  assert.equal(limited.status, 429);
  assert.equal(limited.body.error.code, 'anonymous_rate_limit');
  f.advance(61 * 60_000);
  assert.equal((await f.request('/auth/anonymous', { data: f.device('Phone 22', 'ios') })).status, 200);

  const pilot = await fixture(t, { allowedEmails: ['pilot@example.test'] });
  assert.deepEqual(await pilot.request('/auth/status'), { status: 200, body: { enabled: true, anonymous: false } });
  const refused = await pilot.request('/auth/anonymous', { data: pilot.device('Phone', 'ios') });
  assert.equal(refused.status, 403);
  assert.equal(refused.body.error.code, 'anonymous_unavailable');
});

test('a database made before technical accounts is rebuilt once without losing a row or the unique email', async t => {
  const root = await mkdtemp(join(tmpdir(), 'tacet-migrate-'));
  const usagePath = join(root, 'usage.sqlite');
  const old = new DatabaseSync(usagePath);
  old.exec(`CREATE TABLE login_accounts (id TEXT PRIMARY KEY, email TEXT NOT NULL UNIQUE) STRICT;
    INSERT INTO login_accounts VALUES ('acct_old', 'old@example.test');`);
  old.close();
  const sent = [];
  const open = () => createGateway({ configPath: join(root, 'routes.json'), usagePath, adminToken: 'test-administrator-key-only',
    apiKey: 'substitute-only', fetchUpstream: async () => Response.json({}),
    emailLogin: { secret: 'fixture only - at least thirty-two characters', sendCode: async message => { sent.push(message); } } });
  for (const round of [1, 2]) {
    const server = open();
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    await new Promise(resolve => server.close(resolve));
    const db = new DatabaseSync(usagePath, { readOnly: true });
    const column = db.prepare("SELECT \"notnull\" AS required FROM pragma_table_info('login_accounts') WHERE name = 'email'").get();
    assert.equal(column.required, 0, `round ${round}: the email column accepts no email`);
    assert.deepEqual({ ...db.prepare('SELECT id, email FROM login_accounts').get() }, { id: 'acct_old', email: 'old@example.test' });
    db.close();
  }
  const db = new DatabaseSync(usagePath);
  db.exec("INSERT INTO login_accounts VALUES ('acct_a', NULL), ('acct_b', NULL)");
  assert.throws(() => db.exec("INSERT INTO login_accounts VALUES ('acct_c', 'old@example.test')"), /UNIQUE/);
  db.close();
  await rm(root, { recursive: true, force: true });
});

test('an account owner can delete the account from the app, and a deleted account cannot be used or re-created for free minutes', async t => {
  const f = await fixture(t);
  const phone = f.device('Phone', 'ios');
  const token = (await f.connect('owner@example.test', phone)).body.token;
  const other = (await f.connect('keep@example.test', f.device('Laptop'))).body.token;
  assert.equal((await f.request('/account', { method: 'DELETE', data: { confirm: 'owner@example.test' } })).status, 401);
  assert.equal((await f.request('/account', { method: 'DELETE', token, data: {} })).body.error.code, 'confirmation_required');
  assert.equal((await f.request('/account', { method: 'DELETE', token, data: { confirm: 'wrong@example.test' } })).status, 400);
  assert.equal((await f.request('/models', { token })).status, 200);
  const deleted = await f.request('/account', { method: 'DELETE', token, data: { confirm: ' Owner@Example.test ' } });
  assert.deepEqual(deleted, { status: 200, body: { ok: true } });
  // The credential stops working at once; other accounts are untouched.
  assert.equal((await f.request('/models', { token })).status, 401);
  assert.equal((await f.request('/models', { token: other })).status, 200);
  const db = new DatabaseSync(f.usagePath, { readOnly: true });
  assert.equal(db.prepare("SELECT COUNT(*) AS count FROM login_accounts WHERE email = 'owner@example.test'").get().count, 0);
  assert.equal(db.prepare("SELECT COUNT(*) AS count FROM admin_actions WHERE action = 'account_deleted'").get().count, 1);
  db.close();
  // Signing in again starts a new account on the same device.
  assert.equal((await f.connect('owner@example.test', phone)).status, 200);
});

test('the App Review address signs in with a fixed code, sends no mail and cannot be used by anyone else', async t => {
  const f = await fixture(t, { reviewer: { email: 'AppReview@Example.test', code: '424242' } });
  const phone = f.device('Review iPhone', 'ios');
  f.advance(61_000);
  const started = await f.request('/auth/code', { data: { email: 'appreview@example.test' } });
  assert.equal(started.status, 200);
  assert.equal(f.outbox.length, 0);
  const wrong = await f.request('/auth/verify', { data: { challengeID: started.body.challengeID, code: '000000', ...phone } });
  assert.equal(wrong.status, 401);
  const ok = await f.request('/auth/verify', { data: { challengeID: started.body.challengeID, code: '424242', ...phone } });
  assert.equal(ok.status, 200);
  assert.equal((await f.request('/models', { token: ok.body.token })).status, 200);
  // The reviewer, and nobody else, is marked in the plan the apps read.
  const reviewerPlan = await f.request('/account/plan', { token: ok.body.token });
  assert.equal(reviewerPlan.status, 200);
  assert.equal(reviewerPlan.body.review, true);
  // Repeated requests are never rate limited for the reviewer, and the fixed code only works for that address.
  for (let i = 0; i < 7; i += 1) assert.equal((await f.request('/auth/code', { data: { email: 'appreview@example.test' } })).status, 200);
  const other = await f.request('/auth/code', { data: { email: 'someone@example.test' } });
  assert.equal(f.outbox.length, 1);
  const stolen = await f.request('/auth/verify', { data: { challengeID: other.body.challengeID, code: '424242', ...f.device() } });
  assert.equal(stolen.status, 401);
});

test('a full account can replace an explicitly named device and revoke tokens without crossing accounts', async t => {
  const f = await fixture(t);
  const old = f.device('Old Mac');
  const oldToken = (await f.connect('first@example.test', old)).body.token;
  const remainingDevice = f.device('Other Mac');
  const remainingToken = (await f.connect('first@example.test', remainingDevice)).body.token;
  const unrelated = f.device();
  const unrelatedToken = (await f.connect('other@example.test', unrelated)).body.token;
  const pending = await f.connect('first@example.test', f.device('New phone', 'ios'));
  assert.equal(pending.status, 409);
  assert.deepEqual(pending.body.devices.map(entry => entry.name).sort(), ['Old Mac', 'Other Mac']);
  const ticket = pending.body.ticket;
  assert.equal((await f.request('/auth/device', { data: { ticket, replaceDeviceID: unrelated.deviceID } })).status, 404);
  const replacement = await f.request('/auth/device', { data: { ticket, replaceDeviceID: old.deviceID } });
  assert.equal(replacement.status, 200);
  assert.equal((await f.request('/auth/device', { data: { ticket, replaceDeviceID: old.deviceID } })).status, 401);
  assert.equal((await f.request('/models', { token: oldToken })).status, 401);
  assert.equal((await f.request('/models', { token: unrelatedToken })).status, 200);
  assert.deepEqual((await f.request('/account/devices', { token: replacement.body.token })).body.devices
    .map(device => [device.name, device.current]), [['New phone', true], ['Other Mac', false]]);
  assert.equal((await f.request(`/account/devices/${unrelated.deviceID}`, { method: 'DELETE', token: remainingToken })).status, 404);
  assert.equal((await f.request(`/account/devices/${remainingDevice.deviceID}`, { method: 'DELETE', token: remainingToken })).status, 200);
  assert.equal((await f.request('/models', { token: remainingToken })).status, 401);
  assert.equal((await f.request('/account/devices', { token: replacement.body.token })).body.devices.length, 1);
});

test('wrong codes spend attempts, sending is throttled, codes expire, and mail failure does not enable login', async t => {
  const f = await fixture(t);
  const email = 'first@example.test';
  const form = { ...await f.challenge(email), ...f.device() };
  assert.equal((await f.request('/auth/code', { data: { email } })).status, 429);
  const wrong = form.code === '000000' ? '000001' : '000000';
  for (let attempt = 0; attempt < 5; attempt++) {
    assert.equal((await f.request('/auth/verify', { data: { ...form, code: wrong } })).status, 401);
  }
  assert.equal((await f.request('/auth/verify', { data: form })).status, 401);
  f.advance(61_000);
  const next = { ...await f.challenge(email), ...f.device() };
  f.advance(10 * 60_000);
  assert.equal((await f.request('/auth/verify', { data: next })).status, 401);

  const failed = await fixture(t, { sendCode: async () => { throw Error('local mail fixture failure'); } });
  assert.deepEqual(await failed.request('/auth/code', { data: { email } }),
    { status: 503, body: { error: { code: 'login_unavailable', message: 'Could not send the sign-in code' } } });
});

test('replacement limits are type-independent and the same installation does not occupy another place', async t => {
  const f = await fixture(t);
  const email = 'first@example.test';
  const mac = f.device();
  const login = await f.connect(email, mac);
  const db = new DatabaseSync(f.usagePath);
  t.after(() => db.close());
  const account = db.prepare('SELECT id FROM login_accounts').get().id;
  const plan = db.prepare('INSERT INTO pilot_account_plan VALUES (?, ?) ON CONFLICT(account) DO UPDATE SET plan = excluded.plan');
  plan.run(account, 'basic');
  for (let i = 0; i < 2; i++) assert.equal((await f.connect(email, f.device())).status, 200);
  f.advance(60 * 60_000);
  assert.equal((await f.connect(email, f.device())).status, 409);
  const repeat = await f.connect(email, mac);
  assert.equal(repeat.status, 200);
  assert.equal((await f.request('/models', { token: login.body.token })).status, 401);
  assert.equal((await f.request('/account/devices', { token: repeat.body.token })).body.devices.length, 3);
  plan.run(account, 'pro');
  f.advance(60 * 60_000);
  for (let i = 0; i < 5; i++) {
    // Stay under the hourly limit on sign-in codes per address.
    if (i === 3) f.advance(60 * 60_000);
    assert.equal((await f.connect(email, f.device('iPhone', 'ios'))).status, 200);
  }
  assert.equal((await f.connect(email, f.device())).status, 409);
  assert.equal((await f.request('/account/plan', { token: repeat.body.token })).body.limits.devices, 8);
});

test('a short selection can be edited within the remaining text allowance', async t => {
  const f = await fixture(t);
  const { body: { token } } = await f.connect('first@example.test', f.device());
  const db = new DatabaseSync(f.usagePath);
  const account = db.prepare('SELECT id FROM login_accounts').get().id;
  db.prepare("INSERT INTO free_allowance (scope, id, audio, text) VALUES ('account', ?, 0, 997000)").run(account);
  db.close();
  const messages = [{ role: 'system', content: 'Follow the translation instruction. '.repeat(25) },
    { role: 'user', content: 'SELECTED TEXT:\nHello!\n\nSPOKEN:\nTranslate to Ukrainian.' }];
  const send = max_tokens => f.request('/chat/completions', { token, data: { messages, max_tokens } });
  assert.equal((await send(4096)).body.error.code, 'plan_quota');
  assert.equal((await send(530)).body.choices[0].message.content, 'Вітаю!');
  assert.equal((await f.request('/account/plan', { token })).body.used.textTokens, 997_015);
  // A selection over the word limit is refused before any provider is called.
  const long = [{ role: 'user', content: `SELECTED TEXT:\n${'слово '.repeat(1001)}\n\nSPOKEN:\nкоротше` }];
  const refused = await f.request('/chat/completions', { token, data: { messages: long, max_tokens: 64 } });
  assert.deepEqual([refused.status, refused.body.error.code], [413, 'selection_too_long']);
  const cjk = [{ role: 'user', content: `SELECTED TEXT:\n${'字'.repeat(2002)}\n\nSPOKEN:\n翻译` }];
  assert.equal((await f.request('/chat/completions', { token, data: { messages: cjk, max_tokens: 64 } })).status, 413);
});

test('an earlier Mac user gets one month of Basic once per device, then returns to Free', async t => {
  const f = await fixture(t);
  const mac = { ...f.device('Old Mac'), transition: true };
  const first = await f.connect('veteran@example.test', mac);
  assert.equal(first.body.gift, true);
  const plan = async token => (await f.request('/account/plan', { token })).body;
  assert.deepEqual([(await plan(first.body.token)).plan, (await plan(first.body.token)).limits.audioSeconds], ['basic', 36000]);
  // The same device under another email, and a phone, get no second gift.
  assert.equal((await f.connect('other@example.test', mac)).body.gift, false);
  assert.equal((await f.connect('phone@example.test', { ...f.device('iPhone', 'ios'), transition: true })).body.gift, undefined);
  // A newcomer who does not report earlier use stays on Free.
  const fresh = await f.connect('new@example.test', f.device('New Mac'));
  assert.equal((await plan(fresh.body.token)).plan, 'free');
  f.advance(31 * 24 * 60 * 60_000);
  assert.equal((await plan(first.body.token)).plan, 'free');
});

test('the free allowance is one-time, follows the device to a new email and can be extended by the owner', async t => {
  const f = await fixture(t);
  const laptop = f.device();
  const first = (await f.connect('first@example.test', laptop)).body.token;
  const db = new DatabaseSync(f.usagePath);
  const account = db.prepare("SELECT id FROM login_accounts WHERE email = 'first@example.test'").get().id;
  // The account and the device have both used the whole allowance.
  for (const [scope, id] of [['account', account], ['device', laptop.deviceID.toLowerCase()]]) {
    db.prepare('INSERT INTO free_allowance (scope, id, audio, text) VALUES (?, ?, 6000, 0)').run(scope, id);
  }
  db.close();
  const plan = async token => (await f.request('/account/plan', { token })).body;
  assert.deepEqual([(await plan(first)).audioPeriod, (await plan(first)).used.audioSeconds], ['once', 6000]);

  // A new email on the same device starts with that device's used allowance, not a fresh one.
  const again = (await f.connect('second@example.test', laptop)).body.token;
  assert.equal((await plan(again)).used.audioSeconds, 6000);
  // The same new email on a device that never used the allowance does get it.
  const fresh = (await f.connect('second@example.test', f.device('Other Mac'))).body.token;
  assert.equal((await plan(fresh)).used.audioSeconds, 0);

  const admin = async (path, data) => {
    const response = await fetch(`${f.origin}/admin/api/users${path}`, { method: 'POST',
      headers: { authorization: 'Bearer test-administrator-key-only', 'content-type': 'application/json' }, body: JSON.stringify(data) });
    return { status: response.status, body: await response.json() };
  };
  assert.equal((await admin(`/${account}/allowance`, { minutes: 0, reason: 'x' })).status, 400);
  const granted = await admin(`/${account}/allowance`, { minutes: 30, reason: 'Support request' });
  assert.deepEqual([granted.status, granted.body.period, granted.body.limits.audioSeconds, granted.body.bonusAudioSeconds,
    granted.body.actions[0].action], [200, 'once', 7800, 1800, 'allowance']);
  assert.equal((await plan(first)).limits.audioSeconds, 7800);
});

test('the owner console lists users and applies plans, blocks, payments and removal', async t => {
  const app = await fixture(t);
  const first = (await app.connect('First@Example.com', app.device('Laptop', 'macos'))).body.token;
  const phone = app.device('Phone', 'ios');
  await app.connect('first@example.com', phone);
  const second = (await app.connect('second@example.com', app.device())).body.token;
  assert.equal((await app.request('/models', { token: first })).status, 200);
  assert.equal((await app.request('/models', { token: second })).status, 200);

  const admin = async (path, data) => {
    const response = await fetch(`${app.origin}/admin/api/users${path}`, {
      method: data ? 'POST' : 'GET',
      headers: { authorization: 'Bearer test-administrator-key-only', ...(data && { 'content-type': 'application/json' }) },
      body: data && JSON.stringify(data),
    });
    return { status: response.status, body: await response.json() };
  };
  assert.equal((await fetch(`${app.origin}/admin/api/users`)).status, 401);
  assert.equal((await app.request('/models', { token: first })).status, 200);

  const listed = (await admin('')).body;
  assert.equal(listed.total, 2);
  assert.deepEqual(listed.users.map(user => [user.email, user.plan, user.devices, user.blocked]).sort(),
    [['first@example.com', 'free', 2, null], ['second@example.com', 'free', 1, null]]);
  assert.equal((await admin('?query=SECOND')).body.total, 1);
  assert.equal((await admin('?query=%25')).body.total, 0);
  const account = listed.users.find(user => user.email === 'first@example.com').account;
  assert.ok(listed.users.every(user => user.created && user.lastActive));

  // A plan with an end date applies at once and falls back to free when it ends.
  const end = app.time() + 3 * 24 * 60 * 60 * 1000;
  assert.equal((await admin(`/${account}/plan`, { plan: 'unlimited', until: end })).status, 400);
  assert.equal((await admin(`/${account}/plan`, { plan: 'gold', reason: 'test' })).status, 400);
  assert.equal((await admin(`/${account}/plan`, { plan: 'pro', until: app.time() - 1, reason: 'test' })).status, 400);
  const granted = (await admin(`/${account}/plan`, { plan: 'unlimited', until: end, reason: 'Owner access' })).body;
  assert.deepEqual([granted.plan, granted.planSource, granted.planUntil], ['unlimited', 'operator', end]);
  const seen = (await app.request('/account/plan', { token: first })).body;
  assert.equal(seen.plan, 'unlimited');
  assert.deepEqual(seen.available.map(option => option.id), ['free', 'basic', 'pro']);
  app.advance(4 * 24 * 60 * 60 * 1000);
  assert.equal((await app.request('/account/plan', { token: first })).body.plan, 'free');
  assert.deepEqual((await admin(`/${account}`)).body.actions.map(entry => entry.action), ['plan_expired', 'plan']);

  // A payment is recorded and can switch the plan in the same step.
  assert.equal((await admin(`/${account}/payments`, { amountCents: 0, currency: 'USD', method: 'card' })).status, 400);
  const paid = (await admin(`/${account}/payments`, { amountCents: 599, currency: 'usd', method: 'Bank transfer',
    reference: 'INV-1', plan: 'basic', until: app.time() + 31 * 24 * 60 * 60 * 1000 })).body;
  assert.deepEqual([paid.plan, paid.planSource, paid.payments.length, paid.payments[0].amountCents, paid.payments[0].currency],
    ['basic', 'payment', 1, 599, 'USD']);
  const summary = (await admin('/summary')).body;
  assert.deepEqual([summary.accounts, summary.plans.basic, summary.plans.free, summary.blocked], [2, 1, 1, 0]);
  assert.deepEqual(summary.payments, [{ currency: 'USD', amountCents: 599, count: 1 }]);
  // A repeated submission of the same payment number is refused and changes nothing.
  assert.equal((await admin(`/${account}/payments`, { amountCents: 599, currency: 'USD', method: 'Bank transfer', reference: 'INV-1' })).status, 409);
  assert.equal((await admin(`/${account}`)).body.payments.length, 1);
  assert.equal((await admin('?sort=constructor')).status, 200);
  assert.equal((await admin(`/${account}/plan`, { plan: 'pro', until: Number.MAX_SAFE_INTEGER, reason: 'test' })).status, 400);
  // An ended plan shows as free in the console even before the account's next request.
  const other = listed.users.find(user => user.email === 'second@example.com').account;
  await admin(`/${other}/plan`, { plan: 'pro', until: app.time() + 60_000, reason: 'Short trial' });
  assert.equal((await admin(`/${other}`)).body.plan, 'pro');
  app.advance(120_000);
  assert.deepEqual([(await admin(`/${other}`)).body.plan, (await admin('/summary')).body.plans.pro], ['free', undefined]);

  // Blocking takes effect on the next request and stops new sign-ins; unblocking restores both.
  assert.equal((await admin(`/${account}/block`, {})).status, 400);
  assert.equal((await admin(`/${account}/block`, { reason: 'Abuse report' })).body.blocked, 'Abuse report');
  const refused = await app.request('/models', { token: first });
  assert.deepEqual([refused.status, refused.body.error.code], [403, 'account_blocked']);
  assert.equal((await app.request('/account/devices', { token: first })).status, 403);
  assert.equal((await app.request('/models', { token: second })).status, 200);
  assert.equal((await app.connect('first@example.com', app.device('Tablet', 'ios'))).status, 403);
  assert.equal((await admin('?status=blocked')).body.total, 1);
  assert.equal((await admin(`/${account}/unblock`, { reason: 'Resolved' })).body.blocked, null);
  assert.equal((await app.request('/models', { token: first })).status, 200);

  // A revoked device loses access; the rest of the account keeps working.
  const devices = (await admin(`/${account}`)).body.deviceList;
  const laptop = devices.find(device => device.name === 'Laptop');
  assert.equal((await admin(`/${account}/devices/${laptop.id}`, { reason: 'Lost laptop' })).body.deviceList.length, devices.length - 1);
  assert.equal((await app.request('/models', { token: first })).status, 401);
  assert.equal((await admin(`/${account}/devices/${laptop.id}`, { reason: 'Again' })).status, 404);

  // Deletion needs the email typed back; payments and the action log remain as records.
  assert.equal((await admin(`/${account}/delete`, { confirm: 'wrong@example.com', reason: 'User request' })).status, 400);
  assert.deepEqual((await admin(`/${account}/delete`, { confirm: 'first@example.com', reason: 'User request' })).body, { ok: true });
  assert.equal((await admin(`/${account}`)).status, 404);
  assert.equal((await admin('')).body.total, 1);
  const db = new DatabaseSync(app.usagePath, { readOnly: true });
  assert.equal(db.prepare('SELECT COUNT(*) AS count FROM account_payments WHERE account = ?').get(account).count, 1);
  assert.equal(db.prepare("SELECT COUNT(*) AS count FROM admin_actions WHERE account = ? AND action = 'account_deleted'").get(account).count, 1);
  assert.equal(db.prepare("SELECT COUNT(*) AS count FROM admin_actions WHERE account = ? AND reason <> '' AND action <> 'account_deleted'").get(account).count, 0);
  assert.equal(db.prepare('SELECT COUNT(*) AS count FROM login_accounts').get().count, 1);
  db.close();
  assert.equal((await admin('/unknown-account')).status, 404);
  assert.equal((await admin('/a/b/c/d')).status, 404);
});


test('Apple HTTP routes require account sign-in and verify purchase before changing shared access', async t => {
  let payload;
  const signed = 'signed-apple-http-fixture'.repeat(3);
  const appleServices = { Production: {
    verifier: {
      async verifyAndDecodeTransaction(value) { if (value !== signed) throw Error('invalid'); return payload; },
      async verifyAndDecodeNotification() { throw Error('invalid'); },
    },
    client: { async getAllSubscriptionStatuses() {
      return { data: [{ lastTransactions: [{ originalTransactionId: '1', signedTransactionInfo: signed, status: 1 }] }] };
    } },
  } };
  const f = await fixture(t, {}, { appleServices });
  assert.equal((await f.request('/billing/apple/account')).status, 401);
  const target = f.device('iPhone', 'ios');
  const token = (await f.connect('apple-owner@example.test', target)).body.token;
  const catalog = await f.request('/billing/apple/account', { token });
  assert.equal(catalog.status, 200);
  assert.equal(catalog.body.products.length, 4);
  payload = { transactionId: '1', originalTransactionId: '1', productId: catalog.body.products[0],
    appAccountToken: catalog.body.appAccountToken, type: 'Auto-Renewable Subscription', inAppOwnershipType: 'PURCHASED',
    purchaseDate: f.time(), expiresDate: f.time() + 30 * 86400_000 };
  assert.equal((await f.request('/billing/apple/transactions', { token, data: { signedTransaction: 'forged'.repeat(12) } })).status, 400);
  assert.equal((await f.request('/account/plan', { token })).body.plan, 'free');
  assert.equal((await f.request('/billing/apple/transactions', { token, data: { signedTransaction: signed } })).status, 200);
  assert.equal((await f.request('/account/plan', { token })).body.plan, 'basic');
  const other = (await f.connect('another@example.test', f.device('Other', 'ios'))).body.token;
  assert.equal((await f.request('/billing/apple/transactions', { token: other, data: { signedTransaction: signed } })).status, 409);
  assert.equal((await f.request('/billing/apple/notifications', { data: { signedPayload: 'forged'.repeat(12) } })).status, 400);
});
