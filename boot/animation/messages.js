#!/usr/bin/env node
// Draw the lines of text that the boot animation shows under the tablet after an update.
//   node boot/animation/messages.js [output folder]
// Needs Playwright with Chromium, curl and ImageMagick.
const fs=require('fs'),path=require('path');
const {execFileSync:run}=require('child_process');
const {chromium}=require('playwright');
const loadFont=require('./font');

const OUT=path.resolve(process.argv[2]||path.join(__dirname,'../../device/microsoft/surface-common/bootanimation'));
// Named after the values of vendor.surface.update (see boot_control/BootControl.cpp)
const MESSAGES={
  starting:'Finishing the update',
  failed:'The update didn\u2019t start. Going back to the previous version'};
const SIZE=44,HEIGHT=64;   // pixels, on the animation's 2160x1440 frame

(async()=>{
  const browser=await chromium.launch(),page=await browser.newPage();
  await page.evaluate(async font=>{
    document.fonts.add(await new FontFace('Urbanist',`url(data:font/ttf;base64,${font})`,{weight:'100 900'}).load())},
    loadFont().toString('base64'));
  for(const [name,text] of Object.entries(MESSAGES)){
    const png=await page.evaluate(([text,size,h])=>{
      const e=document.createElement('canvas'),font=`500 ${size}px Urbanist`;
      let c=e.getContext('2d',{alpha:false});c.font=font;
      e.width=Math.ceil(c.measureText(text).width)+8;e.height=h;
      c.fillStyle='#000';c.fillRect(0,0,e.width,h);
      c.font=font;c.fillStyle='#b9c7dc';c.textAlign='center';c.textBaseline='middle';c.fillText(text,e.width/2,h/2);
      return e.toDataURL('image/png').split(',')[1]},[text,SIZE,HEIGHT]);
    const file=path.join(OUT,`update-${name}.png`);
    fs.writeFileSync(file,Buffer.from(png,'base64'));
    run('mogrify',['-strip','-define','png:color-type=2',file]);
    console.log(file)}
  await browser.close();
})().catch(e=>{console.error(e);process.exit(1)});
