#!/usr/bin/env node
// Render kickstand.js into the bootanimation.zip that the Android build installs.
//   node boot/animation/render.js [output.zip]
// Needs Playwright with Chromium, curl, ImageMagick and zip. Run it again after changing kickstand.js.
const fs=require('fs'),os=require('os'),path=require('path'),crypto=require('crypto');
const {execFileSync:run}=require('child_process');
const {chromium}=require('playwright');

const OUT=path.resolve(process.argv[2]||path.join(__dirname,'../../device/microsoft/surface-common/bootanimation/bootanimation.zip'));
const WIDTH=2160,HEIGHT=1440,FPS=30;
// Urbanist (SIL Open Font License), pinned
const FONT_URL='https://raw.githubusercontent.com/google/fonts/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl/urbanist/Urbanist%5Bwght%5D.ttf';
const FONT_SHA='748362d51eb276840e9f0023cd2d98299bf709a95fb3a5ae4ffcb624c638ebb9';

(async()=>{
  const tmp=fs.mkdtempSync(path.join(os.tmpdir(),'bootanimation-'));
  const ttf=path.join(tmp,'font.ttf'),dir=path.join(tmp,'zip');
  run('curl',['-sfL',FONT_URL,'-o',ttf]);
  const font=fs.readFileSync(ttf);
  if(crypto.createHash('sha256').update(font).digest('hex')!==FONT_SHA)throw Error('font checksum does not match');

  const browser=await chromium.launch(),page=await browser.newPage();
  await page.addScriptTag({content:fs.readFileSync(path.join(__dirname,'kickstand.js'),'utf8')});
  const time=await page.evaluate(async([font,w,h])=>{
    const f=new FontFace('Urbanist',`url(data:font/ttf;base64,${font})`,{weight:'100 900'});
    document.fonts.add(await f.load());
    const big=Object.assign(document.createElement('canvas'),{width:w,height:h}),c=big.getContext('2d',{alpha:false,willReadFrequently:true});
    const cut=document.createElement('canvas'),k=cut.getContext('2d',{alpha:false});
    // One frame as a PNG, trimmed to the part that isn't black, with its trim.txt line
    window.shot=(t,e)=>{
      c.setTransform(w/W,0,0,h/H,0,0);c.globalAlpha=1;c.fillStyle='#000';c.fillRect(0,0,W,H);
      if(e<1)draw(c,t,e);
      // Drop the lowest bit: it only holds the browser's gradient dithering, which doubles the file size
      const img=c.getImageData(0,0,w,h),p=new Uint32Array(img.data.buffer);
      for(let i=0;i<p.length;i++)p[i]&=0xfffefefe;
      c.putImageData(img,0,0);
      let x0=w,x1=-1,y0=h,y1=-1;
      for(let y=0,i=0;y<h;y++)for(let x=0;x<w;x++,i++)if(p[i]!==0xff000000){if(x<x0)x0=x;if(x>x1)x1=x;if(y<y0)y0=y;y1=y}
      if(x1<0){x0=y0=0;x1=y1=1}
      cut.width=x1-x0+1;cut.height=y1-y0+1;k.drawImage(big,-x0,-y0);
      return[`${cut.width}x${cut.height}+${x0}+${y0}`,cut.toDataURL('image/png').split(',')[1]]};
    return{INTRO,LOOP,END,SWEEP}},[font.toString('base64'),WIDTH,HEIGHT]);

  // The loop's still part is a pause, so its frames don't take up memory.
  const intro=Math.round(time.INTRO*FPS),loop=Math.round(time.LOOP*FPS),moving=Math.ceil(loop*time.SWEEP),end=Math.round(time.END*FPS);
  const parts=[
    {row:'c 1 0',n:intro,at:i=>[i/FPS,0]},
    {row:`c 0 ${loop-moving}`,n:moving,at:i=>[time.INTRO+i/FPS,0]},
    {row:'c 1 0',n:end+1,at:i=>[time.INTRO+time.LOOP+i/FPS,i/end]}];
  for(const [n,p] of parts.entries()){
    const d=path.join(dir,'part'+n),trim=[];fs.mkdirSync(d,{recursive:true});
    for(let i=0;i<p.n;i++){
      const [line,png]=await page.evaluate(a=>shot(...a),p.at(i));
      trim.push(line);fs.writeFileSync(path.join(d,String(i).padStart(4,'0')+'.png'),Buffer.from(png,'base64'))}
    fs.writeFileSync(path.join(d,'trim.txt'),trim.join('\n')+'\n')}
  await browser.close();
  // Recompress: the browser writes large PNGs
  run('sh',['-c',`find part* -name '*.png' -print0 | xargs -0 -n 8 -P ${os.cpus().length} mogrify -strip -define png:color-type=2 -define png:compression-level=9`],{cwd:dir});
  fs.writeFileSync(path.join(dir,'desc.txt'),`${WIDTH} ${HEIGHT} ${FPS}\n`+parts.map((p,n)=>`${p.row} part${n}\n`).join(''));

  // Android needs the files stored uncompressed and the frames in order.
  const files=run('find',['desc.txt','part0','part1','part2','-type','f'],{cwd:dir}).toString().trim().split('\n').sort();
  fs.mkdirSync(path.dirname(OUT),{recursive:true});fs.rmSync(OUT,{force:true});
  run('zip',['-0','-X','-q',OUT,...files],{cwd:dir});
  fs.rmSync(tmp,{recursive:true});
  console.log(OUT,(fs.statSync(OUT).size/1e6).toFixed(1)+' MB');
})().catch(e=>{console.error(e);process.exit(1)});
