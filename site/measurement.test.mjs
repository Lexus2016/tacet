import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { randomUUID } from 'node:crypto';

const source=readFileSync(new URL('../docs/measurement.js',import.meta.url),'utf8');
const bootstrap=readFileSync(new URL('../docs/bridge-start.js',import.meta.url),'utf8');
function fixture({allowed=false,privacyReady=true,connection=false,campaignChoice=false,storage=new Map(),transport,href='https://lexus2016.github.io/tacet/uk/?fbclid=observedClick&utm_campaign=123'}={}) {
  const requests=[], listeners=new Map(), clicks=new Map();
  const add=(name,fn)=>{const previous=listeners.get(name);listeners.set(name,previous?event=>{previous(event);fn(event);}:fn);};
  const campaignStatus={dataset:{enabled:'enabled',disabled:'disabled',failure:'save failed'}};
  const campaignAllow={dataset:{choiceAdvertising:'allow'},addEventListener:(name,fn)=>clicks.set('campaignAllow',fn)};
  const campaignDeny={dataset:{choiceAdvertising:'deny'},addEventListener:(name,fn)=>clicks.set('campaignDeny',fn)};
  const campaign={querySelector:()=>campaignStatus,querySelectorAll:()=>[campaignAllow,campaignDeny]};
  const status={dataset:{success:'finished',failure:'failed',unavailable:'not permitted',unknown:'unknown source'}};
  const confirm={addEventListener:(name,fn)=>clicks.set('confirm',fn)},skip={addEventListener:(name,fn)=>clicks.set('skip',fn)};
  const location=new URL(href);
  const window={tacetPrivacy:()=>allowed,addEventListener:add};
  window.tacetSetAdvertising=value=>{if(!writable)return false;allowed=value;listeners.get('tacet:privacy')?.();return true;};
  if(!privacyReady)delete window.tacetPrivacy;
  const session=new Map();
  let writable=true;
  const timers=new Map();let timerID=0;
  const localStorage={get length(){return storage.size;},key:i=>[...storage.keys()][i]??null,
    getItem:k=>storage.get(k)??null,setItem:(k,v)=>{if(!(typeof writable==='function'?writable(k,v):writable))throw Error('storage_unavailable');storage.set(k,v);},removeItem:k=>storage.delete(k)};
  const context={window,location,localStorage,sessionStorage:{getItem:k=>session.get(k),setItem:(k,v)=>session.set(k,v),removeItem:k=>session.delete(k)},
    history:{replaceState:(_,__,url)=>{location.href=new URL(url,location).href;}},
    document:{documentElement:{dataset:{page:connection?'connect':'index'}},
      querySelector:s=>s==='link[rel=canonical]'?{href:'https://lexus2016.github.io/tacet/uk/'}:s==='[data-connect-confirm]'?confirm:s==='[data-connect-skip]'?skip:s==='[data-connect-status]'?status:s==='[data-campaign-choice]'&&campaignChoice?campaign:null,
      addEventListener:(name,fn)=>listeners.set('document:'+name,fn)},
    crypto:{randomUUID},URL,Date,JSON,Math,AbortSignal,
    setTimeout:fn=>{timers.set(++timerID,fn);return timerID;},clearTimeout:id=>timers.delete(id),
    fetch:async(url,request)=>{const entry={url,...JSON.parse(request.body)};requests.push(entry);
      return transport ? transport(entry) : {ok:true,json:async()=>({ok:true,...(entry.url.endsWith('/claim')&&{connected:true,attributed:true})})};}};
  vm.createContext(context);
  vm.runInContext(source,context);
  return {requests,storage,context,status,confirm,skip,clicks,listeners,timers,campaignStatus,campaignAllow,campaignDeny,setWritable:value=>{writable=value;},
    choice:value=>{allowed=value;listeners.get('tacet:privacy')();},
    clickDownload:()=>listeners.get('document:click')({target:{closest:()=>({href:'https://github.com/Lexus2016/tacet/releases/download/v2.0.1/Tacet-2.0.1-arm64.dmg'})}})};
}
const tick=()=>new Promise(resolve=>setImmediate(resolve));
test('no advertising storage or requests before consent; download is never blocked',()=>{
  const f=fixture();f.clickDownload();assert.equal(f.requests.length,0);assert.equal(f.storage.size,0);
});
test('consent captures real click once, preserves visitor and sends distinct clicks',async()=>{
  const f=fixture();f.choice(true);assert.equal(f.requests.length,1);
  const first=f.requests[0];assert.equal(first.name,'PageView');assert.match(first.attribution.fbc,/^fb\.1\.\d{13}\.observedClick$/);
  f.clickDownload();assert.equal(f.requests[1].name,'MacDownloadClick');assert.equal(f.requests[1].visitorID,first.visitorID);
  assert.notEqual(f.requests[1].eventID,first.eventID);
  const g=fixture({allowed:true,storage:f.storage});assert.equal(g.requests[0].attribution.fbc,first.attribution.fbc);
  f.choice(false);await tick();assert.equal(f.requests.at(-1).url.endsWith('/revoke'),true);
  assert.equal(f.storage.has('tacet-ad-visit-v1'),false);
  f.clickDownload();assert.equal(f.requests.at(-1).url.endsWith('/revoke'),true);
});
test('campaign without fbclid does not manufacture a Meta click identifier',()=>{
  const f=fixture({allowed:true,href:'https://lexus2016.github.io/tacet/uk/?utm_source=meta'});
  assert.equal(f.requests[0].attribution.fbc,undefined);
});
test('bridge strips fragment before other scripts and requires an explicit confirmation',async()=>{
  const saved=fixture({allowed:true}).storage;
  const f=fixture({allowed:true,connection:true,storage:saved,href:'https://lexus2016.github.io/tacet/uk/connect.html#'+'a'.repeat(43)});
  vm.runInContext(bootstrap,f.context);
  assert.equal(f.context.location.hash,'');assert.equal(f.requests.length,0);
  await f.clicks.get('confirm')();
  assert.equal(f.requests.length,1);assert.equal(f.requests[0].url.endsWith('/claim'),true);
  assert.equal(f.requests[0].nonce,'a'.repeat(43));assert.equal(f.context.window.tacetConnectionNonce,null);
  assert.equal(f.status.textContent,'finished');
});
test('bridge refusal makes no measurement call and clears nonce',()=>{
  const f=fixture({connection:true});f.context.window.tacetConnectionNonce='a'.repeat(43);
  f.clicks.get('skip')();assert.equal(f.requests.length,0);assert.equal(f.context.window.tacetConnectionNonce,null);
});

test('offline revoke, grant, revoke retains both withdrawals across reload until acknowledged',async()=>{
  const storage=new Map();let online=false;
  const transport=async()=>{if(!online)throw Error('offline');return {ok:true,json:async()=>({ok:true})};};
  const f=fixture({storage,transport});
  f.choice(true);const a=f.requests.find(x=>x.name==='PageView').visitorID;
  f.choice(false);await tick();
  f.choice(true);const b=f.requests.filter(x=>x.name==='PageView').at(-1).visitorID;
  f.choice(false);await tick();assert.notEqual(a,b);
  const before=JSON.stringify([...storage]);assert(before.includes(a)&&before.includes(b));
  const g=fixture({storage,transport});await tick();
  assert(JSON.stringify([...storage]).includes(a)&&JSON.stringify([...storage]).includes(b));
  online=true;g.listeners.get('online')();await tick();
  assert.deepEqual(new Set(g.requests.filter(x=>x.url.endsWith('/revoke')).map(x=>x.visitorID)),new Set([a,b]));
  assert.equal(storage.size,0);
});

const revokePrefix='tacet-ad-revocation-v2:';
const revocationIDs=storage=>[...storage].filter(([key])=>key.startsWith(revokePrefix)).map(([,value])=>JSON.parse(value).visitorID);
test('only explicit server acknowledgment removes a withdrawal, other entries can succeed',async()=>{
  const a=randomUUID(),b=randomUUID();let confirm=false;
  const storage=new Map([a,b].map(visitorID=>[revokePrefix+visitorID,JSON.stringify({visitorID})]));
  const f=fixture({storage,transport:async entry=>({ok:true,json:async()=>({ok:entry.visitorID===b||confirm})})});
  await tick();assert.deepEqual(revocationIDs(storage),[a]);assert.equal(f.timers.size,1);
  confirm=true;f.listeners.get('online')();await tick();assert.equal(storage.size,0);assert.equal(f.timers.size,0);
});
test('HTTP failure and unreadable acknowledgment keep the entry for retry',async()=>{
  for(const response of [{ok:false},{ok:true,json:async()=>{throw Error('bad_json');}},{ok:true,json:async()=>null}]) {
    const id=randomUUID(),storage=new Map([[revokePrefix+id,JSON.stringify({visitorID:id})]]);
    const f=fixture({storage,transport:async()=>response});await tick();
    assert.deepEqual(revocationIDs(storage),[id]);assert.equal(f.timers.size,1);
  }
});
test('new withdrawal while request is in flight is delivered without parallel flushing',async()=>{
  let release,active=0,maximum=0,first=true;
  const f=fixture({transport:async entry=>{
    if(!entry.url.endsWith('/revoke'))return {ok:true,json:async()=>({ok:true})};
    maximum=Math.max(maximum,++active);
    if(first){first=false;await new Promise(resolve=>{release=resolve;});}
    active--;return {ok:true,json:async()=>({ok:true})};
  }});
  f.choice(true);const a=f.requests.at(-1).visitorID;f.choice(false);
  f.choice(true);const b=f.requests.at(-1).visitorID;f.choice(false);
  assert.deepEqual(new Set(revocationIDs(f.storage)),new Set([a,b]));
  release();await tick();assert.equal(f.storage.size,0);assert.equal(maximum,1);
  assert.deepEqual(f.requests.filter(x=>x.url.endsWith('/revoke')).map(x=>x.visitorID),[a,b]);
});
test('legacy withdrawal is copied durably and removed only after its acknowledgment',async()=>{
  const a=randomUUID(),b=randomUUID(),legacy='tacet-ad-revocation-v1';let release;
  const storage=new Map([[legacy,JSON.stringify(a)]]);
  const f=fixture({storage,transport:async()=>{await new Promise(resolve=>{release=resolve;});return {ok:true,json:async()=>({ok:true})};}});
  assert.deepEqual(revocationIDs(storage),[a]);assert.equal(JSON.parse(storage.get(legacy)),a);
  storage.set(legacy,JSON.stringify(b));release();await tick();
  assert.equal(JSON.parse(storage.get(legacy)),b);assert.deepEqual(revocationIDs(storage),[b]);
  release();await tick();assert.equal(storage.size,0);
});
test('tabs with shared storage preserve independent offline withdrawals',async()=>{
  const storage=new Map(),transport=async()=>{throw Error('offline');};
  const a=fixture({storage,transport}),b=fixture({storage,transport});
  a.choice(true);const first=a.requests.at(-1).visitorID;a.choice(false);
  b.choice(true);const second=b.requests.at(-1).visitorID;b.choice(false);await tick();
  assert.notEqual(first,second);assert.deepEqual(new Set(revocationIDs(storage)),new Set([first,second]));
  const restored=fixture({storage});await tick();assert.equal(restored.requests.length,2);assert.equal(storage.size,0);
});
test('storage quota keeps a small withdrawn marker and prevents reuse until queued',async()=>{
  const f=fixture({transport:async()=>{throw Error('offline');}});
  f.choice(true);const a=f.requests.at(-1).visitorID;
  f.setWritable(key=>!key.startsWith(revokePrefix));f.choice(false);await tick();
  assert.deepEqual(JSON.parse(f.storage.get('tacet-ad-visit-v1')),{id:a,withdrawal:true});
  f.choice(true);f.clickDownload();assert.equal(f.requests.filter(x=>x.name).length,1);
  f.setWritable(true);f.clickDownload();assert.notEqual(f.requests.at(-1).visitorID,a);
  assert.deepEqual(revocationIDs(f.storage),[a]);
});

test('redirecting document without privacy initialization leaves existing consent untouched',()=>{
  const id=randomUUID(),storage=new Map([['tacet-ad-visit-v1',JSON.stringify({id,expires:Date.now()+10000,attribution:{}})]]);
  const f=fixture({privacyReady:false,storage});assert.equal(f.requests.length,0);assert.equal(storage.size,1);
});
test('acknowledged refusal removes stale active ID even if every storage write failed',async()=>{
  const f=fixture();f.choice(true);f.setWritable(false);f.choice(false);await tick();
  assert.equal(f.storage.has('tacet-ad-visit-v1'),false);
});

test('bridge without advertising permission offers skip without reopening the banner',async()=>{
  const f=fixture({connection:true});
  assert.equal(f.confirm.disabled,true);assert.equal(f.status.textContent,'not permitted');
  await f.clicks.get('confirm')();assert.equal(f.requests.length,0);assert.equal(f.status.textContent,'not permitted');
  f.clicks.get('skip')();assert.equal(f.status.textContent,'finished');assert.equal(f.requests.length,0);
});
test('bridge rejects confirmation after permission is withdrawn on the loaded page',async()=>{
  const saved=fixture({allowed:true}).storage;
  const f=fixture({connection:true,allowed:true,storage:saved});assert.notEqual(f.confirm.disabled,true);
  f.choice(false);await tick();await f.clicks.get('confirm')();
  assert.equal(f.confirm.disabled,true);assert.equal(f.status.textContent,'not permitted');
  assert.equal(f.requests.filter(x=>x.url.endsWith('/claim')).length,0);
  assert.notEqual(f.skip.disabled,true);
});

test('separate advertising card grants capture on the original landing URL; downloads stay direct',async()=>{
  const f=fixture({campaignChoice:true});assert.equal(f.requests.length,0);assert.equal(f.storage.size,0);
  f.clicks.get('campaignAllow')();assert.equal(f.campaignStatus.textContent,'enabled');
  assert.equal(f.requests[0].name,'PageView');assert.match(f.requests[0].attribution.fbc,/observedClick$/);
  f.clickDownload();assert.equal(f.requests.at(-1).name,'MacDownloadClick');
  f.clicks.get('campaignDeny')();await tick();assert.equal(f.campaignStatus.textContent,'disabled');
  assert.equal(f.storage.has('tacet-ad-visit-v1'),false);
});
test('later campaign replaces attribution atomically rather than mixing an older Meta click',()=>{
  const a=fixture({allowed:true});
  const b=fixture({allowed:true,storage:a.storage,href:'https://lexus2016.github.io/tacet/uk/?utm_source=newsletter'});
  assert.equal(b.requests[0].attribution.fbc,undefined);assert.equal(b.requests[0].attribution.utm_campaign,undefined);
});
test('connect cannot create a visitor or capture query tags without an existing permitted visit',()=>{
  const f=fixture({allowed:true,connection:true});
  assert.equal(f.storage.size,0);assert.equal(f.requests.length,0);assert.equal(f.confirm.disabled,true);
});
test('failed or expired server handoff is never reported as a successful connection',async()=>{
  const saved=fixture({allowed:true}).storage;
  const f=fixture({allowed:true,connection:true,storage:saved,transport:async()=>({ok:true,json:async()=>({ok:true,connected:false})})});
  f.context.window.tacetConnectionNonce='a'.repeat(43);await f.clicks.get('confirm')();
  assert.equal(f.status.textContent,'failed');assert.equal(f.context.window.tacetConnectionNonce,null);
});
