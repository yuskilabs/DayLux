const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();
for (const [f,o,w,h,s] of [['b_claro.html','b_claro.png',1900,500,1],['b_oscuro.html','b_oscuro.png',1900,500,1],['icon.html','icon.png',1024,1024,1],['hero.html','hero.png',1280,400,1],['hero.html','hero2x.png',1280,400,2],['icon_dark.html','icon_dark.png',1024,1024,1],['layer.html','layer.png',1024,1024,1]]){
const p=await b.newPage({viewport:{width:w,height:h},deviceScaleFactor:s});await p.goto('file://'+process.cwd()+'/'+f);await p.evaluate(()=>document.fonts.ready);await p.waitForTimeout(400);await p.screenshot({path:o,omitBackground:true});await p.close()}
await b.close()})()
