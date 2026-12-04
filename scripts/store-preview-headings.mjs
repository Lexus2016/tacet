// Render editable localized overlays and measure text bounds.
// Створити локалізовані написи й перевірити вміщення тексту.
import fs from 'node:fs/promises';
import path from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {chromium} from 'playwright';
const root=fileURLToPath(new URL('../marketing/app-store84/preview85/',import.meta.url));
const copy=JSON.parse(await fs.readFile(path.join(root,'copy.json'),'utf8'));
const destination=process.argv[2];
if(!destination) throw Error('Pass output directory');
await fs.mkdir(destination,{recursive:true});
const browser=await chromium.launch();
try{
 const page=await browser.newPage({viewport:{width:886,height:660},deviceScaleFactor:1});
 for(const [locale,scenes] of Object.entries(copy)){
  for(const [index,[title,detail]] of scenes.entries()){
   await page.goto(pathToFileURL(path.join(root,'heading.html')).href);
   await page.evaluate(async({locale,index,title,detail})=>{
    document.documentElement.lang=locale;
    document.body.className=['','light','','mint',''][index];
    const h=document.querySelector('h1'),p=document.querySelector('p');
    h.textContent=title;p.textContent=detail;
    await document.fonts.ready;
    await document.images[0].decode();
    for(let size=73;p.getBoundingClientRect().bottom>612 && size>=52;size-=2)h.style.fontSize=size+'px';
    if(p.getBoundingClientRect().bottom>612||h.scrollWidth>h.clientWidth+1||p.scrollWidth>p.clientWidth+1)throw Error(locale+' '+index+' text overflow');
   },{locale,index,title,detail});
   await page.screenshot({path:path.join(destination,locale+'-'+index+'.png')});
  }
 }
}finally{await browser.close()}
