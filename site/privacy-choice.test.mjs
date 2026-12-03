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
  const settings=element(),theme=element(),ads=element(),heading=element(),main=element();
  const accept=element({dataset:{choicePrivacy:'allow'}}),saveChoice=element({dataset:{choicePrivacy:'save'}});
  const reject=element({dataset:{choicePrivacy:'necessary'}}),reopen=element();
  const panel=element({hidden:true,querySelector:s=>({'.privacy-settings':settings,'[data-choice-privacy="save"]':saveChoice,
    '[data-privacy-theme]':theme,'[data-privacy-ads]':ads,h2:heading})[s],querySelectorAll:()=>[accept,saveChoice,reject]});
  const picker=element({querySelectorAll:()=>[]}),themeSwitch=element();
  const html={lang:'uk',dataset:{page:'index',entry:'localized'}};
  const window={addEventListener:(name,fn)=>handlers.set(name,fn),dispatchEvent:event=>events.push(event)};
  vm.runInNewContext(source,{window,document:{documentElement:html,querySelector:s=>({'.lang':picker,'.theme':themeSwitch,
    '#privacy-choice':panel,'footer .privacy-open':reopen,main})[s],addEventListener:(name,fn)=>handlers.set(name,fn)},
    location:{href:'https://lexus2016.github.io/tacet/uk/'},navigator:{languages:['uk'],language:'uk'},URL,
    localStorage:{getItem:key=>storage.get(key)??null,setItem:(key,value)=>{if(!writable)throw Error("quota");storage.set(key,value);},removeItem:key=>storage.delete(key)},
    matchMedia:()=>({matches:true}),CustomEvent:class{constructor(type,options){this.type=type;this.detail=options.detail;}}});
  handlers.get('DOMContentLoaded')();
  return {panel,settings,theme,ads,accept,saveChoice,reject,reopen,window,events,handlers,storage,setWritable:value=>{writable=value;},
    decision:()=>storage.has(privacyKey)?JSON.parse(storage.get(privacyKey)):undefined};
}
test('technical preference acceptance remembers theme without granting advertising',()=>{
  const f=fixture();assert.equal(f.panel.hidden,false);assert.equal(f.settings.open,false);
  assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.events.length,0);
  f.accept.click();assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.decision().theme,true);
  assert.equal(f.panel.hidden,true);assert.equal(f.events.length,1);
});
test('expanded settings save independent unticked advertising and ticked theme choices',()=>{
  const f=fixture();f.settings.open=true;f.theme.checked=true;
  f.saveChoice.click();
  assert.equal(f.decision().theme,true);assert.equal(f.decision().ads,false);
});
test('refusal is equally direct and revokes both optional choices',()=>{
  const f=fixture({version:'2026-12-03',theme:true,ads:true});assert.equal(f.panel.hidden,true);
  f.reopen.click();assert.equal(f.settings.open,true);assert.equal(f.ads.checked,true);
  f.reject.click();assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.decision().theme,false);
  assert.equal(f.panel.hidden,true);
});

test('refusal immediately overrides old consent when browser storage writes fail',()=>{
  const f=fixture({version:'2026-12-03',theme:true,ads:true});
  f.setWritable(false);f.reopen.click();f.reject.click();
  assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.events.at(-1).detail.ads,false);
  assert.equal(f.decision(),undefined);
});
test('the save action never grants unticked advertising after settings collapse',()=>{
  const f=fixture();f.settings.open=true;f.ads.checked=false;f.settings.open=false;
  f.saveChoice.click();assert.equal(f.window.tacetPrivacy(),false);
});

test('back-forward restored page reads a newer refusal without a storage event',()=>{
  const f=fixture();f.settings.open=true;f.ads.checked=true;f.saveChoice.click();assert.equal(f.window.tacetPrivacy(),true);
  f.storage.set(privacyKey,JSON.stringify({version:'2026-12-03',ads:false,theme:false}));
  f.handlers.get('pageshow')({persisted:true});
  assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.events.at(-1).detail.ads,false);
});
test('a failed settings save cannot create in-memory advertising permission',()=>{
  const f=fixture();f.settings.open=true;f.ads.checked=true;f.setWritable(false);f.saveChoice.click();
  assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.events.at(-1).detail.ads,false);
});
test('outdated consent never preselects optional advertising or theme controls',()=>{
  const f=fixture({version:'old-version',theme:true,ads:true});
  assert.equal(f.panel.hidden,false);assert.equal(f.ads.checked,false);assert.equal(f.theme.checked,false);
  f.settings.open=true;f.saveChoice.click();assert.equal(f.window.tacetPrivacy(),false);
});

test('advertising is enabled only by a separate explicit settings choice',()=>{
  const f=fixture();f.settings.open=true;f.ads.checked=true;f.theme.checked=false;
  f.saveChoice.click();assert.equal(f.window.tacetPrivacy(),true);assert.equal(f.decision().theme,false);
});

test('technical Accept cannot grant a previously ticked advertising choice',()=>{
  const f=fixture();f.settings.open=true;f.ads.checked=true;f.settings.open=false;
  f.accept.click();assert.equal(f.window.tacetPrivacy(),false);assert.equal(f.decision().ads,false);
});
