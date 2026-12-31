// Use an already running, disposable desktop share of the supplied ZIP.
const {chromium} = require('playwright');
const {readFileSync} = require('node:fs');
const {resolve} = require('node:path');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');
const saveView = require('./save-view.cjs');
const {openDesign,openPlace} = require('./tree.cjs');

async function main() {
  const code = readFileSync(process.env.IRIS_PREVIEW_FILE,'utf8').trim();
  assert(/^IRP1\.\d+\.[A-Za-z0-9_-]{43}$/.test(code));
  const [,port,secret] = code.split('.');
  const url = 'http://127.0.0.1:'+port+'/iris/v1/preview';
  const request = (origin='null') => fetch(url,{
    method:'POST',body:JSON.stringify({project:'wrong'}),
    headers:{origin,'content-type':'application/json',authorization:'Bearer '+secret},
  });
  assert.equal((await request('https://untrusted.invalid')).status,403);
  assert.equal((await request()).status,409);
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({viewport:{width:1360,height:920}});
  page.setDefaultTimeout(10000);
  const errors=[],maps=[];
  page.on('request',r=>{
    if(r.url()!==url || r.method()!=='POST') return;
    const data=r.postDataJSON();
    if(data.map) maps.push(data);
  });
  // A picture that is still being drawn can be cancelled. A map is asked for again until Iris has planned its rivers.
  const idle=async()=>{
    await page.waitForTimeout(100);
    await page.getByRole('button',{name:'Cancel',exact:true}).first().waitFor({state:'detached',timeout:310000});
  };
  page.on('pageerror',e=>errors.push(e.name));
  await page.route('**/*',r=> r.request().url().startsWith('file:') || r.request().url()===url ?
    r.continue() : r.abort());
  // The page comes before the tree, which has a Biomes and a Regions of its own.
  const click = name=>page.getByRole('button',{name,exact:true}).first().click();
  const wait = re=>page.getByText(re).first().waitFor({timeout:98000});
  const orbit = async canvas=>{
    await canvas.scrollIntoViewIfNeeded();
    const before=await canvas.evaluate(c=>c.toDataURL());
    const {x,y,width,height}=await canvas.boundingBox();
    await page.mouse.move(x+width/2,y+height/2);
    await page.mouse.down({button:'right'});
    await page.mouse.move(x+width/2+40,y+height/2-12,{steps:5});
    await page.mouse.up({button:'right'});
    await page.waitForFunction(([c,old])=>c.toDataURL()!==old,[await canvas.elementHandle(),before]);
  };
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    const pick=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await pick).setFiles(process.env.IRIS_PREVIEW_PACK);
    await openPlace(page,'Connection');
    await page.getByLabel('Preview code',{exact:true}).last().fill(code);
    await click('Connect preview');
    await wait(/^Studio desktop until|Cannot reach|projects differ|Preview unavailable/);
    await page.getByText(/^Studio desktop until/).first().waitFor();
    if(process.env.IRIS_PAIR_FOR_MAP==='1') {
      await openPlace(page,'Map');
      await idle();
      assert.equal(await page.getByText(/^Estimate/).count(),0);
      assert.equal(maps.at(-1).seed,1337);
    }
    assert.equal((await request()).status,401);
    await openPlace(page,'Iris checks');
    await click('Generate chunk');
    await wait(/Chunk 0, 0.*Seed 1337/);
    const image = page.locator('[aria-label^="Chunk at Y"] canvas').first();
    await orbit(image);
    const fill=(name,value)=>page.getByLabel(name,{exact:true}).last().fill(value);
    await fill('Slice at Y','22');
    await click('Surface');
    await fill('Chunk X','-7');
    await fill('Chunk Z','12');
    await fill('World seed','-246');
    await click('Generate chunk');
    await wait(/Chunk -7, 12.*Seed -246/);
    await page.screenshot({path:'build/paired-chunk.png'});
    assert((await saveView(page,'Picture')).suggestedFilename().endsWith('-7-12.png'));
    const posted=key=>page.waitForRequest(r=>r.url()===url && r.method()==='POST' && key in r.postDataJSON());
    const started=posted('region');
    await openPlace(page,'3D world');
    const aborted=(await started).postDataJSON();
    const cancelled=posted('cancelRegion'), restarted=page.waitForRequest(r=>r.url()===url && r.method()==='POST' &&
      ![undefined,aborted.region].includes(r.postDataJSON().region));
    await click('Refresh region');
    assert.equal((await cancelled).postDataJSON().cancelRegion,aborted.region);
    const query=(await restarted).postDataJSON();
    assert.deepEqual(query,{region:query.region,seed:-246,x:-32,z:0,part:0});
    const result=/r\.-1\.0\s+·\s+512 × 512 blocks\s+·\s+1,024 chunks/;
    await Promise.race([
      page.getByText(result).first().waitFor({timeout:305000}),
      page.getByText(/FormatException|Unexpected region|transfer was interrupted|could not generate/i)
        .first().waitFor({timeout:305000}).then(async()=>{
          throw Error((await page.locator('body').innerText()).slice(0,340));
        }),
    ]);
    const ruler=page.getByRole('slider',{name:'Region slice',exact:true});
    await fill('Slice at Y','23');
    await page.waitForFunction(r=>r.getAttribute('aria-valuenow')==='23',await ruler.elementHandle());
    await ruler.press('ArrowUp');
    await orbit(page.locator('[aria-label^="Region at Y 24"] canvas').first());
    const saved=await saveView(page,'Picture');
    assert(saved.suggestedFilename().endsWith('r.-1.0.png'));
    assert.equal(readFileSync(await saved.path()).readUInt32BE(16),1024);
    await openPlace(page,'Iris checks');
    await wait(/Chunk -7, 12.*Seed -246/);
    await openPlace(page,'3D world');
    await wait(result);
    await page.screenshot({path:'build/paired-volume.png'});
    await openPlace(page,'Map');
    await click('Biomes');
    await idle();
    assert.equal(await page.getByText(/^Estimate/).count(),0);
    assert.equal(maps.at(-1).seed,-246);
    assert.equal(maps.at(-1).map.size,640);
    await click('Both');
    await idle();
    assert.equal(maps.at(-1).map.display,'BOTH');
    await click('Regions');
    await idle();
    const row=page.getByRole('button',{name:'Whole dimension',exact:true}).first().locator('xpath=following::button[1]');
    const region=await row.getAttribute('aria-label');
    await row.click();
    await idle();
    const file=maps.at(-1).map.highlight;
    assert.match(file,/^regions\/.+\.json$/);
    // The map without a highlight is a kept one, so only the row shows that it is off.
    const look=()=>row.locator('.arcane-bounded-row').getAttribute('style');
    const lit=await look();
    await row.click();
    await idle();
    assert.notEqual(await look(),lit);
    await click('Whole dimension');
    await page.getByRole('option',{name:region,exact:true}).click();
    await idle();
    assert.equal(maps.at(-1).map.region,file.slice(8,-5));
    assert.equal(maps.at(-1).map.highlight ?? null,null);
    await click('Position');
    await fill('Block X','-512');
    await fill('Block Z','123');
    await fill('Blocks per pixel','1');
    await click('Go to position');
    await idle();
    assert.equal(maps.at(-1).map.x,-512);
    assert.equal(maps.at(-1).map.z,123);
    await page.screenshot({path:'build/paired-region.png'});
    const saveMap=page.waitForEvent('download');
    await click('Download');
    const png=readFileSync(await (await saveMap).path());
    assert.equal(png.subarray(1,4).toString(),'PNG');
    assert.equal(png.readUInt32BE(16),640);
    await click('Height');
    await click('Land');
    await click('Rivers');
    await idle();
    await wait(/Water features/i);
    assert.equal(maps.at(-1).map.layer,'RIVER');
    await openDesign(page,'Water');
    await click('Sample water');
    await idle();
    await page.getByRole('button',{name:'Save water image',exact:true}).last().waitFor();
    assert.equal(maps.at(-1).map.size,384);
    await click('Rivers map');
    await idle();
    await openPlace(page,'Connection');
    await click('End preview link');
    const asked=maps.length;
    await openPlace(page,'Map');
    await click('Height');
    await idle();
    await page.getByLabel('Height map field',{exact:true}).waitFor();
    assert.equal(maps.length,asked);
    await openPlace(page,'Connection');
    await page.getByLabel('Preview code',{exact:true}).last().waitFor();
    assert.deepEqual(errors,[]);
    console.log('Verified project matching, origin refusal, one-use preview pairing, chunks, full region cancellation and regeneration, rotation, slicing, PNG, map labels, picks, region selection, layer changes, water and offline fallback.');
  } catch(e) {
    console.error(errors,(await page.locator('body').innerText()).slice(-620));
    throw e;
  } finally {await browser.close();}
}
main().catch(e=>{console.error(e.message);process.exitCode=1});
