// Run against the static files with Chromium offline. No test server.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');
const {show,openPlace,openEntry,make}=require('./tree.cjs');
const marked = require('./marked.cjs');
const saveView = require('./save-view.cjs');
const {readPicture,until,steady} = require('./pixels.cjs');
const fs = require('node:fs');

async function check() {
  const browser = await chromium.launch({executablePath: process.env.BROWSER});
  let page;
  try {
    page = await browser.newPage({viewport:{width:1280,height:900},offline:true});
    page.setDefaultTimeout(5000);
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    const choose = name => page.getByRole('button', {name, exact: true}).first();
    const click = async label => {
      const control = choose(label);
      if (await control.count()) return control.click();
      await page.getByText(label, {exact:true}).first().click();
    };
    const field = name => page.locator('input[name="' + name + '"]').first();
    const find = key => field('Find a setting').fill(key);
    const submit = async (key, value) => {
      const entry = field(key);
      await entry.fill(value);
      await entry.press('Enter');
    };
    const pick = async (name,value) => {
      await choose('Choose '+name).click();
      await page.getByRole('option',{name:value,exact:true}).first().click();
    };
    // Names what the plus of a list makes.
    const name = async text => {
      await page.getByLabel('Name',{exact:true}).last().fill(text);
      await choose('Create').click();
    };
    const fill = (name,text) => page.getByLabel(name,{exact:true}).first().fill(text);
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting', 'index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','Test Valley');
    await click('Foundation');
    if (process.env.IRIS_FROM_BLANK) {
      assert(process.env.IRIS_MODEL,'The full blank workflow requires a fixed model.');
      await click('Blank');
    } else await click('Rolling hills');
    await click('World settings');
    await fill('Sea level','66');
    await click('Geography');
    if (process.env.IRIS_FROM_BLANK) {
      await fill('Low offset','-5');
      await fill('High offset','48');
      await fill('Terrain scale','1.25');
    }
    await click('Regions');
    await fill('Rainfall','1.45');
    await fill('Region name','Uplands');
    await click('Add region');
    await click('Biomes');
    await fill('Biome name','Autumn');
    await click('Frozen');
    await click('Add biome');
    await click('Materials');
    await click('Starter surface · grass block');
    await fill('Find a block','oak_log');
    await click('oak_log');
    await click('x');
    await click('Use block');
    await click('Water');
    if (process.env.IRIS_FROM_BLANK) await click('Rivers, ponds and lakes');
    await click('Underground');
    await click('Caverns with stone pillars');
    await click('Vegetation');
    await click('Procedural trees');
    await click('Poppies');
    await click('Structures');
    if (process.env.IRIS_MODEL) {
      const chooser = page.waitForEvent('filechooser');
      await click('Import a fixed model');
      await (await chooser).setFiles(resolve(process.env.IRIS_MODEL));
      await click('Place as a structure');
    }
    await click('Night spawner with zombie drops');
    await click('Review');
    if (process.env.IRIS_FROM_BLANK) {
      await page.getByRole('img',{name:'Review region',exact:true}).first().waitFor({timeout:15000});
      await page.getByText(/512 × 512 blocks.*Seed 1337/).first().waitFor();
    }
    await click('Create project');
    await show(page);
    await page.keyboard.press('Control+e');
    await submit('name','Renamed');
    await click('Undo');
    assert.equal(await field('name').inputValue(), 'Test Valley');
    await click('Redo');
    assert.equal(await field('name').inputValue(), 'Renamed');
    await click('Settings');
    await find('fullbright');
    await choose('Add fullbright').click();
    await page.locator('label',{has:page.getByRole('switch',{name:'fullbright',exact:true})}).getByText('True').click();
    await find('regions');
    await choose('regions').click();
    await choose('Open Region Starter').click();
    await make(page,'biome');
    await pick('Start with','Desert');
    await pick('Land region','Starter');
    await name('Dune');
    await click('Add object');
    await click('Create object');
    await pick('start','Tall spruce');
    await name('Ridge');
    await choose('Open Tree Ridge').waitFor();
    await openEntry(page,'Biomes','Dune');
    await click('Settings');
    await choose('layers').click();
    await choose('#1').click();
    await choose('palette').click();
    await page.getByRole('button',{name:'#1',exact:true}).nth(1).click();
    await choose('Edit block').click();
    await fill('Find a block','oak_stairs');
    await click('oak_stairs');
    await click('east');
    await click('Use block');
    await choose('data').click();
    await choose('Add waterlogged').click();
    await click('false');
    await click('Root');
    await openPlace(page,'History');
    await openPlace(page,'Overview');
    if (process.env.IRIS_FROM_BLANK) {
      await openPlace(page,'Water');
      await click('Ponds');
      await submit('Natural minArea','65537');
      await openPlace(page,'Export');
      await choose('Show errors').waitFor();
      assert.equal(await choose('Save ZIP').count(),0);
      await click('Show errors');
      await field('Filter results').fill('Ponds minimum area');
      assert.equal(await choose('Ignore warning').count(),0);
      await page.getByText(/Ponds minimum area exceeds the maximum/).last().click();
      await marked(page,'minArea');
      await submit('minArea','256');
      await openPlace(page,'Export');
      await choose('Save ZIP').waitFor();
      await click('Undo');
      await choose('Show errors').waitFor();
      await click('Redo');
      await choose('Save ZIP').waitFor();
    }
    fs.mkdirSync('build',{recursive:true});
    if (process.env.IRIS_FROM_BLANK) {
      await openPlace(page,'3D world');
      // The GPU draws on a canvas over the one of the software renderer, so the last one is in sight.
      const view=page.locator('[aria-label^="Region at"]').first(), terrain=view.locator('canvas').last();
      await terrain.waitFor({timeout:15000});
      await page.waitForFunction(()=>document.querySelector('[aria-label^="Region at"] canvas')?.width===1024);
      await page.getByText(/512 × 512 blocks.*Estimate(?!.*Loading)/).first().waitFor();
      await steady(terrain);
      async function saveImage(name) {
        const png=await saveView(page,'Picture');
        assert.equal(png.suggestedFilename(),'test-valley-1337-r.0.0.png');
        await png.saveAs('build/'+name+'.png');
        return fs.readFileSync('build/'+name+'.png');
      }
      const full=await saveImage('valley-export');
      assert.equal(full.readUInt32BE(16),1024);
      assert(await view.evaluate(async (view,data)=>{
        const img=new Image();
        img.src='data:image/png;base64,'+data;
        await img.decode();
        const copy=document.createElement('canvas');
        copy.width=img.width; copy.height=img.height;
        copy.getContext('2d').drawImage(img,0,0);
        return [...view.querySelectorAll('canvas')].some(canvas=>canvas.toDataURL()===copy.toDataURL());
      },full.toString('base64')),'PNG does not match the region preview');
      const whole=await readPicture(terrain);
      await view.hover();
      await page.mouse.wheel(0,-700);
      await until(terrain,now=>now.pixels!==whole.pixels,'The wheel did not zoom');
      await steady(terrain);
      const zoomed=await saveImage('valley-detail');
      assert(!full.equals(zoomed),'Zoomed export reused the overview');
      await page.screenshot({path:'build/valley-screenshot.png'});
    }
    await openPlace(page,'Export');
    const download = page.waitForEvent('download');
    await click('Save ZIP');
    await (await download).saveAs(process.env.IRIS_EXPORT_PATH || 'build/browser.zip');
    await page.reload();
    await page.getByText(/test-valley/).first().click();
    await show(page);
    await page.keyboard.press('Control+e');
    assert.equal(await field('name').inputValue(),'Renamed');
    await click('Projects');
    await click('Browse blocks');
    await fill('Find a block','oak_stairs');
    await click('oak_stairs');
    await click('east');
    await click('Back');
    await page.setViewportSize({width:390,height:844});
    await page.waitForTimeout(250);
    assert.equal(await page.evaluate(()=>document.body.scrollWidth <= innerWidth),true);
    assert.deepEqual(errors,[]);
    console.log('Offline wizard, templates, model states, undo, persistence and ZIP export passed.');
  } catch (e) {
    if (page) {
      console.log(await page.evaluate(()=>document.body.innerText.slice(0,2300)));
      await page.screenshot({path:'build/failure.png'});
    }
    throw e;
  } finally {
    await browser.close();
  }
}
check().catch(error => {console.error(error);process.exitCode=1;});
