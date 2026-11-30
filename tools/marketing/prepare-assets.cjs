// Run from Portfolio so its existing sharp dependency resolves.
// Usage: node /path/to/prepare-assets.cjs /path/to/Portfolio
const path = require('node:path');
const fs = require('node:fs/promises');
const portfolio = path.resolve(process.argv[2]);
const sharp = require(path.join(portfolio, 'node_modules/sharp'));
const app = path.resolve(__dirname, '../..');
const captures = path.join(app, 'build/marketing/captures');
const out = path.join(portfolio, 'mac-sound-manager/assets');
(async () => {
  const main = path.join(captures,'main.png');
  await sharp(main).webp({quality:92}).toFile(path.join(out,'app-window.webp'));
  await sharp(main).extract({left:1020,top:80,width:1020,height:890}).webp({quality:94}).toFile(path.join(out,'equalizer.webp'));
  await sharp(main).extract({left:1020,top:970,width:1020,height:350}).webp({quality:94}).toFile(path.join(out,'background-volume.webp'));
  await sharp(path.join(captures,'devices.png')).extract({left:0,top:80,width:1020,height:464}).webp({quality:94}).toFile(path.join(out,'system-devices.webp'));
  await sharp(path.join(captures,'menu.png')).extract({left:0,top:64,width:876,height:700}).webp({quality:94}).toFile(path.join(out,'menu-bar.webp'));
  await sharp(path.join(captures,'settings.png')).extract({left:20,top:84,width:800,height:340}).webp({quality:94}).toFile(path.join(out,'settings.webp'));
  const button = await sharp(main).extract({left:1620,top:220,width:380,height:60}).png().toBuffer();
  const routing = await sharp(path.join(captures,'routing.png')).composite([{input:button,left:1620,top:220}]).png().toBuffer();
  await sharp(routing).extract({left:1020,top:80,width:1020,height:375}).webp({quality:94}).toFile(path.join(out,'routing.webp'));
  for(const [from,to] of [['app-window.webp','mixer.webp'],['menu-bar.webp','menu-bar.webp'],['system-devices.webp','system-devices.webp']]) {
    await fs.copyFile(path.join(out,from),path.join(app,'Design/Screenshots',to));
  }
  for (const name of ['app-window','equalizer','background-volume','system-devices','menu-bar','settings','routing']) {
    const m=await sharp(path.join(out,name+'.webp')).metadata();
    console.log(name, m.width, m.height);
  }
})().catch(e=>{console.error(e);process.exitCode=1});
