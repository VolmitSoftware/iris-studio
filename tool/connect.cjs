// Connects to a server of the same Iris version, another one and none, and to one without a catalog.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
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
  const visit=await open(browser,width,{hold:true});
  const {server,page,button,click,fits}=visit;
  await rename(page,'Local Highlands');
  await click('Server snapshot');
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
  await close(visit);
}

async function otherVersion(browser,width) {
  for(const [version,shown] of [['4.3.9','4.3.9'],[undefined,'unknown']]) {
    const visit=await open(browser,width,{version});
    const {page,button,click,fits}=visit;
    await rename(page,'Local Highlands');
    await click('Server snapshot');
    await page.getByText(`Iris ${shown}   /   Studio ${studio}`,{exact:true}).waitFor();
    await page.getByText('Apply needs the same version of Iris and Studio.',{exact:true}).waitFor();
    await refused(page);
    await fits();
    if(version) await page.screenshot({path:`build/connect-${width}.png`});
    await click('Check for updates');
    await page.getByText('Your draft includes the latest server changes.').waitFor();
    await refused(page);
    await click('Disconnect');
    await page.getByText('Disconnected. Your local draft is still open.',{exact:true}).waitFor();
    await close(visit);
  }
}

async function withoutCatalog(browser,width) {
  const visit=await open(browser,width,{catalog:503});
  const {server,page,button,click}=visit;
  await click('Server snapshot');
  await click('Check for updates');
  await page.getByText('Your draft includes the latest server changes.').waitFor();
  assert.equal(server.catalogs(),2);
  assert.equal(await page.getByText(/catalog|busy|unavailable/i).count(),0);
  await button('Disconnect').waitFor();
  await close(visit);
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
  } finally {
    await browser.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
