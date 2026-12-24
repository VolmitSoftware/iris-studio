// Use the local file preview and the Test Valley ZIP from tool/browser.cjs.
const {chromium} = require('playwright');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');
const {press,quiet} = require('./controls.cjs');
const marked = require('./marked.cjs');

/** A map that was never touched, and what stays of a zoom. */
async function views(page,click) {
  const place=async()=>{
    await click('Position');
    const values=await Promise.all(['Block X','Block Z','Blocks per pixel'].map(name=>page.getByLabel(name,{exact:true}).last().inputValue()));
    await page.keyboard.press('Escape');
    return values;
  };
  const map=page.getByLabel('Biomes map field',{exact:true});
  await click('Views');
  await click('Biomes');
  await map.waitFor();
  const from=await place();
  await page.keyboard.press('ArrowLeft');
  await page.keyboard.press('ArrowDown');
  await page.waitForTimeout(600);
  const to=await place();
  assert(Number(to[0])<Number(from[0]) && Number(to[1])>Number(from[1]),`Arrows moved ${from} to ${to}`);
  const box=await map.boundingBox();
  await page.mouse.move(box.x+box.width/2,box.y+box.height/2);
  await page.mouse.wheel(0,-300);
  await page.waitForTimeout(600);
  const [,,scale]=await place();
  assert(scale!==to[2] && /^\d+(\.\d{1,3})?$/.test(scale),`${scale} blocks per pixel`);

  const canvas=page.locator('[aria-label^="Iris region at"] canvas').first();
  const lens=()=>canvas.evaluate(node=>node.style.transform);
  await click('3D world');
  await canvas.waitFor({timeout:40000});
  const fit=await lens();
  const {x,y,width,height}=await canvas.boundingBox();
  await page.mouse.move(x+width/2,y+height/2);
  await page.mouse.wheel(0,-400);
  await page.waitForFunction(fit=>document.querySelector('[aria-label^="Iris region at"] canvas').style.transform!==fit,fit);
  await page.waitForTimeout(600);
  const close=await lens();
  await click('Biomes');
  await map.waitFor();
  await click('3D world');
  await canvas.waitFor();
  await page.waitForFunction(close=>document.querySelector('[aria-label^="Iris region at"] canvas')?.style.transform===close,close);
  await page.setViewportSize({width:390,height:844});
  await page.waitForFunction(()=>{
    const canvas=document.querySelector('[aria-label^="Iris region at"] canvas');
    const view=canvas.parentElement.getBoundingClientRect(), {left,right}=canvas.getBoundingClientRect();
    return view.width<390 && left<view.left && right>view.right;
  });
}

async function main(){
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({offline:true,viewport:{width:1360,height:910}});
  const errors=[];
  page.on('pageerror',error=>errors.push(error.message));
  page.setDefaultTimeout(7000);
  const button=name=>page.getByRole('button',{name,exact:true}).last();
  const click=name=>button(name).click();
  const field=name=>page.locator('input[name="'+name+'"]').last();
  const search=field('Search files, settings and actions');
  const shot=name=>page.screenshot({path:'build/workspace-'+name+'.png'});
  const type=async text=>{
    await page.keyboard.press('Control+k');
    await page.waitForFunction(()=>document.activeElement?.name==='Search files, settings and actions');
    await page.keyboard.type(text);
    assert.equal(await search.inputValue(),text);
  };
  const go=async text=>{
    await type(text);
    await search.press('Enter');
    await search.waitFor({state:'hidden'});
  };
  try {
    await page.goto(pathToFileURL(resolve('build/preview/index.html')).href);
    const picker=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles(resolve('build/browser.zip'));
    await button('Search everywhere').waitFor();
    await type('minecraft:oak_log');
    await search.press('ArrowDown');
    await search.press('ArrowUp');
    await shot('find');
    await search.press('Enter');
    await marked(page,'block');
    await page.getByText('biomes/starter.json',{exact:true}).first().waitFor();
    await go('oak_stairs');
    await go('generators/terrain.json');
    await click('Design');
    await go('generators/highplains.json');
    await click('Switch to generators/terrain.json');
    await button('Create heightmap').waitFor();
    await click('Switch to biomes/dune.json');
    await marked(page,'block');
    await shot('tabs');
    await click('Close generators/terrain.json');
    assert.equal(await button('Switch to generators/terrain.json').count(),0);
    await page.setViewportSize({width:1200,height:700});
    await click('Search everywhere');
    const tops=[];
    for(const text of ['a','oak_l','zzzz','surface zones']) {
      await search.fill(text);
      await page.waitForTimeout(200);
      tops.push((await search.boundingBox()).y);
    }
    assert.equal(new Set(tops).size,1,`The search field moves: ${tops}`);
    await click('Settings');
    await search.fill('rarity');
    await click('Available keys');
    assert.equal(await field('Search keys, paths and values').inputValue(),'rarity');
    await page.keyboard.press('Escape');
    await page.setViewportSize({width:1360,height:910});

    await go('biomes/dune.json');
    await click('Select /layers/0/minHeight');
    await page.keyboard.press('7');
    await page.keyboard.press('g');
    await button('Select /layers/0/minHeight').waitFor();
    for(const _ of ['close','open']) await click('layers');
    await press(page,'Add item');
    await quiet(page);
    await click('New resource');
    await click('biomes');
    await page.getByLabel('Resource key',{exact:true}).last().fill('glade');
    await press(page,'Create biome');
    await button('Close biomes/glade.json').waitFor();
    await quiet(page);
    await shot('created');
    await views(page,click);
    await go('biomes/glade.json');
    await click('Open editors');
    await page.getByRole('option',{name:'generators/highplains.json',exact:true}).click();
    await shot('phone');
    await go('Cave explorer');
    await button('Cave templates').waitFor();
    await click('Search everywhere');
    await search.fill('oak_stairs');
    await shot('mobile-search');
    await search.press('Enter');
    await marked(page,'block');
    await page.waitForFunction(()=>!!window.irisCheckpoint?.());
    const snapshot=await page.evaluate(()=>JSON.parse(window.irisCheckpoint()));
    assert.equal(snapshot.editors['biomes/dune.json'].selected,'block');
    assert.equal(snapshot.editors['generators/terrain.json'],undefined);
    await page.evaluate(state=>sessionStorage.setItem('iris.reload',JSON.stringify(state)),snapshot);
    await page.reload();
    await button('Open editors').waitFor();
    await marked(page,'block');
    assert.deepEqual(errors,[]);
    console.log('Verified keyboard search, optional settings, editor tabs, mobile navigation and refresh.');
  }catch(error){
    await shot('failed');
    console.error(errors,(await page.locator('body').innerText()).slice(0,350));
    throw error;
  }finally{await browser.close();}
}
main().catch(error=>{console.error(error);process.exitCode=1;});
