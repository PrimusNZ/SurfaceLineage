// Downloads the font of the boot animation and checks it: Urbanist (SIL Open Font License), pinned
const crypto=require('crypto');
const {execFileSync:run}=require('child_process');
const FONT_URL='https://raw.githubusercontent.com/google/fonts/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/ofl/urbanist/Urbanist%5Bwght%5D.ttf';
const FONT_SHA='748362d51eb276840e9f0023cd2d98299bf709a95fb3a5ae4ffcb624c638ebb9';

module.exports=()=>{
  const font=run('curl',['-sfL',FONT_URL],{maxBuffer:1<<26});
  if(crypto.createHash('sha256').update(font).digest('hex')!==FONT_SHA)throw Error('font checksum does not match');
  return font};
