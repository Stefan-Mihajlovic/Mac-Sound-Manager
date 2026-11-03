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
  // The existing, unchanged native title bar replaces the macOS window-sharing
  // indicator and cursor injected by capture. All app content is newly captured.
  const chrome = await sharp(path.join(out, 'app-window.webp')).extract({left:0,top:0,width:2040,height:80}).png().toBuffer();
  const main = await sharp(path.join(captures,'main.png')).composite([{input:chrome,left:0,top:0}]).png().toBuffer();
  await sharp(main).webp({quality:92}).toFile(path.join(out,'app-window.webp'));
  await sharp(main).extract({left:1020,top:80,width:1020,height:1010}).webp({quality:94}).toFile(path.join(out,'equalizer.webp'));
  await sharp(path.join(captures,'devices.png')).extract({left:0,top:80,width:1020,height:464}).webp({quality:94}).toFile(path.join(out,'system-devices.webp'));
  await sharp(path.join(captures,'menu.png')).extract({left:0,top:64,width:876,height:700}).webp({quality:94}).toFile(path.join(out,'menu-bar.webp'));
  await sharp(path.join(captures,'settings.png')).extract({left:20,top:84,width:800,height:340}).webp({quality:94}).toFile(path.join(out,'settings.webp'));
  const button = await sharp(main).extract({left:1620,top:220,width:380,height:60}).png().toBuffer();
  const routing = await sharp(path.join(captures,'routing.png')).composite([{input:button,left:1620,top:220}]).png().toBuffer();
  await sharp(routing).extract({left:1020,top:80,width:1020,height:375}).webp({quality:94}).toFile(path.join(out,'routing.webp'));
  for(const [from,to] of [['app-window.webp','mixer.webp'],['menu-bar.webp','menu-bar.webp'],['system-devices.webp','system-devices.webp']]) {
    await fs.copyFile(path.join(out,from),path.join(app,'Design/Screenshots',to));
  }
  for (const name of ['app-window','equalizer','system-devices','menu-bar','settings','routing']) {
    const m=await sharp(path.join(out,name+'.webp')).metadata();
    console.log(name, m.width, m.height);
  }
})().catch(e=>{console.error(e);process.exitCode=1});
