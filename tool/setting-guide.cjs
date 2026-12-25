// File-only regression check for exact paths, full ranges and draft isolation.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');
const marked = require('./marked.cjs');
const openEntry = require('./pack-list.cjs');
const {picture,readPicture,until}=require('./pixels.cjs');

async function main() {
  const buffer = execFileSync('python3',['-c',`
import json, sys, zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as archive:
    def write(path, **values):
        archive.writestr('coast/'+path+'.json',json.dumps(values))
    write('dimensions/coast',regions=['first'],terrainSamplingStep=3,continentZoom=12)
    # Without a sea biome Iris turns the sea of a region into land.
    write('regions/first',landBiomes=['dunes'],seaBiomes=['deep'],name='First',rarity=1,shoreHeightMin=1,shoreHeightMax=3,shoreHeightZoom=3,
        shoreMinimumWidth=0,landBiomeZoom=1,shoreBiomeZoom=1,seaBiomeZoom=1,caveMode='ADD',caveBiomeZoom=2)
    write('biomes/dunes',generators=[dict(generator='sand',min=2,max=21)])
    write('biomes/deep',generators=[dict(generator='sand',min=-30,max=-9)])
    write('generators/sand',composite=[dict(style=dict(style='SIMPLEX',zoom=1),offsetX=4)])
`]);
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true,viewport:{width:1360,height:906}});
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(8500);
  const button = name=>page.getByRole('button',{name,exact:true}).last();
  const click = name=>button(name).click();
  const field = name=>page.locator('input[name="'+name+'"]').first();
  const filter = text=>field('Find a setting').fill(text);
  const slider = page.getByRole('slider',{name:'Adjust value'}).last();
  const shot = name=>page.screenshot({path:'build/guide-'+name+'.png'});
  const compare = async name=>{
    const current = await readPicture(picture(page,'Current '+name).last());
    await until(picture(page,'Preview '+name).last(),
      now=>now.pixels!==current.pixels,'The preview shows the current value');
  };
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    const picker = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles({name:'coast.zip',mimeType:'application/zip',buffer});
    await click('Export dimension');
    assert.equal(await button('Save ZIP').count(),0);
    await page.getByText('Must be one of 1, 2, 4, 8',{exact:true}).last().click();
    await marked(page,'terrainSamplingStep');
    assert.equal(await slider.count(),0);
    await click('Set terrainSamplingStep to 4');
    assert.equal(await button('Guided').count(),0);
    assert.equal(await button('Advanced').count(),0);
    await page.getByText('Terrain sampling step',{exact:true}).waitFor();
    await shot('advanced');
    const find = async (text,kind,shown=text)=>{
      await click('Search everywhere');
      const search = field('Search pack, settings and actions');
      await search.waitFor();
      await click(kind);
      await search.fill(text);
      await page.getByText(shown,{exact:true}).last().waitFor();
      await search.press('Enter');
      await search.waitFor({state:'hidden'});
    };
    await page.setViewportSize({width:1360,height:480});
    await find('caveBiomeZoom','Settings','Cave biome zoom');
    await marked(page,'caveBiomeZoom');
    await find('Dunes','Names');
    await click('Switch to Region First');
    await marked(page,'caveBiomeZoom');
    await click('Switch to Dimension Coast');
    await page.setViewportSize({width:1360,height:906});
    await filter('continentZoom');
    assert.equal(await slider.getAttribute('max'),'512');
    assert.equal(await field('continentZoom').inputValue(),'12');
    await click('Archipelago');
    await click('Discard');
    assert.equal(await field('continentZoom').inputValue(),'12');
    await filter('landChance');
    await click('Archipelago');
    await compare('land and water');
    await shot('land');
    assert.equal(await field('landChance').count(),0);
    await click('Expand comparison');
    await click('Continental');
    await picture(page,'Preview land and water').nth(1).waitFor();
    await shot('expanded');
    await click('Apply value');
    assert.equal(await field('landChance').inputValue(),'0.83');
    await click('Undo');
    await filter('landChance');
    assert.equal(await field('landChance').count(),0);
    await click('Redo');
    await filter('landChance');
    assert.equal(await field('landChance').inputValue(),'0.83');
    await openEntry(page,'Terrain shapes','Sand');
    await click('Settings');
    await click('composite');
    await click('#1');
    await click('style');
    await filter('zoom');
    await click('Double');
    await compare('noise');
    await shot('noise');
    await click('Apply value');
    await page.getByText('Composite 1 › Style › Zoom',{exact:true}).waitFor();
    await click('Root');
    await click('Design');
    await field('Layer offsetX').waitFor();
    assert.equal(await button('More parameters').count(),0);
    assert.equal(await field('Layer offsetX').inputValue(),'4');
    await click('Settings');
    await page.setViewportSize({width:390,height:844});
    await filter('zoom');
    await click('Details zoom');
    await click('Half');
    await compare('noise');
    assert(await page.evaluate(()=>document.body.scrollWidth<=innerWidth));
    await shot('mobile');
    await click('Apply value');
    await click('Details zoom');
    await page.getByText('Zoom',{exact:true}).waitFor();
    await click('Close');
    await page.setViewportSize({width:1360,height:906});
    await click('Export dimension');
    const download = page.waitForEvent('download');
    await click('Save ZIP');
    const archive = await (await download).path();
    const doc = key=>JSON.parse(execFileSync('unzip',['-p',archive,'coast/'+key+'.json'],{encoding:'utf8'}));
    assert.deepEqual(doc('dimensions/coast'),{regions:['first'],terrainSamplingStep:4,continentZoom:12,landChance:.83});
    assert.deepEqual(doc('generators/sand'),{composite:[{style:{style:'SIMPLEX',zoom:2},offsetX:4}],zoom:.5});
    assert.deepEqual(errors,[]);
    console.log('Verified setting previews, sampling repair, exact paths, undo, mobile and exported values.');
  } catch (error) {
    await shot('failure');
    console.error(errors,(await page.locator('body').innerText()).slice(-650));
    throw error;
  } finally { await browser.close(); }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
