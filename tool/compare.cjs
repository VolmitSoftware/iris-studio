// File-only check with a saved and a procedural tree of the pack that browser.cjs saves.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');
const {picture,changed,restored,steady} = require('./pixels.cjs');
const {openEntry} = require('./tree.cjs');

async function check() {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true, viewport:{width:2000,height:950}});
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(8000);
  const by = (role,name) => page.getByRole(role,{name,exact:true}).first();
  const click = name => by('button',name).click();
  const shot = name => page.screenshot({path:'build/compare-'+name+'.png'});
  const drag = async (widget,dx,dy,button='left') => {
    const box = await widget.boundingBox();
    const x = box.x+box.width/2, y = box.y+box.height/2;
    await page.mouse.move(x,y);
    await page.mouse.down({button});
    await page.mouse.move(x+dx,y+dy,{steps:10});
    await page.mouse.up({button});
    await page.waitForTimeout(220);
  };
  const left = by('img','Left comparison'), right = by('img','Right comparison');
  const measure = async () => {
    const a = await left.boundingBox(), b = await right.boundingBox();
    assert(Math.abs(a.y-b.y)<1 && Math.abs(a.height-b.height)<1);
    const bar = await by('separator','Resize Comparison previews').boundingBox();
    assert(bar.width>a.width+b.width);
    return a;
  };
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    const open = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await open).setFiles('build/browser.zip');
    await openEntry(page,'Trees','Fallen 1');
    await click('Compare');
    await click('Right model');
    await page.getByRole('combobox',{name:'Right model'}).fill('Ridge');
    await by('option','Ridge').click();
    await left.waitFor();
    await right.waitFor();
    const initial = await measure();
    await shot('initial');
    const fixed = await page.getByText('IOB',{exact:true}).first().boundingBox();
    const sketch = await page.getByText('Sketch',{exact:true}).first().boundingBox();
    assert(Math.abs(fixed.y-sketch.y)<1);
    const ruler = page.getByRole('slider',{name:'Object layer'}).last();
    const limits = await ruler.boundingBox();
    await drag(ruler,0,limits.height*.48);
    assert.equal(await ruler.getAttribute('aria-valuenow'),await ruler.getAttribute('aria-valuemin'));
    await ruler.press('End');
    await page.waitForTimeout(180);
    for(const name of ['Render model','Connect Iris']) {
      assert.equal(await by('button',name).count(),0);
    }
    assert(Math.abs(initial.width-(await right.boundingBox()).width)<1);
    await page.setViewportSize({width:2440,height:1420});
    await page.waitForTimeout(350);
    assert((await measure()).height>530);
    await shot('large');
    await page.setViewportSize({width:2000,height:950});
    await page.waitForTimeout(250);
    await drag(by('separator','Resize Comparison sides'),100,0);
    assert((await measure()).width>initial.width+85);
    await drag(by('separator','Resize Comparison previews'),0,115);
    assert((await measure()).height>initial.height+95);
    const pixels = view => view.locator('canvas').first().evaluate(c=>c.toDataURL());
    const before = await pixels(left), other = await pixels(right);
    await drag(left,94,60,'right');
    assert.notEqual(await pixels(left),before);
    assert.equal(await pixels(right),other);
    await click('Right next');
    await shot('drag');
    await click('Swap sides');
    await by('button','Left previous').waitFor();
    await click('Compare');
    await by('button','Select parts.0').waitFor();
    await click('Only this subtree');
    await shot('tree');
    await click('Whole model');
    // The small pictures are drawn after the page and follow every edit.
    const variant = picture(page,'Variation 1');
    const grown = await steady(variant);
    await click('Add child');
    await click('Add blob');
    await changed(variant,grown);
    await click('Undo');
    await restored(variant,grown);
    await click('Redo');
    await changed(variant,grown);
    const part = async (key,item) => {
      await click('Select '+key);
      await click('Part '+key);
      await by('menuitem',item).click();
    };
    await part('parts.0.children.2','Duplicate');
    await part('parts.0.children.3','Delete');
    await by('button','Select parts.0.children.3').waitFor({state:'detached'});
    await part('parts.0.children.2','Save part');
    await page.getByLabel('Part name',{exact:true}).last().fill('Saved canopy');
    await click('Save to library');
    await click('Add child');
    await by('button','Insert Saved canopy').waitFor();
    assert.deepEqual(errors,[]);
    console.log('Verified two resizable splits, equal canvases, orbit isolation, variants and their pictures, swap and hierarchy actions.');
  } catch (e) {
    await shot('failure');
    console.error(errors,(await page.locator('body').innerText()).slice(-950));
    throw e;
  } finally {await browser.close();}
}
check().catch(e=>{console.error(e);process.exitCode=1;});
