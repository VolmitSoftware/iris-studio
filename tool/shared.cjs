const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const {execFileSync}=require('node:child_process');
const assert=require('node:assert/strict');
async function main(){
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const page=await browser.newPage({offline:true,viewport:{width:1410,height:916}});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(7000);
  const click=name=>page.getByRole('button',{name,exact:true}).or(page.getByRole('option',{name,exact:true})).last().click();
  const fill=(s,v)=>page.getByLabel(s,{exact:true}).last().fill(v);
  const submit=async(s,v)=>{
    const field=page.locator('input[name="'+s+'"]').first();
    await field.fill(v);
    await field.press('Enter');
  };
  try{
    await page.goto(pathToFileURL(resolve('build/hosting/index.html')).href);
    const pick=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await pick).setFiles(resolve('build/amber-hills.zip'));
    await click('Pack');
    await click('New');
    await click('Block');
    await fill('Name','Stair');
    await click('Create');
    await click('Design');
    await click('Edit block and states');
    await fill('Find a block','oak_stairs');
    await click('oak_stairs');
    await click('east');
    await click('Use block');
    await click('Choose State facing');
    await click('south');
    await click('Choose backup');
    await fill('Find a block','cobblestone');
    await click('cobblestone');
    await click('Use block');
    await page.screenshot({path:'build/block-design.png'});
    await click('New block');
    await fill('Name','Upper');
    await click('Create');
    await click('Design');
    await click('Edit block and states');
    await click('Pack blocks (2)');
    assert.equal(await page.getByRole('button',{name:'stone',exact:true}).count(),0);
    await fill('Find a block','stair');
    await click('Stair');
    await page.getByText('Inherits minecraft:oak_stairs[facing=south]',{exact:true}).waitFor();
    await click('top');
    await click('Use block');
    await click('Open Stair');
    await page.getByText(/Used by.*1/i).first().waitFor();
    await click('Back to Pack');
    await click('New');
    await click('Mod');
    await fill('Name','Season');
    await click('Create');
    await click('Design');
    await submit('overrideFluidHeight','71');
    await click('Add biomeReplacers');
    // Large template libraries virtualize rows outside the visible choices.
    const choose = async name => {
      await page.locator('input[name="Search choices"]').last().fill(name);
      await click(name);
    };
    await choose('Standard Overworld');
    await choose('Frost pines');
    await click('Inject biome');
    await choose('Starter');
    await choose('Amber meadow');
    await click('Replace blocks');
    await fill('Find a block','oak_log');
    await click('oak_log');
    await click('x');
    await click('Use block');
    await fill('Find a block','birch_log');
    await click('birch_log');
    await click('Use block');
    await submit('Block rule 1 chance','0.75');
    await click('Place object in biome');
    await choose('Frost pines');
    await choose('Canopy');
    await submit('Biome 1 placement 1 density','3');
    await click('Place object in region');
    await choose('Northern reaches');
    await choose('Frost pines');
    await submit('Region 1 placement 1 chance','0.35');
    await page.screenshot({path:'build/mod-design.png'});
    await click('Export dimension');
    const pending=page.waitForEvent('download');
    await click('Save ZIP');
    await (await pending).saveAs('build/shared.zip');
    const read=file=>JSON.parse(execFileSync('unzip',['-p','build/shared.zip','amber-hills/'+file+'.json'],{encoding:'utf8'}));
    const block=read('blocks/stair');
    assert.equal(block.data.facing,'south');
    assert.equal(block.backup.block,'minecraft:cobblestone');
    assert.deepEqual(read('blocks/upper'),{block:'stair',data:{half:'top'}});
    const mod=read('mods/season');
    assert.equal(mod.overrideFluidHeight,71);
    assert.deepEqual(mod.biomeReplacers,[{find:['starter'],replace:'frost-pines'}]);
    assert.deepEqual(mod.biomeInjectors,[{region:'starter',inject:['amber-meadow']}]);
    assert.deepEqual(mod.blockReplacers,[{
      find:[{block:'minecraft:oak_log',data:{axis:'x'}}],
      replace:{palette:[{block:'minecraft:birch_log'}]},exact:true,chance:0.75,
    }]);
    assert.deepEqual(mod.biomeObjectPlacementInjectors,[
      {biome:'frost-pines',place:[{place:['procedural/trees/canopy'],chance:0.1,density:3}]},
    ]);
    assert.deepEqual(mod.regionObjectPlacementInjectors,[
      {biome:'northern-reaches',place:[{place:['procedural/biomes/frost-pines'],chance:0.35,density:1}]},
    ]);
    assert.deepEqual(errors,[]);
    console.log('Verified reusable block states, backup materials, mod injections and replacement rules.');
  }catch(e){
    console.error(errors,(await page.locator('body').innerText()).slice(-920));
    throw e;
  }finally{await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});
