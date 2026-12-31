// Pairs servers by their links and works with their packs through breaks, changes on both sides, Apply and Forget.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const {press,quiet}=require('./controls.cjs');
const {Server,close,home,open,studio,visit}=require('./fake-iris.cjs');

const json=(server,file)=>JSON.parse(server.state.packs.demo[file]);
const until=async (done,what)=>{
  for(let i=0; i<400; i++) {
    if(await done()) return;
    await new Promise(next=>setTimeout(next,25));
  }
  assert.fail('Never: '+what);
};
const go=(page,link)=>page.evaluate(hash=>{ location.hash=hash; },new URL(link).hash);

async function named(page) {
  await page.keyboard.press('ControlOrMeta+E');
  return page.locator('input[name="name"]').first();
}
async function rename(page,name) {
  const input=await named(page);
  await input.fill(name);
  await input.press('Enter');
}

// A disabled action is drawn as text without a button.
async function refused({page,button}) {
  await page.getByText('Apply to server',{exact:true}).waitFor();
  assert.equal(await button('Apply to server').count(),0);
}

// One press opens the pack. The link leaves the address before that, and nobody is asked.
async function byLink(browser,width) {
  const server=new Server(), tab=await visit(browser,{width,servers:[server],at:new URL(server.link({pack:'demo'})).hash});
  const {page,button,text,fits}=tab;
  await text('Pair Twin Peaks').waitFor();
  assert.equal(page.url(),home);
  assert.deepEqual(server.calls,[]);
  assert.equal(server.sockets.size,0);
  await fits();
  await until(()=>page.evaluate(()=>document.activeElement.textContent==='Pair'),'the focus on Pair');
  await page.keyboard.press('Enter');
  await button('Shortcuts').waitFor();
  assert.equal(server.asked('pair'),1);
  assert.match(server.client,/^Chrome on /);
  await fits();
  await until(()=>server.sockets.size===1 && [...server.sockets][0].streams.size===1,'one stream');
  // The pairing stays, and so does the pack.
  await tab.click('Projects');
  await button('Create dimension').waitFor();
  await page.reload();
  await tab.click('Open demo of Twin Peaks');
  await button('Shortcuts').waitFor();
  await until(()=>server.sockets.size===1 && [...server.sockets][0].streams.size===1,'the stream of the reloaded page');
  assert.equal(server.asked('pair'),1);
  assert.equal(server.asked('packs/demo/files'),1);
  // The same link does not work twice, and a wrong one is no link.
  await go(page,home+'#/pair/IRS1.broken');
  await text('This is not a pairing link.').waitFor();
  await fits();
  await page.keyboard.press('Escape');
  await page.getByText('Pairing link',{exact:true}).waitFor({state:'detached'});
  await close(tab);
}

async function changes(browser,width) {
  const tab=await open(browser,width), {server,page,button,click,text,visit:show,fits}=tab;
  // What only the server changed comes in by itself and can be undone.
  server.write('demo',{'dimensions/demo.json':{name:'Server Highlands',regions:['plains']}});
  await until(async()=>await (await named(page)).inputValue()==='Server Highlands','the name of the server');
  await click('Undo');
  await until(async()=>await (await named(page)).inputValue()==='Demo','the name before');
  await click('Redo');
  // What both changed waits for a choice.
  await rename(page,'Local Highlands');
  await show('Server changes');
  await button('Apply to server').waitFor();
  server.write('demo',{'dimensions/demo.json':{name:'Other Highlands',regions:['plains']},'regions/plains.json':{name:'Wide',landBiomes:['meadow']}});
  await text('1 conflict with Twin Peaks').waitFor();
  await text('Changed in Studio and on Twin Peaks   ·   1').waitFor();
  await fits();
  await click('Keep local versions');
  await click('Apply to server');
  await text('Applied').waitFor();
  assert.equal(json(server,'dimensions/demo.json').name,'Local Highlands');
  assert.equal(json(server,'regions/plains.json').name,'Wide');
  await fits();
  // An Apply goes on through a break, and is done once.
  await rename(page,'After the break');
  await show('Server changes');
  await click('Apply to server');
  await until(()=>server.asked('packs/demo/apply')===2,'the second change');
  server.drop();
  await until(()=>server.applied===2,'the change after the break');
  await text('Applied').waitFor();
  assert.equal(json(server,'dimensions/demo.json').name,'After the break');
  // The restart of a server shows below, and what happened meanwhile comes in.
  server.stop();
  await button('Twin Peaks not reachable').waitFor();
  server.write('demo',{'regions/plains.json':{name:'While away',landBiomes:['meadow']}});
  server.start();
  await button('Twin Peaks not reachable').waitFor({state:'detached'});
  await until(()=>server.sockets.size===1 && [...server.sockets][0].streams.size===1,'the stream after the restart');
  assert.equal(server.applied,2);
  await close(tab);
}

async function otherVersion(browser,width) {
  for(const [version,shown] of [['4.3.9','4.3.9'],[undefined,'unknown']]) {
    const tab=await open(browser,width,{version}), {page,text,visit:show,fits}=tab;
    await rename(page,'Local Highlands');
    await show('Server changes');
    await text(`Iris ${shown}   /   Studio ${studio}`).waitFor();
    await text('Apply needs the same version of Iris and Studio.').waitFor();
    await text('Local changes   ·   1').waitFor();
    await refused(tab);
    await fits();
    await close(tab);
  }
}

// The project is open and edited while the ids of the server are still on their way, or never come.
async function withoutCatalog(browser,width) {
  for(const state of [{hold:true},{catalog:503}]) {
    const tab=await open(browser,width,state), {server,page,button,visit:show}=tab;
    await until(()=>server.catalogs()>0,'a question for the ids');
    await rename(page,'Local Highlands');
    await show('Server changes');
    await button('Apply to server').waitFor();
    assert.equal(await page.getByText(/catalog|busy|unavailable/i).count(),0);
    server.release();
    await close(tab);
  }
}

async function twoServers(browser,width) {
  const [peaks,build]=[new Server({packs:{demo:{'dimensions/demo.json':{name:'Demo',regions:[]}},coast:{'dimensions/coast.json':{name:'Coast',regions:[]}}}}),
    new Server({name:'Build server'})];
  const tab=await visit(browser,{width,servers:[peaks,build]}), {page,button,click,text,fits}=tab;
  await click('Pair a server');
  await text('/iris editor pair').waitFor();
  await page.getByLabel('Pairing link').fill(build.link({pack:'demo'}));
  await click('Pair');
  await button('Shortcuts').waitFor();
  await click('Projects');
  // A link without a pack shows what the server has.
  await go(page,peaks.link());
  await click('Pair');
  await button('Forget server').waitFor();
  await fits();
  // The list of servers has their packs. A phone shows one server at a time, with its packs on its page.
  await button('Open coast of Twin Peaks').waitFor();
  if(width<500) await click('Back');
  assert.equal(await button('Open demo of Twin Peaks').count(),1);
  assert.equal(await button('Open demo of Build server').count(),1);
  if(width>500) await click('Back');
  await button('Create dimension').waitFor();
  await text('Start from a template').waitFor();
  await click('Twin Peaks');
  await button('Forget server').waitFor();
  await click('Back');
  await click('Open coast of Twin Peaks');
  await button('Shortcuts').waitFor();
  assert.equal(await (await named(page)).inputValue(),'Coast');
  // The pairing ends on the server, and here.
  await tab.visit('Connection');
  peaks.revoke();
  await button('Pair again').waitFor();
  await button('Twin Peaks pairing ended').waitFor();
  await click('Pair again');
  await text('/iris editor pair pack=coast').waitFor();
  await page.getByLabel('Pairing link').fill(peaks.link());
  await click('Pair');
  await button('Pair again').waitFor({state:'detached'});
  await click('Forget server');
  await click('Undo');
  await button('Forget server').waitFor();
  assert.equal(peaks.tokens.size,1);
  await click('Forget server');
  await page.getByText('Forgot Twin Peaks.',{exact:true}).waitFor();
  await until(()=>peaks.tokens.size===0,'the end of the pairing on the server');
  assert.equal(build.tokens.size,1);
  await close(tab);
}

async function monitor(browser,width) {
  const job={generated:5120,total:160000,pending:32,rate:412.5,eta:375000,paused:false,failed:0,stopping:false,job:'a1b2',world:'overworld'};
  const tab=await open(browser,width,{pregen:job,about:{demo:{active:true,validated:Date.now(),errors:1,warnings:2}}});
  const {server,page,button,click,text,visit:show,fits}=tab;
  await show('Monitor');
  await text('In use by a running world').waitFor();
  await page.getByText(/^1 error   ·   2 warnings/).waitFor();
  await page.getByText(/^5,120 of 160,000 chunks/).waitFor();
  await fits();
  await click('Pause');
  await button('Resume').waitFor();
  assert.equal(server.state.pregen.paused,true);
  server.work({...server.state.pregen,generated:80000});
  await page.getByText(/^80,000 of 160,000 chunks/).waitFor();
  await click('Cancel pregeneration');
  await text('No job').waitFor();
  await close(tab);
}

// The list closes over the page and leaves the pointer on one of its rows.
async function quietImport(browser) {
  const tab=await open(browser,1000), {server,page,button,click,visit:show}=tab;
  await rename(page,'Local Highlands');
  await show('Server changes');
  server.write('demo',{'dimensions/demo.json':{name:'Server Highlands',regions:['plains']}});
  await button('Keep local versions').waitFor();
  await page.getByRole('button',{name:/Highlands/}).first().click();
  await button('Import selected (1)').waitFor();
  await press(page,'Import selected (1)');
  await button('Import selected (1)').waitFor({state:'detached'});
  await quiet(page);
  assert.equal(await (await named(page)).inputValue(),'Server Highlands');
  await close(tab);
}

// The readout under the pointer, the position and the draft state all change their width.
async function steadyFooter(browser,width) {
  const tab=await open(browser,width), {page,button,click}=tab;
  const field=page.getByLabel('Biomes map field',{exact:true});
  const spot=async()=>Math.round((await button('Shortcuts').boundingBox()).x);
  await field.waitFor();
  await page.mouse.move(1,1);
  const before=await spot();
  const box=await field.boundingBox();
  for(const part of [.2,.5,.8]) {
    await page.mouse.move(box.x+box.width*part,box.y+box.height*part,{steps:4});
    await page.getByText(/   X -?\d+   Z -?\d+/).waitFor();
    assert.equal(await spot(),before,`Shortcuts moved in the footer at ${width}px`);
  }
  await click('Zoom in');
  await field.press('ArrowLeft');
  await rename(page,'Local Highlands');
  assert.equal(await spot(),before,`Shortcuts moved in the footer at ${width}px`);
  await close(tab);
}

async function main() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  try {
    for(const width of [1440,390]) {
      for(const check of [byLink,changes,otherVersion,withoutCatalog,twoServers,monitor]) {
        await check(browser,width);
        console.log(`${check.name} at ${width}px`);
      }
    }
    await quietImport(browser);
    for(const width of [1440,700]) await steadyFooter(browser,width);
    console.log('Pairing, breaks, changes on both sides, Apply, Monitor and Forget work.');
  } finally {
    await browser.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
