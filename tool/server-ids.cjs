// The choices of a setting come from the connected server, and from the app data without one.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const {open,close}=require('./fake-iris.cjs');

async function choose(browser,width,catalog) {
  const tab=await open(browser,width,{catalog,incomplete:['itemsadder']});
  const {server,page,button,click,side,visit}=tab;
  const row=id=>page.getByRole('option',{name:id,exact:true});
  const list=async()=>{
    await click('Edit derivative');
    await page.getByRole('combobox').waitFor();
  };
  const disconnect=async()=>{
    await visit('Connection');
    await click('Forget server');
    // The ids go with the last chance to undo.
    await click('Dismiss');
    await side('Pack');
  };
  await click('Search everywhere');
  const search=page.locator('input[name="Search pack, settings and actions"]');
  await search.fill('biomes/meadow.json');
  await search.press('Enter');
  await page.locator('input[name="Find a setting"]').fill('derivative');
  await button('Edit derivative').waitFor();
  // A busy server is asked again.
  assert(catalog===200 ? server.catalogs()===1 : server.catalogs()>0);

  if(catalog===200) {
    await list();
    await row('demo:crystal_fields').waitFor();
    assert.equal(await page.getByRole('option').count(),2);
    await tab.fits();
    await page.screenshot({path:`build/server-ids-${width}.png`});
    await page.keyboard.press('Escape');
    await visit('Server changes');
    await page.getByText('Blocks not read itemsadder',{exact:true}).waitFor();
    await tab.fits();
    if(width>500) {
      // The side pane takes the states of a block from the same ids.
      await side('Pack');
      const filter=page.locator('input[name="Find a setting"]');
      await filter.fill('');
      for(const name of ['layers','Item 1','palette','Item 1','data']) {
        await page.getByText(name,{exact:true}).last().click({force:true});
      }
      await filter.fill('axis');
      await page.getByText('Layers 1 › Palette 1 › Data › Axis',{exact:true}).waitFor();
      assert.equal(await button('Rename key').count(),0);
      await disconnect();
      await button('Rename key').waitFor();
      await filter.fill('');
      await click('Root');
    } else {
      await disconnect();
      await click('Toggle sidebar');
    }
  }
  await list();
  await row('minecraft:plains').waitFor();
  assert(await page.getByRole('option').count()>2);
  assert.equal(await row('demo:crystal_fields').count(),0);
  await close(tab);
}

async function main() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  try {
    for(const width of [1440,390]) {
      for(const catalog of [200,503]) await choose(browser,width,catalog);
      console.log(`Chose from the ids of the server and of the app data at ${width}px.`);
    }
  } finally {
    await browser.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
