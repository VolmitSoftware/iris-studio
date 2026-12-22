// The choices of a setting come from the connected server, and from the app data without one.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const {open,close}=require('./fake-iris.cjs');

async function visit(browser,width,catalog) {
  const tab=await open(browser,width,{catalog,incomplete:['itemsadder']});
  const {server,page,button,click}=tab;
  const row=id=>page.getByRole('option',{name:id,exact:true});
  const list=async()=>{
    await click('Edit derivative');
    await page.getByRole('combobox').waitFor();
  };
  await click('Search everywhere');
  const search=page.locator('input[name="Search files, settings and actions"]');
  await search.fill('biomes/meadow.json');
  await search.press('Enter');
  await page.locator('input[name="Find a setting"]').fill('derivative');
  await button('Edit derivative').waitFor();
  assert.equal(server.catalogs(),1);

  if(catalog===200) {
    await list();
    await row('demo:crystal_fields').waitFor();
    assert.equal(await page.getByRole('option').count(),2);
    await tab.fits();
    await page.screenshot({path:`build/server-ids-${width}.png`});
    await page.keyboard.press('Escape');
    await click('Server snapshot');
    await page.getByText('Blocks not read itemsadder',{exact:true}).waitFor();
    await tab.fits();
    await click('Disconnect');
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
      for(const catalog of [200,503]) await visit(browser,width,catalog);
      console.log(`Chose from the ids of the server and of the app data at ${width}px.`);
    }
  } finally {
    await browser.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
