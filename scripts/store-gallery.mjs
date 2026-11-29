#!/usr/bin/env node
// Build a local review gallery and locale sheets from the exported files.
// Створити місцеву галерею й аркуші мов із підготовлених файлів.
import fs from 'node:fs/promises';
import path from 'node:path';
import {createRequire} from 'node:module';
import {pathToFileURL} from 'node:url';
const require=createRequire(import.meta.url),{chromium}=require('playwright');
const root=path.resolve('marketing/app-store84');const locales=JSON.parse(await fs.readFile(path.join(root,'locales.json'),'utf8'));
const names=['voice','words','edit','translate','languages','offline'];
let html='<!doctype html><html lang="uk"><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Tacet — матеріали App Store</title><style>*{box-sizing:border-box}body{margin:0;background:#edf4fe;color:#142235;font:17px system-ui}main{max-width:1600px;margin:auto;padding:32px}h1{font-size:40px}h2{margin:40px 0 16px}.grid{display:grid;grid-template-columns:repeat(6,1fr);gap:16px}img{width:100%;display:block;border-radius:14px}a{color:#1952ac}figure{margin:0}figcaption{padding:8px}section{break-inside:avoid}.video{display:flex;gap:24px;flex-wrap:wrap}video{width:min(330px,100%);border-radius:18px;background:white}pre{white-space:pre-wrap;font:inherit;line-height:1.6}details{background:white;border-radius:12px;padding:16px;margin-top:16px}@media(max-width:900px){.grid{grid-template-columns:repeat(2,1fr)}main{padding:16px}}</style><main><h1>Tacet · Матеріали App Store</h1><p>Версія 1.0 (84). Англійська — основна мова підготовки. Це готові місцеві файли; завантаження до Apple ще не підтверджене.</p><h2>Короткий ролик · 20 секунд</h2><p>Справжнє виправлення та перемикання мови. Без звуку, для автоматичного відтворення.</p><div class="video">';
for(const k of ['en','uk'])html+=`<figure><video controls playsinline preload="metadata" src="video/renders/tacet-${k}-app-store.mp4"></video><figcaption>${k==='en'?'English':'Українська'} · <a href="video/renders/tacet-${k}-social.mp4">1080×1920</a></figcaption></figure>`;
html+='</div>';
for(const [key,c] of Object.entries(locales)){
 html+=`<section id="${key}"><h2>${c.name} · ${c.storeLocale}</h2><div class="grid">`;
 for(const [i,n] of names.entries()){const file=`${String(i+1).padStart(2,'0')}-${n}.png`;html+=`<figure><a href="screenshots/${c.storeLocale}/1320x2868/${file}"><img loading="eager" src="screenshots/${c.storeLocale}/1320x2868/${file}" alt="${c.headline[i].replaceAll('\n',' ')}"></a><figcaption>${i+1} · <a href="screenshots/${c.storeLocale}/1206x2622/${file}">1206×2622</a></figcaption></figure>`;}
 html+=`</div><details><summary>Опис і тексти</summary><p>${c.subtitle}</p><p>${c.promo}</p><pre>${c.description}</pre></details></section>`;
}
html+='</main></html>';await fs.writeFile(path.join(root,'index.html'),html);
const browser=await chromium.launch({headless:true});
try{const page=await browser.newPage({viewport:{width:1800,height:850},deviceScaleFactor:1});await page.goto(pathToFileURL(path.join(root,'index.html')).href);await page.locator('img').last().waitFor();await page.evaluate(()=>Promise.all([...document.images].map(i=>i.decode())));await fs.mkdir(path.join(root,'evidence/sheets'),{recursive:true});for(const key of Object.keys(locales)){await page.locator('#'+key).screenshot({path:path.join(root,'evidence/sheets',key+'.png')});}console.log(JSON.stringify({gallery:'marketing/app-store84/index.html',locale_sheets:12}));}finally{await browser.close();}
