import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const source=readFileSync(new URL('../docs/locale.js',import.meta.url),'utf8');
const privacyKey='tacet-site-privacy-v2';
function fixture(previous) {
  let writable=true;
  const storage=new Map(previous?[[privacyKey,JSON.stringify(previous)]]:[]), handlers=new Map(),events=[];
  const element=(extra={})=>({hidden:false,checked:false,open:false,dataset:{},focus(){},contains(){return false;},
    addEventListener(name,fn){this[name]=fn;},querySelector(){return null;},...extra});
  const heading=element(),main=element();
  const accept=element({dataset:{choicePrivacy:'allow'}}),reject=element({dataset:{choicePrivacy:'necessary'}}),reopen=element();
  const panel=element({hidden:true,querySelector:s=>{assert.equal(s,'h2');return heading;},
    querySelectorAll:s=>{assert.equal(s,'[data-choice-privacy]');return [accept,reject];}});
  const picker=element({querySelectorAll:()=>[]}),themeSwitch=element();
  const html={lang:'uk',dataset:{page:'index',entry:'localized'}};
  const window={addEventListener:(name,fn)=>handlers.set(name,fn),dispatchEvent:event=>events.push(event)};
  vm.runInNewContext(source,{window,document:{documentElement:html,querySelector:s=>({'.lang':picker,'.theme':themeSwitch,
    '#privacy-choice':panel,'footer .privacy-open':reopen,main})[s],addEventListener:(name,fn)=>handlers.set(name,fn)},
    location:{href:'https://lexus2016.github.io/tacet/uk/'},navigator:{languages:['uk'],language:'uk'},URL,
    localStorage:{getItem:key=>storage.get(key)??null,setItem:(key,value)=>{if(!writable)throw Error("quota");storage.set(key,value);},removeItem:key=>storage.delete(key)},
    matchMedia:()=>({matches:true}),CustomEvent:class{constructor(type,options){this.type=type;this.detail=options.detail;}}});
  handlers.get('DOMContentLoaded')();
  return {panel,accept,reject,reopen,window,events,handlers,storage,setWritable:value=>{writable=value;},
    decision:()=>storage.has(privacyKey)?JSON.parse(storage.get(privacyKey)):undefined};
}
test('first visit has two direct actions; Accept remembers appearance without advertising',()=>{
  const f=fixture();assert.equal(f.panel.hidden,false);
  assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.events.length,0);
  f.accept.click();assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.decision().theme,true);
  assert.equal(f.storage.get('tacet-theme'),'light');
  assert.equal(f.panel.hidden,true);assert.equal(f.events.length,1);
});
test('Decline revokes optional permission and removes persisted appearance',()=>{
  const f=fixture({version:'2026-12-03',theme:true,ads:true});assert.equal(f.panel.hidden,true);
  f.storage.set('tacet-theme','dark');f.reopen.click();assert.equal(f.panel.hidden,false);
  f.reject.click();assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.decision().theme,false);
  assert.equal(f.storage.has('tacet-theme'),false);assert.equal(f.panel.hidden,true);
});
test('refusal immediately overrides old consent when browser storage writes fail',()=>{
  const f=fixture({version:'2026-12-03',theme:true,ads:true});
  f.setWritable(false);f.reopen.click();f.reject.click();
  assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.events.at(-1).detail.ads,false);
  assert.equal(f.decision(),undefined);
});
test('back-forward restored page reads a newer refusal without a storage event',()=>{
  const f=fixture({version:'2026-12-03',theme:true,ads:true});assert.equal(f.window.tacetPrivacy(),true);
  f.storage.set(privacyKey,JSON.stringify({version:'2026-12-03',ads:false,theme:false}));
  f.handlers.get('pageshow')({persisted:true});
  assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.events.at(-1).detail.ads,false);
});
test('failed technical acceptance cannot retain an older advertising grant',()=>{
  const f=fixture({version:'2026-12-03',theme:true,ads:true});f.reopen.click();f.setWritable(false);f.accept.click();
  assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.events.at(-1).detail.ads,false);
});
test('outdated consent does not bypass the two-button notice',()=>{
  const f=fixture({version:'old-version',theme:true,ads:true});
  assert.equal(f.panel.hidden,false);assert.equal(f.window.tacetPrivacy(),false);
  f.accept.click();assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.decision().theme,true);
});

test('technical acceptance preserves an existing separately granted advertising permission',()=>{
  const f=fixture({version:'2026-12-03',theme:false,ads:true});f.reopen.click();f.accept.click();
  assert.equal(f.window.tacetPrivacy(),true);assert.equal(f.decision().theme,true);
});

test('separate advertising permission does not change appearance consent or its banner',()=>{
  const f=fixture();assert.equal(f.window.tacetSetAdvertising(true),true);
  assert.equal(f.window.tacetPrivacy(),true);assert.equal(f.decision(),undefined);assert.equal(f.panel.hidden,false);
  f.reject.click();assert.equal(f.window.tacetPrivacy(),true);assert.equal(f.decision().theme,false);
  f.window.tacetSetAdvertising(false);assert.equal(f.window.tacetPrivacy(),false);
});
test('failed separate withdrawal cannot restore a legacy grant after reload',()=>{
  const f=fixture({version:'2026-12-03',theme:true,ads:true});f.setWritable(false);
  assert.equal(f.window.tacetSetAdvertising(false),false);assert.equal(f.window.tacetPrivacy(),false);
  assert.equal(f.storage.has(privacyKey),false);
});
