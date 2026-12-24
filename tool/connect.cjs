// Connects to a server of the same Iris version, another one and none, and to one without a catalog.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const {press,quiet}=require('./controls.cjs');
const {open,close,studio}=require('./fake-iris.cjs');

async function rename(page,name) {
  await page.keyboard.press('ControlOrMeta+E');
  const input=page.locator('input[name="name"]').first();
  await input.fill(name);
  await input.press('Enter');
}

// A disabled action is drawn as text without a button.
async function refused(page) {
  await page.getByText('Review Apply',{exact:true}).waitFor();
  assert.equal(await page.getByRole('button',{name:'Review Apply',exact:true}).count(),0);
}

async function sameVersion(browser,width) {
  const tab=await open(browser,width,{hold:true});
  const {server,page,button,click,visit,fits}=tab;
  await rename(page,'Local Highlands');
  await visit('Server changes');
  await button('Review Apply').waitFor();
  assert.equal(await page.getByText(/Studio \d/).count(),0);
  // The project is open and edited while the ids of the server are still on their way.
  assert.equal(server.catalogs(),1);
  server.state.hold=false;
  server.release();
  await click('Check for updates');
  await page.getByText('Your draft includes the latest server changes.').waitFor();
  assert.equal(server.catalogs(),2);
  await fits();
  await click('Review Apply');
  await page.getByText('Replace these files on the server',{exact:true}).first().waitFor();
  await fits();
  await close(tab);
}

async function otherVersion(browser,width) {
  for(const [version,shown] of [['4.3.9','4.3.9'],[undefined,'unknown']]) {
    const tab=await open(browser,width,{version});
    const {page,button,click,visit,fits}=tab;
    await rename(page,'Local Highlands');
    await visit('Server changes');
    await page.getByText(`Iris ${shown}   /   Studio ${studio}`,{exact:true}).waitFor();
    await page.getByText('Apply needs the same version of Iris and Studio.',{exact:true}).waitFor();
    await refused(page);
    await fits();
    if(version) await page.screenshot({path:`build/connect-${width}.png`});
    await click('Check for updates');
    await page.getByText('Your draft includes the latest server changes.').waitFor();
    await refused(page);
    await visit('Connection');
    await click('Disconnect');
    await page.getByText('Disconnected. Your local draft is still open.',{exact:true}).waitFor();
    await close(tab);
  }
}

async function withoutCatalog(browser,width) {
  const tab=await open(browser,width,{catalog:503});
  const {server,page,button,click,visit}=tab;
  await visit('Server changes');
  await click('Check for updates');
  await page.getByText('Your draft includes the latest server changes.').waitFor();
  assert.equal(server.catalogs(),2);
  assert.equal(await page.getByText(/catalog|busy|unavailable/i).count(),0);
  await visit('Connection');
  await button('Disconnect').waitFor();
  await close(tab);
}

// The panel closes over the pack list and leaves the pointer on one of its rows.
async function quietImport(browser) {
  const folders=['blocks','caves','entities','expressions','generators','loot','markers','mods','procedural','spawners',
    'structures','villagers','jigsaw-pieces','jigsaw-pools','snippet/biome-palette','snippet/loot','snippet/noise','snippet/style'];
  const files=Object.fromEntries(folders.map(folder=>[`demo/${folder}/a.json`,{}]));
  const tab=await open(browser,1000,{files});
  const {server,page,button,click,visit}=tab;
  await click('Pack');
  await visit('Server changes');
  server.state.files={...files,'demo/regions/plains.json':{name:'Incoming',landBiomes:['meadow']}};
  await click('Check for updates');
  await button('Import selected (1)').waitFor();
  await press(page,'Import selected (1)');
  await button('Import selected (1)').waitFor({state:'detached'});
  await quiet(page);
  await close(tab);
}

// The readout under the pointer, the position and the draft state all change their width.
async function steadyFooter(browser,width) {
  const tab=await open(browser,width,{});
  const {page,button,click}=tab;
  const field=page.getByLabel('Biomes map field',{exact:true});
  const names=['Export dimension','Shortcuts'];
  const spots=()=>Promise.all(names.map(async name=>Math.round((await button(name).boundingBox()).x)));
  await field.waitFor();
  await page.mouse.move(1,1);
  const before=await spots();
  const box=await field.boundingBox();
  for(const part of [.2,.5,.8]) {
    await page.mouse.move(box.x+box.width*part,box.y+box.height*part,{steps:4});
    await page.getByText(/   X -?\d+   Z -?\d+/).waitFor();
    assert.deepEqual(await spots(),before,`Footer buttons moved at ${width}px`);
  }
  await page.screenshot({path:`build/footer-${width}.png`});
  await click('Zoom in');
  await field.press('ArrowLeft');
  await rename(page,'Local Highlands');
  assert.deepEqual(await spots(),before,`Footer buttons moved at ${width}px`);
  await close(tab);
}

async function main() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  try {
    for(const width of [1440,390]) {
      await sameVersion(browser,width);
      await otherVersion(browser,width);
      await withoutCatalog(browser,width);
      console.log(`Connected at ${width}px with the same, another and no Iris version, and without a catalog.`);
    }
    await quietImport(browser);
    for(const width of [1440,700]) await steadyFooter(browser,width);
    console.log('Footer buttons stay in place.');
  } finally {
    await browser.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
