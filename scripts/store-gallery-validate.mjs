// Verify the delivered local gallery at phone width.
// Перевірити кінцеву місцеву галерею на ширині телефона.
import fs from 'node:fs/promises';
import {createRequire} from 'node:module';
const require=createRequire(process.cwd()+'/package.json');
const {chromium}=require('playwright');
const browser=await chromium.launch({headless:true});
try {
 const page=await browser.newPage({viewport:{width:390,height:844}});
 await page.goto('file://'+process.cwd()+'/marketing/app-store84/index.html');
 const report=await page.evaluate(async()=>{
  await Promise.all([...document.images].map(i=>i.decode()));
  const videos=[];
  for(const v of document.querySelectorAll('video')){
   if(v.readyState<1)await new Promise((ok,bad)=>{v.addEventListener('loadedmetadata',ok,{once:true});v.addEventListener('error',()=>bad(Error(v.src)),{once:true});});
   videos.push({src:v.getAttribute('src'),width:v.videoWidth,height:v.videoHeight,duration:v.duration});
  }
  return {width:innerWidth,scrollWidth:document.documentElement.scrollWidth,images:document.images.length,videos,sections:document.querySelectorAll('section').length};
 });
 if(report.scrollWidth>390||report.images!==72||report.sections!==12||report.videos.length!==24)throw Error(JSON.stringify(report));
 await page.screenshot({path:'marketing/app-store84/promo-v2/evidence/gallery-mobile.png',fullPage:false});
 await fs.writeFile('marketing/app-store84/promo-v2/evidence/gallery.json',JSON.stringify(report,null,2)+'\n');
 console.log(JSON.stringify({width:report.width,scrollWidth:report.scrollWidth,images:report.images,videos:report.videos.length,sections:report.sections}));
}finally{await browser.close();}
