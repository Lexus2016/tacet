import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { randomUUID } from 'node:crypto';

const source=readFileSync(new URL('../docs/measurement.js',import.meta.url),'utf8');
const bootstrap=readFileSync(new URL('../docs/bridge-start.js',import.meta.url),'utf8');
function fixture({allowed=false,connection=false,storage=new Map(),href='https://lexus2016.github.io/tacet/uk/?fbclid=observedClick&utm_campaign=123'}={}) {
  const requests=[], listeners=new Map(), clicks=new Map();
  const status={dataset:{success:'finished',failure:'failed'}};
  const confirm={addEventListener:(name,fn)=>clicks.set('confirm',fn)},skip={addEventListener:(name,fn)=>clicks.set('skip',fn)};
  const location=new URL(href);
  const window={tacetPrivacy:()=>allowed,addEventListener:(name,fn)=>listeners.set(name,fn)};
  const session=new Map();
  const localStorage={getItem:k=>storage.get(k)??null,setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)};
  const context={window,location,localStorage,sessionStorage:{getItem:k=>session.get(k),setItem:(k,v)=>session.set(k,v),removeItem:k=>session.delete(k)},
    history:{replaceState:(_,__,url)=>{location.href=new URL(url,location).href;}},
    document:{documentElement:{dataset:{page:connection?'connect':'index'}},
      querySelector:s=>s==='link[rel=canonical]'?{href:'https://lexus2016.github.io/tacet/uk/'}:s==='[data-connect-confirm]'?confirm:s==='[data-connect-skip]'?skip:s==='[data-connect-status]'?status:{click:()=>{}},
      addEventListener:(name,fn)=>listeners.set('document:'+name,fn)},
    crypto:{randomUUID},URL,Date,JSON,AbortSignal,
    fetch:async(url,request)=>{requests.push({url,...JSON.parse(request.body)});return {ok:true,json:async()=>({ok:true})};}};
  vm.createContext(context);
  vm.runInContext(source,context);
  return {requests,storage,context,status,confirm,skip,clicks,listeners,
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
  const f=fixture({allowed:true,connection:true,href:'https://lexus2016.github.io/tacet/uk/connect.html#'+'a'.repeat(43)});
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
