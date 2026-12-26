// SurfaceLineage boot animation: a tablet stands up on its kickstand and its screen wakes. When
// Android is ready the LineageOS logo shows on the screen, then everything fades to black.
// Drawn on a 1080x720 canvas; render.js scales it to the frame size and saves the frames.
const W=1080,H=720,TAU=Math.PI*2;
const INTRO=3,LOOP=3,END=4;   // seconds
const SWEEP=.5;                 // part of the loop in which light crosses the screen; the rest is still
const cl=(x,a=0,b=1)=>Math.min(b,Math.max(a,x)),out=x=>1-Math.pow(1-cl(x),3),io=x=>{x=cl(x);return x*x*(3-2*x)},mix=(a,b,k)=>a+(b-a)*k;
const FONT='px Urbanist';
// Letters rise in one after another
function word(c,y,size,t){
  const s='SurfaceLineage';c.font='500 '+size+FONT;c.textBaseline='alphabetic';c.textAlign='left';
  const x0=(W-c.measureText(s).width)/2;
  for(let i=0;i<s.length;i++){const k=out((t-i*.045)/.7);if(k<=0)continue;
    c.globalAlpha=k;c.fillStyle='#eef4ff';c.fillText(s[i],x0+c.measureText(s.slice(0,i+1)).width-c.measureText(s[i]).width,y+(1-k)*18)}
  c.globalAlpha=1}
// LineageOS logo (48x24) from github.com/LineageOS/www, as outlines that can be put in perspective
const LOGO='M40,12a4,4,0,0,0-3,1.33l-.23-.09A29.62,29.62,0,0,0,32,11.81h0a8,8,0,0,0-16,0l-.22,0a29.53,29.53,0,0,0-4.6,1.39l-.23.09a4,4,0,1,0,.93,1.78h0a27.62,27.62,0,0,1,4.29-1.29,8,8,0,0,0,15.57,0,27.55,27.55,0,0,1,4.29,1.28h0A4,4,0,1,0,40,12ZM8,18a2,2,0,1,1,2-2A2,2,0,0,1,8,18Zm16,0a6,6,0,1,1,6-6A6,6,0,0,1,24,18Zm16,0a2,2,0,1,1,2-2A2,2,0,0,1,40,18ZM27,12a3,3,0,1,1-3-3A3,3,0,0,1,27,12Z';
const outlines=(()=>{
  // Give each outline its own absolute start, then walk along it
  const d=LOGO.replace('Zm16,0a6','ZM24,18a6').replace('Zm16,0a2','ZM40,18a2');
  return d.split(/(?=M)/).map(o=>{const e=document.createElementNS('http://www.w3.org/2000/svg','path');e.setAttribute('d',o);
    const len=e.getTotalLength(),n=Math.ceil(len*8);return Array.from({length:n},(_,i)=>{const q=e.getPointAtLength(len*i/n);return[q.x,q.y]})})})();
// t: seconds since the start; e: 0 to 1 through the ending
function draw(c,t,e){
   const k=io((t-.5)/1.3),th=mix(.03,1.08,k),TW=3,TH=2,yaw=.62,pit=.3,gone=io(e*END-(END-1)),on=io((t-1.6)/.8);
   const P=(x,d,z)=>{const X=x*Math.cos(yaw)+d*Math.sin(yaw),D=-x*Math.sin(yaw)+d*Math.cos(yaw),Y=z*Math.cos(pit)+D*Math.sin(pit),Z=9+D*Math.cos(pit)-z*Math.sin(pit),s=1330/Z;return[W/2-58+X*s,430-Y*s]};
   const F=(u,v,o=0)=>P((u-.5)*TW,v*TH*Math.cos(th)+o*Math.sin(th),v*TH*Math.sin(th)-o*Math.cos(th)+.04);
   const path=a=>{c.beginPath();a.forEach((p,i)=>i?c.lineTo(...p):c.moveTo(...p));c.closePath()};
   const rr=(o,m)=>{const a=[],r=.09;[[1-m,1-m,0],[m,1-m,1],[m,m,2],[1-m,m,3]].forEach(([u,v,q])=>{for(let i=0;i<=6;i++){const g=(q+i/6)*Math.PI/2,sx=q===0||q===3?-1:1,sy=q<2?-1:1;a.push(F(u+sx*r/TW+Math.cos(g)*r/TW,v+sy*r/TH+Math.sin(g)*r/TH,o))}});return a};
   c.globalAlpha=1;c.lineJoin='round';
   const f=P(0,TH*.5*Math.cos(th),0);c.save();c.translate(...f);c.scale(1,.3);const sh=c.createRadialGradient(0,0,0,0,0,330);sh.addColorStop(0,'#2a7bd055');sh.addColorStop(1,'#0000');c.fillStyle=sh;c.globalAlpha*=.3+.7*on;c.fillRect(-340,-340,680,680);c.restore();
   const foot=x=>P(x,TH*Math.cos(th),0),hin=u=>F(u,.5,.08);
   path([hin(.04),hin(.96),foot(.46*TW),foot(-.46*TW)]);c.fillStyle='#39465a';c.fill();c.strokeStyle='#8fa3bf';c.lineWidth=2;c.stroke();
   path(rr(.09,0));c.fillStyle='#5b6a80';c.fill();c.strokeStyle='#8fa3bf';c.stroke();
   path(rr(0,0));c.fillStyle='#11151c';c.fill();c.strokeStyle='#d5e2f5';c.lineWidth=2.5;c.stroke();
   path([F(.05,.07),F(.95,.07),F(.95,.93),F(.05,.93)]);const a=F(0,1),b=F(1,0),q=c.createLinearGradient(...a,...b);q.addColorStop(0,'#2c7df0');q.addColorStop(1,'#1fb5ac');
   const base=c.globalAlpha;c.globalAlpha=base*on;c.fillStyle=q;c.fill();
   if(t>=INTRO&&!e){const s=((t-INTRO)%LOOP)/LOOP,m=mix(-.5,1.5,io(s/SWEEP));c.save();c.clip();path([F(m-.2,0),F(m+.08,0),F(m+.3,1),F(m+.02,1)]);const l=F(m-.1,.5),r=F(m+.2,.5),w=c.createLinearGradient(...l,...r);w.addColorStop(0,'#fff0');w.addColorStop(.5,'#ffffff80');w.addColorStop(1,'#fff0');c.fillStyle=w;c.fill();c.restore()}
   const logo=io(e*END/.5);
   if(logo>0){const z=.62*mix(.9,1,logo);c.globalAlpha=base*logo;c.fillStyle='#fff';c.beginPath();
     for(const o of outlines){o.forEach(([x,y],i)=>{const q=F(.5+(x-24)/48*z,.5-(y-12)/48*z*TW/TH);i?c.lineTo(...q):c.moveTo(...q)});c.closePath()}
     c.fill('evenodd')}
   c.globalAlpha=1;word(c,618,76,t-1.7);
   // Fade the finished picture as a whole, so the parts behind don't show through
   c.globalAlpha=1-out(t/.6)*(1-gone);c.fillStyle='#000';c.fillRect(0,0,W,H);c.globalAlpha=1}
