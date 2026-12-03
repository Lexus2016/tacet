import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import Stripe from 'stripe';
import { openAccountPlans } from './account-plans.mjs';
import { openStripeBilling, stripeSettings } from './stripe-billing.mjs';

test('Stripe catalog configuration fails on incomplete or duplicate prices', () => {
  const live = { TACET_STRIPE_KEY: 'rk_live_fixture', TACET_STRIPE_WEBHOOK_SECRET: 'whsec_fixture',
    TACET_STRIPE_BASIC_MONTH: 'price_1', TACET_STRIPE_BASIC_YEAR: 'price_2',
    TACET_STRIPE_PRO_MONTH: 'price_3', TACET_STRIPE_PRO_YEAR: 'price_4' };
  assert.throws(() => stripeSettings(live), /portal configuration/);
  assert.equal(stripeSettings({...live, TACET_STRIPE_PORTAL_CONFIGURATION: 'bpc_tacet'}).portalConfiguration, 'bpc_tacet');
  assert.equal(stripeSettings({}), undefined);
  assert.throws(() => stripeSettings({TACET_STRIPE_KEY:'sk_test_dummy'}));
});

test('Verified Stripe state, repeated delivery, cross-store expiry, retry grace and full refund', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'tacet-billing-'));
  const path = join(dir, 'state.sqlite');
  let time = Date.UTC(2026, 0, 31, 13);
  const start = time / 1000, end = Date.UTC(2026, 1, 28, 13) / 1000;
  let billing;
  const plans = openAccountPlans({path, managed:true, now:()=>time, subscriptionPeriod: account => billing.period(account)});
  const db = new DatabaseSync(path);
  db.exec(`CREATE TABLE login_accounts(id TEXT PRIMARY KEY);
    CREATE TABLE account_state(account TEXT PRIMARY KEY, created INTEGER, last_active INTEGER, plan_source TEXT, plan_until INTEGER);
    CREATE TABLE account_payments(account TEXT, time INTEGER, amount_cents INTEGER, currency TEXT, method TEXT, reference TEXT, note TEXT, recorded INTEGER);
    INSERT INTO login_accounts VALUES ('owner')`);
  const user = {account:'owner',device:'dev',managed:true,platform:'macos'};
  const prices = {basic_month:'price_basic'};
  const secret = 'whsec_unit_test';
  const client = new Stripe('sk_test_fixture');
  const sub = { id:'sub',customer:'cus',metadata:{tacet_account:'owner'},livemode:true,status:'active',latest_invoice:'in1',
    items:{data:[{price:'price_basic',quantity:1,current_period_start:start,current_period_end:end}]} };
  const charge = {id:'ch1',paid:true,disputed:false,amount:499,amount_refunded:0};
  const api = {webhooks:client.webhooks,subscriptions:{retrieve:async()=>sub,list:async()=>({data:[sub]})},
    invoices:{retrieve:async()=>({id:'in1',status:'paid',amount_paid:499,currency:'usd',status_transitions:{paid_at:start}})},
    invoicePayments:{list:async()=>({data:[{amount_paid:499,payment:{type:'charge',charge:'ch1'}}]})},charges:{retrieve:async()=>charge},
    refunds:{list:async function*(){ yield {id:'re1',status:'succeeded',currency:'usd',amount:charge.amount_refunded,created:start}; }}};
  api.billingPortal = {sessions: {create: async params => params}};
  billing=openStripeBilling({path,settings:{api,prices,secret,live:true,portalConfiguration:'bpc_tacet'},now:()=>time});
  t.after(async()=>{billing.close(); plans.close(); db.close(); await rm(dir,{recursive:true,force:true});});
  db.prepare('INSERT INTO stripe_customers(account,customer,attempt,device) VALUES (?,?,?,?)').run('owner','cus','attempt','dev');
  const portal = await billing.session(user, null, true);
  assert.equal(portal.customer, 'cus');
  assert.equal(portal.configuration, 'bpc_tacet');
  async function event(key, type='customer.subscription.updated', object={object:'subscription',id:'sub',customer:'cus'}) {
    const body=JSON.stringify({id:key,type,livemode:true,data:{object}});
    await billing.notification(Buffer.from(body),client.webhooks.generateTestHeaderString({payload:body,secret}));
  }
  await assert.rejects(billing.notification(Buffer.from('{}'),'invalid'));
  await Promise.all([event('paid'),event('paid')]);
  assert.equal(plans.get(user).limits.audioSeconds,42000);
  assert.equal(billing.options({...user,platform:'ios'}),undefined);
  assert.equal(db.prepare('SELECT count(*) n FROM account_payments').get().n,1);
  db.prepare('INSERT INTO apple_subscriptions VALUES (?,?,?,?,?,?,?,?)')
    .run('Production','other','owner','ua.rawira.tacet.pro.monthly',time,time+86400000,1,time);
  billing.refresh('owner');
  assert.equal(plans.get(user).plan,'pro');
  time+=86400001; billing.refresh('owner');
  assert.equal(plans.get(user).plan,'basic');
  const item = sub.items.data[0];
  item.current_period_start=end; item.current_period_end=end+31*86400;
  sub.status='past_due'; sub.latest_invoice='unpaid';
  time=end*1000+60000;
  await event('retry1'); await event('retry2');
  assert.equal(plans.get(user).plan,'basic');
  assert.equal(db.prepare('SELECT expires FROM stripe_subscriptions').get().expires,(end+3*86400)*1000);
  time=(end+3*86400)*1000+1;
  await event('retry3'); assert.equal(plans.get(user).plan,'free');
  time=start*1000+10000; item.current_period_start=start; item.current_period_end=end;
  sub.status='active'; sub.latest_invoice='in1';
  charge.amount_refunded=100; await event('part'); assert.equal(plans.get(user).plan,'pro');
  time+=86400001; billing.refresh('owner'); assert.equal(plans.get(user).plan,'basic');
  charge.amount_refunded=499; await event('refund','charge.refunded',{id:'ch1',object:'charge',customer:'cus'});
  assert.equal(plans.get(user).plan,'free');
  assert.equal(db.prepare('SELECT SUM(amount_cents) AS net FROM account_payments').get().net,0);
});
