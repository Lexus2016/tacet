import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync,mkdtempSync,rmSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import vm from 'node:vm';
import {randomUUID} from 'node:crypto';
import {DatabaseSync} from 'node:sqlite';
import {openMeasurement,consentVersion} from '../gateway/measurement.mjs';

const source=name=>readFileSync(new URL('../docs/'+name,import.meta.url),'utf8');
function service(t) {
  const dir=mkdtempSync(join(tmpdir(),'tacet-attribution-')),path=join(dir,'synthetic.sqlite');
  const db=new DatabaseSync(path),sent=[];let time=Date.now();
  db.exec('CREATE TABLE login_accounts(id TEXT PRIMARY KEY,email TEXT); CREATE TABLE login_registrations(account TEXT PRIMARY KEY,device TEXT,created INTEGER,review INTEGER); CREATE TABLE login_devices(account TEXT,id TEXT);');
  const client={account:'synthetic-account',device:randomUUID(),platform:'macos',managed:true};
  db.prepare('INSERT INTO login_accounts VALUES (?,?)').run(client.account,'synthetic@example.invalid');
  db.prepare('INSERT INTO login_devices VALUES (?,?)').run(client.account,client.device);
  db.prepare('INSERT INTO login_registrations VALUES (?,?,?,0)').run(client.account,client.device,time);
  const api=openMeasurement({path,settings:{token:'synthetic-token',dataset:'123456789'},now:()=>time,
    fetchMeta:async(_,request)=>{sent.push(JSON.parse(request.body).data[0]);return Response.json({events_received:1});}});
  const installation={installationID:randomUUID(),grantID:randomUUID(),consent:true,version:consentVersion,firstOpen:time-1000,isNew:true};
  t.after(async()=>{await api.close();db.close();rmSync(dir,{recursive:true,force:true});});
  return {api,db,client,installation,sent,advance:ms=>{time+=ms;}};
}
function browser(api,{storage=new Map(),connection=false,href='https://lexus2016.github.io/tacet/uk/?fbclid=syntheticClick&utm_source=meta&utm_campaign=syntheticCampaign&utm_content=syntheticAd'}={}) {
  const windowListeners=new Map(),documentListeners=new Map(),requests=[];
  const element=(extra={})=>({hidden:false,disabled:false,dataset:{},listeners:new Map(),focus(){},contains(){return false;},
    addEventListener(name,fn){this.listeners.set(name,fn);},...extra});
  const accept=element({dataset:{choicePrivacy:'allow'}}),reject=element({dataset:{choicePrivacy:'necessary'}});
  const heading=element(),main=element(),reopen=element(),theme=element();
  const panel=element({hidden:true,querySelector:s=>s==='h2'?heading:null,querySelectorAll:()=>[accept,reject]});
  const allow=element({dataset:{choiceAdvertising:'allow'}}),deny=element({dataset:{choiceAdvertising:'deny'}});
  const campaignStatus=element({dataset:{enabled:'enabled',disabled:'disabled',failure:'save failed'}});
  const campaign=element({querySelector:()=>campaignStatus,querySelectorAll:()=>[allow,deny]});
  const confirm=element(),skip=element(),status=element({dataset:{unavailable:'unavailable',success:'connected',failure:'not confirmed',unknown:'unknown'}});
  const picker=element({querySelectorAll:()=>[]});
  const location=new URL(href),session=new Map();
  const window={addEventListener:(name,fn)=>{const list=windowListeners.get(name)||[];list.push(fn);windowListeners.set(name,list);},
    dispatchEvent:event=>{for(const fn of windowListeners.get(event.type)||[])fn(event);}};
  const selectors={'.lang':picker,'.theme':theme,'#privacy-choice':panel,'footer .privacy-open':reopen,main,
    'link[rel=canonical]':{href:'https://lexus2016.github.io/tacet/uk/'+(connection?'connect.html':'')},
    '[data-connect-confirm]':confirm,'[data-connect-skip]':skip,'[data-connect-status]':status,'[data-campaign-choice]':connection?null:campaign};
  const context={window,location,navigator:{languages:['uk'],language:'uk'},
    document:{documentElement:{lang:'uk',dataset:{page:connection?'connect':'index',entry:'localized'}},
      querySelector:s=>selectors[s]||null,addEventListener:(name,fn)=>{const list=documentListeners.get(name)||[];list.push(fn);documentListeners.set(name,list);}},
    localStorage:{get length(){return storage.size;},key:i=>[...storage.keys()][i]??null,getItem:k=>storage.get(k)??null,setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)},
    sessionStorage:{getItem:k=>session.get(k),setItem:(k,v)=>session.set(k,v),removeItem:k=>session.delete(k)},
    history:{replaceState:(_,__,url)=>{location.href=new URL(url,location).href;}},matchMedia:()=>({matches:true}),
    CustomEvent:class{constructor(type,options){this.type=type;this.detail=options.detail;}},
    crypto:{randomUUID},URL,Date,JSON,Math,AbortSignal,setTimeout:()=>1,clearTimeout(){},
    fetch:async(url,request)=>{
      const input=JSON.parse(request.body),name=url.split('/').at(-1);requests.push({name,input});
      return Response.json(name==='site'?api.website(input,'Synthetic browser'):name==='claim'?api.claim(input,'Synthetic browser'):api.revoke(input));
    }};
  vm.createContext(context);
  if(connection)vm.runInContext(source('bridge-start.js'),context);
  vm.runInContext(source('locale.js'),context);vm.runInContext(source('measurement.js'),context);
  for(const fn of documentListeners.get('DOMContentLoaded'))fn();
  return {storage,requests,window,confirm,status,allow,deny,accept,reject,
    click:node=>node.listeners.get('click')(),
    download:()=>{for(const fn of documentListeners.get('click'))fn({target:{closest:()=>({href:'https://github.com/Lexus2016/tacet/releases/download/v2.0.2/Tacet-2.0.2-arm64.dmg'})}});}};
}
const tick=()=>new Promise(resolve=>setImmediate(resolve));
test('new visitor: independent consent -> real landing tags -> download -> native install -> nonce claim -> attributed first launch',async t=>{
  const f=service(t),landing=browser(f.api);
  assert.equal(landing.requests.length,0);assert.equal(landing.storage.size,0);
  landing.click(landing.reject);assert.equal(landing.window.tacetPrivacy(),false);assert.equal(landing.requests.length,0);
  landing.click(landing.allow);await tick();
  const page=landing.requests.find(r=>r.name==='site').input;
  assert.equal(page.name,'PageView');assert.equal(page.attribution.utm_campaign,'syntheticCampaign');
  assert.match(page.attribution.fbc,/\.syntheticClick$/);
  landing.download();await tick();assert.equal(landing.requests.at(-1).input.name,'MacDownloadClick');
  assert.equal(landing.requests.at(-1).input.visitorID,page.visitorID);
  f.api.install(f.client,f.installation);
  const bridge=f.api.bridge(f.client,{installationID:f.installation.installationID,locale:'uk'});
  const connect=browser(f.api,{storage:landing.storage,connection:true,href:bridge.url.replace('#','?utm_campaign=mustNotOverwrite#')});
  assert.equal(connect.requests.length,0);assert.equal(connect.confirm.disabled,false);
  await connect.click(connect.confirm);assert.equal(connect.status.textContent,'connected');
  assert.equal(connect.requests[0].input.attribution.utm_campaign,'syntheticCampaign');
  assert.equal(f.api.status(f.client,f.installation).connected,true);
  await f.api.drain();
  assert.deepEqual(f.sent.map(e=>e.event_name).sort(),['CompleteRegistration','FirstLaunch','MacDownloadClick','PageView']);
  assert(f.sent.every(e=>e.user_data.fbc===page.attribution.fbc));
  assert.equal(new Set(f.sent.map(e=>e.user_data.external_id[0])).size,1);
  assert(!JSON.stringify(f.sent).includes('synthetic@example.invalid'));
  landing.click(landing.deny);await tick();assert.equal(f.api.status(f.client,f.installation).connected,false);
});
test('refused website consent leaves a fresh install unlinked and creates no advertising identifier',async t=>{
  const f=service(t),landing=browser(f.api);landing.click(landing.deny);landing.download();await tick();
  assert.equal(landing.requests.length,0);assert.equal(landing.storage.has('tacet-ad-visit-v1'),false);
  f.api.install(f.client,f.installation);
  const bridge=f.api.bridge(f.client,{installationID:f.installation.installationID,locale:'uk'});
  const connect=browser(f.api,{storage:landing.storage,connection:true,href:bridge.url});
  assert.equal(connect.confirm.disabled,true);assert.equal(connect.requests.length,0);
  assert.equal(f.api.status(f.client,f.installation).connected,false);
});
test('expired real nonce returns an unconfirmed status rather than fake success',async t=>{
  const f=service(t),landing=browser(f.api);landing.click(landing.allow);await tick();f.api.install(f.client,f.installation);
  const bridge=f.api.bridge(f.client,{installationID:f.installation.installationID,locale:'uk'});f.advance(600001);
  const connect=browser(f.api,{storage:landing.storage,connection:true,href:bridge.url});await connect.click(connect.confirm);
  assert.equal(connect.status.textContent,'not confirmed');assert.equal(f.api.status(f.client,f.installation).connected,false);
});

test('website withdrawal rotates the visitor on a new explicit grant and cannot resurrect the withdrawn visit',async t=>{
  const f=service(t),landing=browser(f.api);
  landing.click(landing.allow);await tick();
  const first=landing.requests.find(r=>r.name==='site').input.visitorID;
  landing.click(landing.deny);await tick();
  landing.click(landing.allow);await tick();
  const pages=landing.requests.filter(r=>r.name==='site');
  const second=pages.at(-1).input.visitorID;
  assert.notEqual(first,second);
  assert.equal(pages.length,2);
  const before=f.db.prepare('SELECT count(*) n FROM measurement_outbox').get().n;
  f.api.website({...pages[0].input,eventID:randomUUID()});
  assert.equal(f.db.prepare('SELECT count(*) n FROM measurement_outbox').get().n,before);
  await f.api.drain();
  assert.equal(f.sent.length,1);
  assert.equal(f.sent[0].event_name,'PageView');
});
