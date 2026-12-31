// Run against an isolated Studio desktop share of Test Valley. IRIS_SCALAR_MAPS=1 also samples the image map
// "Coast" and the terrain shape "Island" that uses it, so the pack needs both.
const {chromium} = require('playwright');
const {readFileSync} = require('node:fs');
const {resolve} = require('node:path');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');
const {find,openDesign,openPlace} = require('./tree.cjs');

async function main() {
  const code = readFileSync(process.env.IRIS_PREVIEW_FILE,'utf8').trim();
  assert(/^IRP1\.\d+\.[A-Za-z0-9_-]{43}$/.test(code));
  const url = 'http://127.0.0.1:'+code.split('.')[1]+'/iris/v1/preview';
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({viewport:{width:1360,height:920}});
  page.setDefaultTimeout(10000);
  const errors=[],sent=[];
  page.on('pageerror',e=>errors.push(e.name));
  page.on('request',r=>{
    if(r.url()!==url || r.method()!=='POST') return;
    const data=r.postDataJSON();
    if (!data.project && !data.stop) sent.push(data);
  });
  await page.route('**/*',r=> r.request().url().startsWith('file:') || r.request().url()===url ?
    r.continue() : r.abort());
  const click = name=>page.getByRole('button',{name,exact:true}).first().click();
  const wait = re=>page.getByText(re,{exact:true}).first().waitFor();
  const enter = async(name,value)=>{
    const input=page.locator('input[name="'+name+'"]').first();
    await input.fill(value);
    await input.press('Enter');
  };
  // A picture that is still being drawn can be cancelled.
  const idle=async()=>{
    await page.waitForTimeout(100);
    await page.getByRole('button',{name:'Cancel',exact:true}).first().waitFor({state:'detached',timeout:98000});
  };
  const sample = async (button,kind,expectation) => {
    const before=sent.length;
    await click(button);
    await idle();
    const data=sent.at(-1);
    assert(sent.length>before);
    assert.equal(data.tool,kind);
    const text=await page.locator('body').innerText();
    assert(!text.includes('FormatException'));
    if(expectation) await wait(expectation);
    console.log('Verified',button,data.path || 'combined');
  };
  const shot = name=>page.screenshot({path:'build/paired-'+name+'.png'});
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    const pick=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await pick).setFiles(process.env.IRIS_PREVIEW_PACK);
    await openPlace(page,'Connection');
    await page.getByLabel('Preview code',{exact:true}).last().fill(code);
    await click('Connect preview');
    await page.getByRole('button',{name:'End preview link',exact:true}).last().waitFor({timeout:98000});
    assert.equal(sent.length,0);
    const place=async()=>{
      await click('View');
      await enter('Center X','-525');
      await enter('Preview seed','-84');
    };
    await openDesign(page,'Terrain shapes','Terrain');
    await place();
    await wait('Exact');
    assert.equal(sent.length,0);
    await shot('noise');
    if(process.env.IRIS_SCALAR_MAPS) {
      await openDesign(page,'Terrain shapes','Island');
      await place();
      await sample('Sample with Iris','noise','Exact');
      assert.equal(sent.at(-1).path,'generators/island.json');
      assert.equal(sent.at(-1).x,-525);
      assert.equal(sent.at(-1).seed,-84);
      await find(page,'image-maps/coast.json');
      await click('Design');
      await sample('Sample with Iris','noise','Iris samples');
      assert.equal(sent.at(-1).path,'image-maps/coast.json');
      await shot('image');
    }
    await openDesign(page,'Caves','Halls');
    await sample('Sample design','cave',/Iris.*Halls.*seed/);
    await sample('Combined carving','cave',/Iris.*Combined carving.*seed/);
    await click('Difference');
    await shot('caves');
    await openDesign(page,'Structures','Plains temple');
    await enter('Assembly seed','-11');
    await sample('Assemble','assembly',/Iris\s+·/);
    assert.equal(sent.at(-1).layout,-11);
    await click('Textured model');
    await shot('assembly');
    await find(page,'procedural/trees/ridge.json');
    await click('Design');
    await click('Variants');
    await enter('Preview seed','-123');
    await sample('Generate variants','models',/^Iris · \d+ variants/);
    assert.equal(sent.at(-1).seed,-123);
    await shot('models');
    const saved='objects/trees/poplar/fallen-1.iob';
    await find(page,saved);
    await click('Design');
    await sample('Render model','models');
    assert.equal(sent.at(-1).path,saved);
    await find(page,'procedural/trees/ridge.json');
    const index=sent.length;
    await click('Compare');
    await page.getByText('Iris',{exact:true}).first().waitFor({timeout:98000});
    assert.equal(sent.length-index,1);
    assert.equal(sent[index].tool,'models');
    assert(sent[index].path.startsWith('procedural/'));
    assert.equal(sent[index].seed,null);
    await shot('compare');
    await openPlace(page,'Connection');
    await click('End preview link');
    await openPlace(page,'Map');
    await idle();
    await page.locator('[aria-label$=" map field"]').first().waitFor();
    await openDesign(page,'Caves','Halls');
    await wait(/Iris.*Halls.*seed/);
    assert.equal(await page.getByRole('button',{name:'Sample design',exact:true}).count(),0);
    await openDesign(page,'Terrain shapes','Terrain');
    await wait('Exact');
    assert.deepEqual(errors,[]);
    console.log('Verified disconnect and return to local sketches.');
  } catch(e) {
    console.error(errors, sent.at(-1), (await page.locator('body').innerText()).slice(0,560));
    await shot('tool-failure');
    throw e;
  } finally {await browser.close();}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
