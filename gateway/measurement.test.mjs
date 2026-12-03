import assert from 'node:assert/strict';
import { test } from 'node:test';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { randomUUID } from 'node:crypto';
import { openMeasurement, capturePaidInvoice, eraseMeasurement, metaSettings, consentVersion } from './measurement.mjs';

const day = 86400_000;
function fixture(t, outcomes = []) {
  const dir=mkdtempSync(join(tmpdir(),'tacet-measurement-')), path=join(dir,'test.sqlite');
  let time=Date.now();
  const db=new DatabaseSync(path);
  db.exec(`CREATE TABLE login_accounts(id TEXT PRIMARY KEY,email TEXT); CREATE TABLE login_registrations(account TEXT PRIMARY KEY,device TEXT,created INTEGER,review INTEGER); CREATE TABLE login_devices(account TEXT,id TEXT);`);
  db.prepare('INSERT INTO login_accounts VALUES (?,?)').run('acct-test','synthetic@example.invalid');
  db.prepare('INSERT INTO login_accounts VALUES (?,?)').run('acct-other','other@example.invalid');
  const client={account:'acct-test',device:randomUUID(),platform:'macos',managed:true};
  db.prepare('INSERT INTO login_devices VALUES (?,?)').run(client.account,client.device);
  db.prepare('INSERT INTO login_registrations VALUES (?,?,?,0)').run(client.account,client.device,time);
  const sent=[];
  const m=openMeasurement({path,settings:{token:'synthetic-test-token',dataset:'123456789'},now:()=>time,
    fetchMeta:async(url,request)=>{
      sent.push({url,request,body:JSON.parse(request.body)});
      const next=outcomes.shift();
      if(next instanceof Error) throw next;
      return Response.json(next?.body ?? {events_received:1},{status:next?.status ?? 200});
    }});
  const input={installationID:randomUUID(),grantID:randomUUID(),consent:true,version:consentVersion,firstOpen:time-1000,isNew:true};
  t.after(async()=>{ await m.close(); db.close(); rmSync(dir,{recursive:true,force:true}); });
  return {m,db,client,input,sent, now:()=>time,advance:ms=>{time+=ms;}};
}
test('configuration is optional and rejects incomplete credentials',()=>{
  assert.equal(metaSettings({}),undefined);
  assert.throws(()=>metaSettings({TACET_META_CAPI_TOKEN:'short'}));
  assert.equal(metaSettings({TACET_META_CAPI_TOKEN:'a'.repeat(30),TACET_META_DATASET_ID:'123456789'}).dataset,'123456789');
});
test('default refusal and old installations produce no launch or registration',async t=>{
  const f=fixture(t);
  f.m.install(f.client,{...f.input,consent:false});
  f.advance(180000); await f.m.drain(); assert.equal(f.sent.length,0);
  f.m.install(f.client,{...f.input,consent:true});
  f.m.install(f.client,{...f.input,consent:false});
  f.advance(180000); await f.m.drain(); assert.equal(f.sent.length,0);
  const g=fixture(t); g.m.install(g.client,{...g.input,isNew:false});
  g.advance(180000); await g.m.drain(); assert.equal(g.sent.length,0);
});
test('stable IDs survive duplicate launch and keep actual first-open time',async t=>{
  const f=fixture(t); f.m.install(f.client,f.input); f.m.install(f.client,{...f.input,firstOpen:f.now()});
  f.advance(601000); await f.m.drain();
  assert.deepEqual(f.sent.map(x=>x.body.data[0].event_name).sort(),['CompleteRegistration','FirstLaunch']);
  const first=f.sent.find(x=>x.body.data[0].event_name==='FirstLaunch').body.data[0];
  assert.equal(first.event_time,Math.floor(f.input.firstOpen/1000)); assert.equal(first.action_source,'other');
  f.m.install(f.client,f.input); f.advance(601000); await f.m.drain(); assert.equal(f.sent.length,2);
  assert(!JSON.stringify(f.sent).includes('synthetic@example.invalid'));
  assert(f.sent.every(x=>!Object.hasOwn(x.body,'test_event_code')));
});
test('bridge requires native consent, is bound and single-use; poll exposes no attribution',async t=>{
  const f=fixture(t); f.m.install(f.client,f.input);
  const bridge=f.m.bridge(f.client,{installationID:f.input.installationID,locale:'uk'});
  assert.match(bridge.url,/\/uk\/connect.html#/); const nonce=bridge.url.split('#')[1];
  const visitorID=randomUUID();
  const data={nonce,visitorID,consent:true,version:consentVersion,attribution:{fbc:'fb.1.'+f.now()+'.realClick',utm_campaign:'123'}};
  assert.throws(()=>f.m.bridge({...f.client,account:'acct-other'},{installationID:f.input.installationID}));
  assert.deepEqual(f.m.claim(data,'Synthetic browser'),{ok:true,connected:true,attributed:true});
  assert.deepEqual(f.m.status(f.client,f.input),{connected:true});
  assert.deepEqual(f.m.claim({...data,visitorID:randomUUID()}),{ok:true,connected:false});
  f.advance(1000); await f.m.drain();
  assert(f.sent.every(x=>x.body.data[0].user_data.fbc===data.attribution.fbc));
  assert.equal(f.db.prepare('SELECT count(*) n FROM measurement_nonces').get().n,0);
  assert.throws(()=>f.m.install({...f.client,account:'acct-other'},f.input));
});
test('refused/expired handoff cannot link attribution or leak account data',async t=>{
  const f=fixture(t); f.m.install(f.client,f.input);
  let url=f.m.bridge(f.client,{installationID:f.input.installationID}).url;
  assert.deepEqual(f.m.claim({nonce:url.split('#')[1],visitorID:randomUUID(),consent:false,version:consentVersion}),{ok:true,connected:false});
  assert.deepEqual(f.m.status(f.client,f.input),{connected:false});
  url=f.m.bridge(f.client,{installationID:f.input.installationID}).url; f.advance(600001);
  assert.deepEqual(f.m.claim({nonce:url.split('#')[1],visitorID:randomUUID(),consent:true,version:consentVersion}),{ok:true,connected:false});
  assert.deepEqual(f.m.status(f.client,f.input),{connected:false});
});
test('retries preserve event IDs; configuration faults pause and old events expire',async t=>{
  const f=fixture(t,[new Error('offline'),{status:429},{status:400,body:{error:{code:100}}}]);
  f.db.prepare('DELETE FROM login_registrations').run();
  f.m.install(f.client,f.input); f.advance(601000); await f.m.drain();
  f.advance(31000); await f.m.drain(); f.advance(61000); await f.m.drain();
  assert.equal(new Set(f.sent.map(x=>x.body.data[0].event_id)).size,1);
  assert.equal(f.db.prepare('SELECT state FROM measurement_outbox').get().state,'pending');
  f.advance(8*day); await f.m.drain(); assert.equal(f.sent.length,3);
  assert.equal(f.db.prepare('SELECT state FROM measurement_outbox').get().state,'expired');
  const g=fixture(t); g.m.install(g.client,{...g.input,firstOpen:g.now()-8*day});
  g.advance(180000); await g.m.drain(); assert.equal(g.sent.length,0);
});
test('website validates consent, source and click IDs; revoke cancels native and website queue',async t=>{
  const f=fixture(t); const visitorID=randomUUID();
  const input={visitorID,eventID:randomUUID(),consent:true,version:consentVersion,name:'MacDownloadClick',page:'https://lexus2016.github.io/tacet/uk/',attribution:{}};
  assert.throws(()=>f.m.website({...input,consent:false}));
  assert.throws(()=>f.m.website({...input,page:'https://evil.invalid/tacet/uk/'}));
  f.m.website(input); f.m.website(input);
  f.m.install(f.client,f.input); const url=f.m.bridge(f.client,{installationID:f.input.installationID}).url;
  f.m.claim({nonce:url.split('#')[1],visitorID,consent:true,version:consentVersion}); f.m.revoke({visitorID});
  await f.m.drain(); assert.equal(f.sent.length,0); assert.deepEqual(f.m.status(f.client,f.input),{connected:false});
  assert.equal(f.db.prepare('SELECT count(*) n FROM measurement_outbox WHERE payload IS NOT NULL').get().n,0);
});
test('verified live invoices are deduplicated and renewal source is truthful',async t=>{
  const f=fixture(t); f.m.install(f.client,f.input); f.advance(2000);
  const invoice={id:'in_synthetic',status_transitions:{paid_at:Math.floor(f.now()/1000)},amount_paid:499,currency:'usd',billing_reason:'subscription_create'};
  f.db.exec('BEGIN'); capturePaidInvoice(f.db,f.client.account,invoice,true,f.now()); capturePaidInvoice(f.db,f.client.account,invoice,true,f.now()); f.db.exec('COMMIT');
  capturePaidInvoice(f.db,f.client.account,{...invoice,id:'in_renew',billing_reason:'subscription_cycle'},true,f.now());
  capturePaidInvoice(f.db,f.client.account,{...invoice,id:'in_sandbox'},false,f.now());
  capturePaidInvoice(f.db,f.client.account,{...invoice,id:'in_free',amount_paid:0},true,f.now());
  capturePaidInvoice(f.db,f.client.account,{...invoice,id:'in_old',status_transitions:{paid_at:Math.floor((f.now()-10000)/1000)}},true,f.now());
  await f.m.drain(); const purchases=f.sent.map(x=>x.body.data[0]).filter(x=>x.event_name==='Purchase');
  assert.equal(purchases.length,2); assert.equal(purchases[0].custom_data.value,4.99);
  assert.equal(purchases.find(x=>x.custom_data.subscription_renewal).action_source,'system_generated');
  f.m.install(f.client,{...f.input,consent:false}); capturePaidInvoice(f.db,f.client.account,{...invoice,id:'in_revoked'},true,f.now());
  assert.equal(f.db.prepare("SELECT count(*) n FROM measurement_outbox WHERE id='tacet-purchase:in_revoked'").get().n,0);
});
test('deletion removes installation, pending events and nonce; rate limits are bounded',t=>{
  const f=fixture(t); f.m.install(f.client,f.input); f.m.bridge(f.client,{installationID:f.input.installationID});
  eraseMeasurement(f.db,f.client.account);
  for(const name of ['measurement_installations','measurement_nonces','measurement_outbox']) assert.equal(f.db.prepare('SELECT count(*) n FROM '+name).get().n,0);
  for(let n=0;n<80;n++) f.m.rate('test-source'); assert.throws(()=>f.m.rate('test-source'),e=>e.status===429);
});

test('withdrawal cannot be undone by native heartbeat; only a new explicit grant works',t=>{
  const f=fixture(t), visitorID=randomUUID();
  f.m.install(f.client,f.input);const url=f.m.bridge(f.client,{installationID:f.input.installationID}).url;
  f.m.claim({nonce:url.split('#')[1],visitorID,consent:true,version:consentVersion});
  f.m.revoke({visitorID});
  assert.equal(f.m.install(f.client,f.input).consent,false);
  assert.equal(f.m.install(f.client,{...f.input,grantID:randomUUID()}).consent,true);
});
test('rate-limit rejects do not consume other sources allowance or block withdrawal',t=>{
  const f=fixture(t);
  for(let n=0;n<1001;n++) {try {f.m.rate('abusive');} catch {}}
  assert.doesNotThrow(()=>f.m.rate('another'));
  assert.doesNotThrow(()=>f.m.rate('abusive',true));
});
test('expired browser data detaches from active app and does not kill future payments',async t=>{
  const f=fixture(t), visitorID=randomUUID();
  f.m.install(f.client,f.input);const url=f.m.bridge(f.client,{installationID:f.input.installationID}).url;
  f.m.claim({nonce:url.split('#')[1],visitorID,consent:true,version:consentVersion,attribution:{fbc:'fb.1.'+f.now()+'.click'}});
  f.advance(31*day);f.m.install(f.client,f.input);await f.m.drain();f.advance(2000);
  capturePaidInvoice(f.db,f.client.account,{id:'in_later',status_transitions:{paid_at:Math.floor(f.now()/1000)},amount_paid:499,currency:'usd',billing_reason:'subscription_cycle'},true,f.now());
  await f.m.drain();assert.equal(f.sent.length,1);assert.equal(f.sent[0].body.data[0].event_name,'Purchase');
  assert.equal(f.sent[0].body.data[0].user_data.fbc,undefined);
});
test('auth failures pause the queue without erasing payload; old heartbeat defers until refreshed',async t=>{
  const f=fixture(t,[{status:401,body:{error:{code:190}}}]);
  f.m.install(f.client,f.input);f.advance(601000);await f.m.drain();
  assert.equal(f.sent.length,1);assert.equal(f.db.prepare("SELECT count(*) n FROM measurement_outbox WHERE state='pending' AND payload IS NOT NULL").get().n,2);
  f.advance(day);await f.m.drain();assert.equal(f.sent.length,1);
  f.m.install(f.client,f.input);f.advance(3601000);await f.m.drain();assert.equal(f.sent.length,3);
});
test('withdrawal survives 30-day garbage collection and shared browsers survive account deletion',async t=>{
  const f=fixture(t),visitorID=randomUUID();
  f.m.install(f.client,f.input);const url=f.m.bridge(f.client,{installationID:f.input.installationID}).url;
  f.m.claim({nonce:url.split('#')[1],visitorID,consent:true,version:consentVersion});f.m.revoke({visitorID});
  f.advance(31*day);await f.m.drain();
  assert.equal(f.db.prepare('SELECT count(*) n FROM measurement_installations').get().n,0);
  assert.equal(f.m.install(f.client,f.input).consent,false);
  assert.equal(f.m.install(f.client,{...f.input,grantID:randomUUID()}).consent,true);
  eraseMeasurement(f.db,f.client.account);assert.equal(f.db.prepare('SELECT count(*) n FROM measurement_withdrawals').get().n,0);
});
test('invalid or skewed click metadata is dropped without losing the event',async t=>{
  const f=fixture(t);f.m.website({visitorID:randomUUID(),eventID:randomUUID(),consent:true,version:consentVersion,name:'PageView',
    page:'https://lexus2016.github.io/tacet/uk/',attribution:{fbc:'fb.1.'+(f.now()+120000)+'.click'}});
  await f.m.drain();assert.equal(f.sent.length,1);assert.equal(f.sent[0].body.data[0].user_data.fbc,undefined);
});
test('superseded grants cannot revoke or replace the current explicit choice',t=>{
  const f=fixture(t);f.m.install(f.client,f.input);
  const next={...f.input,grantID:randomUUID()};f.m.install(f.client,next);
  assert.equal(f.m.install(f.client,f.input).consent,false);
  assert.equal(f.m.install(f.client,next).consent,true);
  f.m.install(f.client,{...next,consent:false,grantID:null});
  assert.equal(f.m.install(f.client,next).consent,false);
});

test('withdrawal wins against a late first website event and a late browser claim',async t=>{
  const f=fixture(t),visitorID=randomUUID();
  f.m.revoke({visitorID});
  f.m.website({visitorID,eventID:randomUUID(),consent:true,version:consentVersion,name:'PageView',page:'https://lexus2016.github.io/tacet/uk/'},'Synthetic');
  assert.equal(f.db.prepare('SELECT count(*) n FROM measurement_outbox').get().n,0);
  f.m.install(f.client,f.input);
  const nonce=f.m.bridge(f.client,{installationID:f.input.installationID}).url.split('#')[1];
  assert.deepEqual(f.m.claim({nonce,visitorID,consent:true,version:consentVersion}),{ok:true,connected:false});
  assert.equal(f.m.status(f.client,f.input).connected,false);
});
test('an empty reconnect does not erase the existing campaign',async t=>{
  const f=fixture(t),visitorID=randomUUID();f.m.install(f.client,f.input);
  const nonce=()=>f.m.bridge(f.client,{installationID:f.input.installationID}).url.split('#')[1];
  const campaign={fbc:'fb.1.'+f.now()+'.sourceClick',utm_campaign:'123'};
  assert.equal(f.m.claim({nonce:nonce(),visitorID,consent:true,version:consentVersion,attribution:campaign}).connected,true);
  assert.deepEqual(f.m.claim({nonce:nonce(),visitorID,consent:true,version:consentVersion,attribution:{}}),{ok:true,connected:true,attributed:true});
  assert.deepEqual(f.m.claim({nonce:nonce(),visitorID:randomUUID(),consent:true,version:consentVersion,attribution:{}}),{ok:true,connected:false});
  assert.equal(JSON.parse(f.db.prepare('SELECT attribution FROM measurement_installations').get().attribution).fbc,campaign.fbc);
});
