import Stripe from 'stripe';
import assert from 'node:assert/strict';
import { plans } from './account-plans.mjs';

// Provision only Tacet-owned objects. / Створюємо лише об’єкти Tacet.
const key = process.env.TACET_STRIPE_KEY;
const expectedAccount = process.argv[2];
assert.match(expectedAccount ?? '', /^acct_[a-zA-Z0-9]+$/, 'Expected Stripe account ID required');
assert.match(key ?? '', /^(rk|sk)_live_/, 'Live deployment key required');
const stripe = new Stripe(key, {maxNetworkRetries: 2, timeout: 10000});
const account = await stripe.accounts.retrieve();
assert.equal(account.id, expectedAccount);
assert.ok(account.charges_enabled, 'Merchant cannot accept payments');

const result = {};
const catalog = [
  {tier: 'basic', name: 'Tacet Basic', productId: 'prod_VizYP0n3JjeOkU'},
  {tier: 'pro', name: 'Tacet Pro', productId: 'prod_VizZUpP7ZwiBL7'}
];
for (const {tier, name, productId} of catalog) {
  const product = await stripe.products.retrieve(productId);
  assert.ok(product.active && product.livemode && product.metadata.app === 'tacet' &&
    product.name === name && product.statement_descriptor === 'TACET', 'Unexpected product ' + productId);
  const listed = await stripe.prices.list({product: productId, active: true, limit: 100});
  assert.ok(!listed.has_more, 'Too many prices on ' + productId);
  for (const interval of ['month', 'year']) {
    const amount = interval === 'month' ? plans[tier].priceCents : plans[tier].yearlyCents;
    const matches = listed.data.filter(price => price.livemode && price.currency === 'usd' &&
      price.unit_amount === amount && price.recurring?.interval === interval &&
      price.recurring.interval_count === 1 && price.recurring.usage_type === 'licensed');
    assert.equal(matches.length, 1, 'Expected one matching price for ' + tier + ' ' + interval);
    result['TACET_STRIPE_' + tier.toUpperCase() + '_' + interval.toUpperCase()] = matches[0].id;
  }
}
const configurations = [];
for await (const config of stripe.billingPortal.configurations.list({active: true, limit: 100})) {
  if (config.metadata?.app === 'tacet' && config.metadata?.purpose === 'mac_v1') configurations.push(config);
}
assert.ok(configurations.length <= 1, 'Multiple Tacet billing portals');
const selected = configurations[0] ?? await stripe.billingPortal.configurations.create({
  business_profile: {headline: 'Tacet'},
  features: {invoice_history: {enabled: true}, payment_method_update: {enabled: true},
    subscription_cancel: {enabled: true, mode: 'at_period_end'}, subscription_update: {enabled: false}},
  metadata: {app: 'tacet', purpose: 'mac_v1'}
}, {idempotencyKey: 'tacet-mac-portal-v1'});
const portal = await stripe.billingPortal.configurations.retrieve(selected.id);
assert.ok(portal.active && portal.livemode && !portal.is_default && portal.business_profile.headline === 'Tacet' &&
  portal.features.invoice_history.enabled && portal.features.payment_method_update.enabled &&
  portal.features.subscription_cancel.enabled && portal.features.subscription_cancel.mode === 'at_period_end' &&
  !portal.features.subscription_update.enabled, 'Unexpected billing portal settings');
result.TACET_STRIPE_PORTAL_CONFIGURATION = portal.id;
console.log(JSON.stringify(result, null, 2));
