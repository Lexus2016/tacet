#!/usr/bin/env node
// Render native-code artwork from real captures, then validate text fit.
// Скласти оформлення зі справжніх знімків і перевірити вміщення тексту.
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {createRequire} from 'node:module';
const require=createRequire(import.meta.url);const {chromium}=require('playwright');
const repo=path.resolve(path.dirname(fileURLToPath(import.meta.url)),'..');
const root=path.join(repo,'marketing/app-store84');
const locales=JSON.parse(await fs.readFile(path.join(root,'locales.json'),'utf8'));
const requested=process.argv.slice(2);const selected=requested.length?requested:Object.keys(locales);
const names=['voice','words','edit','translate','languages','offline'];
const checks=[];const browser=await chromium.launch({headless:true});
try{
 const page=await browser.newPage({viewport:{width:1320,height:2868},deviceScaleFactor:1});
 for(const locale of selected){
  const copy=locales[locale];if(!copy)throw Error('Unknown locale '+locale);
  for(let index=0;index<6;index++){
   const raw=path.join(root,'raw',locale,`${String(index+1).padStart(2,'0')}-${names[index]}.png`);await fs.access(raw);
   await page.setViewportSize({width:1320,height:2868});await page.goto(pathToFileURL(path.join(root,'screenshot.html')).href);
   const metrics=await page.evaluate(async options=>window.configureShot(options),{copy,index,source:pathToFileURL(raw).href,locale});
   const invalid=metrics.filter(m=>m.scroll>m.width+1||m.box.right>1232||m.box.bottom>2800||m.box.left<60||(m.tag==='caption'&&m.box.bottom>=860)||(m.tag==='foot'&&m.box.top<=2430));
   if(invalid.length)throw Error('Text overflow '+locale+'/'+names[index]+': '+JSON.stringify(invalid));
   for(const [width,height] of [[1320,2868],[1206,2622]]){
    const dir=path.join(root,'screenshots',copy.storeLocale,`${width}x${height}`);await fs.mkdir(dir,{recursive:true});
    await page.setViewportSize({width,height});await page.evaluate(({width,height})=>{const scale=width/1320;const card=document.getElementById('card');card.style.transform=`scale(${scale})`;card.style.transformOrigin='top left';document.documentElement.style.width=width+'px';document.documentElement.style.height=height+'px';document.body.style.width=width+'px';document.body.style.height=height+'px';document.body.style.background=getComputedStyle(card).backgroundColor;},{width,height});
    const dest=path.join(dir,`${String(index+1).padStart(2,'0')}-${names[index]}.png`);await page.screenshot({path:dest,animations:'disabled'});
    checks.push({locale,storeLocale:copy.storeLocale,scene:names[index],file:path.relative(root,dest),width,height,text_fit:true,metrics,source:path.relative(root,raw)});
   }
  }
  console.log('Rendered',locale,'12 images');
 }
 await fs.mkdir(path.join(root,'evidence'),{recursive:true});
 const previous=await fs.readFile(path.join(root,'evidence/screenshots.json'),'utf8').then(JSON.parse).catch(()=>[]);
 const combined=[...previous.filter(v=>!selected.includes(v.locale)),...checks];
 await fs.writeFile(path.join(root,'evidence/screenshots.json'),JSON.stringify(combined,null,2)+'\n');
 console.log(JSON.stringify({rendered:checks.length,total:combined.length,locales: [...new Set(combined.map(v=>v.locale))].length,text_fit_failures:0}));
} finally{await browser.close();}
