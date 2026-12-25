// Run the authoring flow against the local file bundle. No server or account.
const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const assert=require('node:assert/strict');
const {execFileSync}=require('node:child_process');

// A stone slab with a wall on one side, as an object file.
const landmark=(()=>{
  const number=(value,size)=>{
    const out=Buffer.alloc(size);
    out.writeIntBE(value,0,size);
    return out;
  };
  const text=value=>Buffer.concat([number(value.length,2),Buffer.from(value)]), cells=[];
  for(let x=0;x<4;x++) for(let z=0;z<4;z++) for(let y=0;y<(x ? 1 : 3);y++) {
    cells.push(...[x-2,y-1,z-2,0].map(value=>number(value,2)));
  }
  return Buffer.concat([...[4,3,4].map(value=>number(value,4)),text('Iris V2 IOB;'),number(1,2),text('minecraft:stone'),
    number(cells.length/4,4),...cells,number(0,4)]);
})();

async function check() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const page=await browser.newPage({viewport:{width:1440,height:940},offline:true});
  page.setDefaultTimeout(15000);
  const errors=[];
  page.on('pageerror',error=>errors.push(error.message));
  const button=name=>page.getByRole('button',{name,exact:true}).last();
  const click=name=>button(name).or(page.getByRole('option',{name,exact:true})).last().click();
  const field=name=>page.getByLabel(name,{exact:true}).or(page.locator('input[name="'+name+'"]')).last();
  const shot=name=>page.screenshot({path:'build/trial-'+name+'.png'});
  const canvas=page.locator('[aria-label="Placement preview"] canvas').first();
  const status=pattern=>page.getByText(pattern).last().waitFor();
  const home=process.env.IRIS_WEB_ROOT||'build/preview';
  try {
    await page.goto(pathToFileURL(home+'/index.html').href);
    await click('Create dimension');
    await field('Dimension name').fill('Placement study');
    await click('Foundation');
    await click('Blank');
    await click('Review');
    await click('Create project');
    await click('Pack');
    await click('New');
    const chooser=page.waitForEvent('filechooser');
    await click('Object');
    await (await chooser).setFiles({name:'ridge.iob',mimeType:'application/octet-stream',buffer:landmark});
    await click('Import 1 object');
    await click('Place object');
    await click('Starter');
    await canvas.waitFor();
    await shot('fixed');
    await field('Chance per chunk').fill('1');
    await field('Density per chunk').fill('2');
    await click('MAX_HEIGHT');
    await click('Original');
    await status(/changed blocks.*columns/);
    await shot('original');
    await click('Focus changed blocks');
    await shot('focus');
    await field('Chance per chunk').fill('0');
    await status(/No blocks changed/);
    await field('Chance per chunk').fill('1.5');
    assert.equal(await button('Add placement').count(),0);
    await field('Chance per chunk').fill('1');
    await field('Spacing').fill('24');
    await status(/one candidate per chunk/);
    await field('Y offset').fill('5');
    await click('STILT');
    await status(/changed blocks.*columns/);
    // Clicking the mode in use and going back to an earlier one compare again.
    for (const mode of ['STILT','MAX_HEIGHT','STILT']) {
      await click(mode);
      await page.waitForTimeout(700);
      await status(/changed blocks.*columns/);
    }
    await page.setViewportSize({width:390,height:844});
    await canvas.waitFor();
    await shot('phone');
    await button('RANDOM').scrollIntoViewIfNeeded();
    await shot('phone-mirror');
    assert.equal(await field('Spacing').inputValue(),'24','Resizing reset the placement');
    await status(/changed blocks.*columns/);
    await page.setViewportSize({width:1440,height:940});
    assert.equal(await field('Y offset').inputValue(),'5');
    await click('Cancel');
    await click('Place object');
    await click('Starter');
    await field('Chance per chunk').fill('0.5');
    await field('Spacing').fill('24');
    await field('Y offset').fill('3');
    await click('RANDOM');
    await click('STILT');
    await click('Original');
    await status(/changed blocks.*columns/);
    await click('Placed');
    await shot('mirror');
    await click('Add placement');
    await click('Pack');
    await click('Back to Pack');
    await click('New');
    await click('Tree');
    await field('Name').fill('Crown');
    await click('Choose start');
    await click('Branching oak');
    await click('Create');
    await click('Design');
    await click('Variant 2');
    await click('Placement');
    await click('Place #2');
    await click('Starter Plains');
    await click('Focus changed blocks');
    await status(/changed blocks.*columns/);
    await shot('procedural');
    await click('Add placement');
    await click('Design');
    await click('Settings of object 1');
    for (const [name,value] of [['Object 1 chance','0.4'],['Object 1 density','3'],['Object 1 offset y','-2']]) {
      await field(name).fill(value);
      await field(name).press('Enter');
    }
    await click('Choose Object 1 mirror');
    await click('RANDOM');
    await shot('row');
    await click('Export dimension');
    const download=page.waitForEvent('download');
    await click('Save ZIP');
    await (await download).saveAs('build/trial-export.zip');
    const read=file=>JSON.parse(execFileSync('unzip',['-p','build/trial-export.zip','*/'+file],{encoding:'utf8'}));
    const {chance,density,translate,mirror}=read('biomes/starter.json').objects[0];
    assert.deepEqual([chance,density,translate.y,mirror],[.4,3,-2,'RANDOM']);
    assert.equal(read('regions/starter.json').objects[0].mirror,'RANDOM');
    assert.deepEqual(errors,[]);
    console.log('Fixed and procedural trials, comparison, focus, validation, cancellation and export passed.');
  } catch(e) {
    await shot('error');
    console.error(errors,(await page.locator('body').innerText()).slice(-950));
    throw e;
  } finally {await browser.close();}
}
check().catch(e=>{console.error(e);process.exitCode=1;});
