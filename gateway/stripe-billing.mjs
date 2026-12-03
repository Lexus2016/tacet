import Stripe from 'stripe';
import { capturePaidInvoice } from './measurement.mjs';
import { randomUUID } from 'node:crypto';
import { DatabaseSync } from 'node:sqlite';
import { plans } from './account-plans.mjs';
import { paidEntitlements } from './paid-entitlements.mjs';
import { GatewayError } from './routing.mjs';

const periods = ['basic_month', 'basic_year', 'pro_month', 'pro_year'];
const returnUrl = 'https://lexus2016.github.io/tacet/billing.html';
const checkoutIcon = { type: 'url', url: 'https://lexus2016.github.io/tacet/media/app-icon.png' };
const conflict = () => new GatewayError(409, 'subscription_exists', 'Check your existing subscription before starting another purchase.');
const failed = () => new GatewayError(503, 'billing_unavailable', 'Billing is temporarily unavailable.');
const id = object => typeof object === 'string' ? object : object?.id;

export function stripeSettings(env) {
  if (!Object.keys(env).some(key => key.startsWith('TACET_STRIPE_'))) return;
  const key = env.TACET_STRIPE_KEY;
  const prices = Object.fromEntries(periods.map(term => [term, env['TACET_STRIPE_' + term.toUpperCase()]]));
  const secret = env.TACET_STRIPE_WEBHOOK_SECRET;
  const portalConfiguration = env.TACET_STRIPE_PORTAL_CONFIGURATION;
  if ((key?.includes('_live_') || portalConfiguration != null) && !/^bpc_[a-zA-Z0-9]+$/.test(portalConfiguration)) {
    throw new TypeError('Tacet portal configuration required / Потрібна конфігурація кабінету Tacet');
  }
  if (!/^(sk|rk|rkcs)_(live|test)_/.test(key) || !secret?.startsWith('whsec_') ||
      !Object.values(prices).every(value => /^price_[a-zA-Z0-9]+$/.test(value)) || new Set(Object.values(prices)).size !== 4) {
    throw new TypeError('Incomplete Stripe billing settings / Неповні параметри Stripe');
  }
  return { api: new Stripe(key, { timeout: 9000, maxNetworkRetries: 1 }), prices, secret, portalConfiguration, live: key.includes('_live_') };
}

export function openStripeBilling({ path, settings, now = Date.now }) {
  if (!settings) return;
  const { api, secret, prices, live } = settings;
  const db = new DatabaseSync(path);
  const entitlement = paidEntitlements(db, now);
  const environment = live ? 'Production' : 'Sandbox';
  db.exec(`PRAGMA busy_timeout=3000;
    CREATE TABLE IF NOT EXISTS stripe_customers (
      account TEXT PRIMARY KEY, customer TEXT UNIQUE, attempt TEXT NOT NULL, session TEXT, term TEXT, device TEXT
    ) STRICT;
    CREATE TABLE IF NOT EXISTS stripe_events (id TEXT PRIMARY KEY) STRICT;
    CREATE TABLE IF NOT EXISTS stripe_environment (singleton INTEGER PRIMARY KEY CHECK(singleton=1), live INTEGER NOT NULL) STRICT;`);
  db.prepare('INSERT OR IGNORE INTO stripe_environment VALUES (1, ?)').run(Number(live));
  if (db.prepare('SELECT live FROM stripe_environment').get().live !== Number(live)) throw Error('Use separate Stripe test and live databases');
  const row = db.prepare('SELECT * FROM stripe_customers WHERE account = ?');
  const owner = db.prepare('SELECT * FROM stripe_customers WHERE customer = ?');
  const exists = db.prepare('SELECT 1 FROM login_accounts WHERE id = ?');
  const state = db.prepare('SELECT plan_source FROM account_state WHERE account = ?');
  const locks = new Map();
  async function serialized(account, work) {
    const job = (locks.get(account) ?? Promise.resolve()).catch(() => {}).then(work);
    locks.set(account, job);
    try { return await job; } finally { if (locks.get(account) === job) locks.delete(account); }
  }
  function options(client) {
    if (!client.managed || client.platform !== 'macos') return;
    const source = state.get(client.account)?.plan_source;
    return { checkout: source !== 'apple' && source !== 'stripe', portal: Boolean(row.get(client.account)?.customer) };
  }
  async function session(client, term, portal) {
    if (client.platform !== 'macos' || !client.managed) throw new GatewayError(403, 'mac_required', 'Mac sign-in required.');
    return serialized(client.account, async () => {
      if (!exists.get(client.account)) throw conflict();
      if (portal) {
        const customer = row.get(client.account)?.customer;
        if (!customer) throw conflict();
        return api.billingPortal.sessions.create({ customer, configuration: settings.portalConfiguration, return_url: returnUrl });
      }
      if (!periods.includes(term)) throw new GatewayError(400, 'invalid_plan', 'Unknown subscription.');
      if (!options(client).checkout) throw conflict();
      const [plan, interval] = term.split('_');
      const price = await api.prices.retrieve(prices[term]);
      if (!price.active || price.livemode !== live || price.currency !== 'usd' || price.recurring?.interval !== interval ||
          price.recurring.interval_count !== 1 || price.unit_amount !== plans[plan][interval === 'year' ? 'yearlyCents' : 'priceCents']) throw failed();
      db.prepare('INSERT OR IGNORE INTO stripe_customers(account,attempt,device) VALUES (?,?,?)').run(client.account, randomUUID(), client.device);
      const record = row.get(client.account);
      const customer = record.customer ?? (await api.customers.create({ metadata: { tacet_account: client.account } },
        { idempotencyKey: 'tacet-customer-' + record.attempt })).id;
      db.prepare('UPDATE stripe_customers SET customer=? WHERE account=?').run(customer, client.account);
      const subs = await api.subscriptions.list({ customer, status: 'all', limit: 100 });
      if (subs.has_more || subs.data.some(sub => !['incomplete_expired','canceled'].includes(sub.status))) throw conflict();
      if (record.session) {
        const old = await api.checkout.sessions.retrieve(record.session);
        if (old.status === 'open' && record.term === term) return old;
        if (old.status === 'open') await api.checkout.sessions.expire(old.id);
        db.prepare('UPDATE stripe_customers SET attempt=?, session=NULL WHERE account=?').run(randomUUID(), client.account);
      }
      const current = row.get(client.account);
      const result = await api.checkout.sessions.create({
        integration_identifier: 'tacet_mac_' + current.attempt.replaceAll('-', '').slice(0, 8).replace(/[0-9]/g, n => String.fromCharCode(97 + Number(n))),
        branding_settings: { display_name: 'Tacet', icon: checkoutIcon, logo: checkoutIcon, button_color: '#22352e' },
        mode: 'subscription', customer, client_reference_id: client.account, line_items: [{ price: price.id, quantity: 1 }],
        subscription_data: { metadata: { tacet_account: client.account } },
        success_url: returnUrl, cancel_url: returnUrl,
      }, { idempotencyKey: 'tacet-checkout-' + current.attempt });
      db.prepare('UPDATE stripe_customers SET session=?,term=?,device=? WHERE account=?').run(result.id, term, client.device, client.account);
      return result;
    });
  }
  async function paymentState(invoiceId) {
    const invoice = await api.invoices.retrieve(invoiceId);
    if (invoice.status !== 'paid' || invoice.amount_paid <= 0) return { invoice, paid: false };
    const payments = await api.invoicePayments.list({ invoice: invoice.id, status: 'paid', limit: 100 });
    if (payments.has_more) throw failed();
    let retained = 0;
    for (const item of payments.data) {
      const payment = item.payment;
      let chargeId = id(payment.charge);
      if (payment.type === 'payment_intent') chargeId = id((await api.paymentIntents.retrieve(id(payment.payment_intent))).latest_charge);
      if (!chargeId) continue;
      const charge = await api.charges.retrieve(chargeId);
      if (charge.paid && !charge.disputed) retained += Math.min(item.amount_paid, charge.amount - charge.amount_refunded);
    }
    return { invoice, paid: retained > 0 };
  }
  async function sync(customer, subId) {
    const sub = await api.subscriptions.retrieve(subId);
    if (id(sub.customer) !== customer.customer || sub.livemode !== live || sub.metadata?.tacet_account !== customer.account) return;
    const item = sub.items.data[0];
    const term = periods.find(key => prices[key] === id(item?.price));
    const old = db.prepare('SELECT * FROM stripe_subscriptions WHERE original=?').get(subId);
    if (!term && !old) return;
    const overdue = sub.status === 'past_due';
    const invoiceId = overdue ? old?.invoice : id(sub.latest_invoice);
    const payment = invoiceId && await paymentState(invoiceId);
    let expires = (item?.current_period_end ?? 0) * 1000;
    let purchased = (item?.current_period_start ?? 0) * 1000;
    if (overdue && old) {
      const retryAnchor = item.current_period_start * 1000;

      // Anchor retries to the unpaid period's start. / Відлік повторних спроб від початку неоплаченого періоду.
      expires = old.expires >= retryAnchor ? retryAnchor + 3 * 86400_000 : old.expires;
      purchased = old.purchased;
    }
    const active = Boolean(term && sub.items.data.length === 1 && item.quantity === 1 && payment?.paid &&
      (sub.status === 'active' || overdue && old) && expires > now());
    if (!exists.get(customer.account)) return;
    db.exec('BEGIN IMMEDIATE');
    try {
      db.prepare('INSERT OR REPLACE INTO stripe_subscriptions VALUES (?,?,?,?,?,?,?,?)')
        .run(subId, customer.account, overdue && old ? old.plan : term?.split('_')[0] ?? old.plan, environment,
          purchased, expires, Number(active), invoiceId ?? '');
      if (live && payment?.paid) {
        const inv = payment.invoice;
        db.prepare(`INSERT INTO account_payments(account,time,amount_cents,currency,method,reference,note,recorded)
          SELECT ?,?,?,?,'Stripe',?,'',? WHERE NOT EXISTS (SELECT 1 FROM account_payments WHERE reference=?)`)
          .run(customer.account, inv.status_transitions.paid_at * 1000, inv.amount_paid, inv.currency.toUpperCase(), 'stripe:' + inv.id, now(), 'stripe:' + inv.id);
      }
      entitlement.apply(customer.account, customer.device);
      if (payment?.paid) capturePaidInvoice(db,customer.account,payment.invoice,live,now());
      db.exec('COMMIT');
    } catch (error) { db.exec('ROLLBACK'); throw error; }
  }
  async function removeAccount(account, erase) {
    return serialized(account, async () => {
      const record = row.get(account);
      if (record?.session) {
        const session = await api.checkout.sessions.retrieve(record.session);
        if (session.status === 'open') await api.checkout.sessions.expire(session.id);
      }
      if (record?.customer) {
        for await (const sub of api.subscriptions.list({customer: record.customer, status: 'all', limit: 100})) {
          if (sub.metadata?.tacet_account === account && !['canceled', 'incomplete_expired'].includes(sub.status)) {
            await api.subscriptions.cancel(sub.id, { prorate: false, invoice_now: false });
          }
        }
      }
      const result = erase();
      db.prepare('DELETE FROM stripe_customers WHERE account=?').run(account);
      return result;
    });
  }

  async function recordRefunds(customer, charge) {
    if (!live) return;
    for await (const refund of api.refunds.list({ charge, limit: 100 })) {
      if (refund.status !== 'succeeded') continue;
      const ref = 'stripe:' + refund.id;
      db.prepare(`INSERT INTO account_payments(account,time,amount_cents,currency,method,reference,note,recorded)
        SELECT ?,?,?,?,'Stripe',?,'',? WHERE NOT EXISTS (SELECT 1 FROM account_payments WHERE reference=?)`)
        .run(customer.account, refund.created * 1000, -refund.amount, refund.currency.toUpperCase(), ref, now(), ref);
    }
  }
  async function notification(raw, signature) {
    let event;
    try { event = api.webhooks.constructEvent(raw, signature, secret); }
    catch { throw new GatewayError(400, 'invalid_signature', 'Invalid Stripe signature.'); }
    if (event.livemode !== live) throw new GatewayError(400, 'invalid_environment', 'Wrong Stripe environment.');
    if (!/^(checkout\.session\.|invoice\.|customer\.subscription\.|charge\.refunded$|charge\.dispute\.|credit_note\.)/.test(event.type)) return;
    const obj = event.data.object;
    let customerId = id(obj.customer);
    if (!customerId && obj.charge) customerId = id((await api.charges.retrieve(id(obj.charge))).customer);
    const customer = customerId && owner.get(customerId);
    if (!customer || !exists.get(customer.account)) return;
    await serialized(customer.account, async () => {
      if (db.prepare('SELECT 1 FROM stripe_events WHERE id=?').get(event.id)) return;
      const subId = obj.object === 'subscription' ? obj.id : id(obj.subscription) ?? id(obj.parent?.subscription_details?.subscription);
      if (subId) await sync(customer, subId);
      else {
        const subs = await api.subscriptions.list({ customer: customerId, status: 'all', limit: 100 });
        if (subs.has_more) throw failed();
        for (const sub of subs.data) await sync(customer, sub.id);
      }
      if (event.type === 'charge.refunded') await recordRefunds(customer, obj.id);
      db.prepare('INSERT OR IGNORE INTO stripe_events VALUES (?)').run(event.id);
    });
  }
  return { options, session, notification, removeAccount, period: entitlement.period, refresh: entitlement.refresh, close: () => db.close() };
}
