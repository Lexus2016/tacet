import { plans } from './account-plans.mjs';

// Annual purchases still grant a monthly allowance, anchored to the purchase day (clamped in February).
// Річні покупки теж надають місячний пакет від дня покупки (з урахуванням короткого лютого).
export function allowancePeriod(purchased, expires, now) {
  const anchor = new Date(purchased);
  const date = new Date(now);
  const at = offset => {
    const year = anchor.getUTCFullYear(), month = anchor.getUTCMonth() + offset;
    const last = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
    return Date.UTC(year, month, Math.min(anchor.getUTCDate(), last), anchor.getUTCHours(), anchor.getUTCMinutes(), anchor.getUTCSeconds(), anchor.getUTCMilliseconds());
  };
  let offset = Math.max(0, (date.getUTCFullYear() - anchor.getUTCFullYear()) * 12 + date.getUTCMonth() - anchor.getUTCMonth());
  if (at(offset) > now) offset = Math.max(0, offset - 1);
  return { start: at(offset), end: Math.min(expires, at(offset + 1)) };
}

export function paidEntitlements(db, now) {
  db.exec(`    CREATE TABLE IF NOT EXISTS apple_subscriptions (
      environment TEXT NOT NULL, original TEXT NOT NULL, account TEXT NOT NULL, product TEXT NOT NULL,
      purchased INTEGER NOT NULL, expires INTEGER NOT NULL, active INTEGER NOT NULL, checked INTEGER NOT NULL,
      PRIMARY KEY (environment, original)) STRICT;
    CREATE TABLE IF NOT EXISTS apple_first_payment (
      account TEXT PRIMARY KEY, period TEXT NOT NULL, bonus INTEGER NOT NULL) STRICT;

    CREATE TABLE IF NOT EXISTS stripe_subscriptions (
      original TEXT PRIMARY KEY, account TEXT NOT NULL, plan TEXT NOT NULL, environment TEXT NOT NULL,
      purchased INTEGER NOT NULL, expires INTEGER NOT NULL, active INTEGER NOT NULL, invoice TEXT NOT NULL
    ) STRICT;
    CREATE INDEX IF NOT EXISTS stripe_sub_account ON stripe_subscriptions(account);
    CREATE INDEX IF NOT EXISTS apple_sub_account ON apple_subscriptions(account);
  `);
  const active = db.prepare(`SELECT * FROM (
    SELECT 'apple' AS source, environment, original, purchased, expires, account, active,
      CASE WHEN product IN ('ua.rawira.tacet.pro.monthly','ua.rawira.tacet.pro.yearly') THEN 'pro' ELSE 'basic' END AS plan
      FROM apple_subscriptions
    UNION ALL SELECT 'stripe', environment, original, purchased, expires, account, active, plan FROM stripe_subscriptions
    ) WHERE account = ? AND active = 1 AND expires > ?
    ORDER BY (environment = 'Production') DESC, (plan = 'pro') DESC, purchased ASC, original ASC LIMIT 1`);
  const state = db.prepare('SELECT plan_source FROM account_state WHERE account = ?');
  const first = db.prepare('SELECT period, bonus FROM apple_first_payment WHERE account = ?');
  function period(account) {
    if (!['apple', 'stripe'].includes(state.get(account)?.plan_source)) return undefined;
    const row = active.get(account, now());
    if (!row) return undefined;
    const value = allowancePeriod(row.purchased, row.expires, now());
    const id = `${row.source}:${row.environment}:${row.original}:${value.start}`;
    const initial = first.get(account);
    return { id, resetsAt: new Date(value.end).toISOString(), bonus: initial?.period === id ? initial.bonus : 0 };
  }
  function apply(account, device) {
    const row = active.get(account, now());
    const priorSource = state.get(account)?.plan_source;
    if (!row && !['apple', 'stripe'].includes(priorSource)) return;
    const plan = row?.plan ?? 'free';
    if (row && !first.get(account)) {
      const read = db.prepare('SELECT audio, bonus_audio AS bonus FROM free_allowance WHERE scope = ? AND id = ?');
      const free = read.get('account', account);
      const used = Math.max(free?.audio ?? 0, device ? read.get('device', device)?.audio ?? 0 : 0);
      const allowance = plans.free.audioSeconds + (free?.bonus ?? 0);
      const p = allowancePeriod(row.purchased, row.expires, now());
      db.prepare('INSERT INTO apple_first_payment VALUES (?, ?, ?)').run(account,
        `${row.source}:${row.environment}:${row.original}:${p.start}`, Math.max(0, allowance - used));
      const closeFree = db.prepare(`INSERT INTO free_allowance (scope, id, audio) VALUES (?, ?, ?)
        ON CONFLICT(scope, id) DO UPDATE SET audio = MAX(audio, excluded.audio)`);
      closeFree.run('account', account, allowance);
      if (device) closeFree.run('device', device, plans.free.audioSeconds);
    }
    db.prepare(`INSERT INTO pilot_account_plan VALUES (?, ?) ON CONFLICT(account) DO UPDATE SET plan = excluded.plan`).run(account, plan);
    db.prepare(`INSERT OR IGNORE INTO account_state (account, created, last_active) VALUES (?, ?, ?)`).run(account, now(), now());
    db.prepare('UPDATE account_state SET plan_source = ?, plan_until = ? WHERE account = ?').run(row?.source ?? 'default', row?.expires ?? null, account);
  }
  function refresh(account) {
    db.exec('BEGIN IMMEDIATE');
    try { apply(account); db.exec('COMMIT'); }
    catch (error) { db.exec('ROLLBACK'); throw error; }
  }
  return { apply, period, refresh };
}
