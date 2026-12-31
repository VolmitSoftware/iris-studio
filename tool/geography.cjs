const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const {execFileSync}=require('node:child_process');
const assert=require('node:assert/strict');
const {openPlace,openDesign,make}=require('./tree.cjs');

async function main(){
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const page=await browser.newPage({offline:true,viewport:{width:1440,height:912}});
  const errors=[];
  page.on('pageerror',e=>errors.push(e.message));
  page.setDefaultTimeout(6500);
  const click=name=>page.getByRole('button',{name,exact:true}).or(page.getByRole('option',{name,exact:true})).last().click();
  const choose=async(name,value)=>{await click('Choose '+name);await click(value);};
  const fill=(name,v)=>page.getByLabel(name,{exact:true}).last().fill(v);
  const submit=async(name,v)=>{
    const input=page.locator('input[name="'+name+'"]').first();
    await input.fill(v);
    await input.press('Enter');
  };
  try{
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','Amber Hills');
    await click('Foundation');
    await click('Standard Overworld');
    await click('Review');
    await click('Create project');
    // A second copy would drop what was typed into the first.
    await page.evaluate(()=>{
      window.mounted=0;
      new MutationObserver(changes=>{
        for(const change of changes) for(const node of change.addedNodes) {
          if(node.querySelector?.('input[name="regionZoom"]')) window.mounted++;
        }
      }).observe(document.body,{childList:true,subtree:true});
    });
    await openDesign(page,'Dimension');
    await submit('regionZoom','1.4');
    await page.getByRole('button',{name:/^Locate /}).first().waitFor();
    assert.equal(await page.evaluate(()=>window.mounted),1,'Geography builds its fields more than once');
    await make(page,'region');
    await fill('Name','Northern reaches');
    await click('Choose rainfall and ponds');
    await click('Polar');
    await click('Create');
    await make(page,'biome');
    await choose('Start with','Tundra');
    await choose('Land region','Northern reaches');
    await fill('Name','Frost pines');
    await choose('Underground','Crystal vaults');
    await page.getByText(/512 × 512.*Estimate(?!.*Loading)/).first().waitFor();
    await page.screenshot({path:'build/biome-creation.png'});
    await click('Create');
    await submit('Terrain 1 max','108');
    await click('Add ground cover');
    await click('Mushrooms');
    await submit('Cover 1 chance','0.03');
    await page.getByText(/512 × 512.*Estimate(?!.*Loading)/).first().waitFor();
    const pane = page.getByRole('img',{name:'Preview of biomes/frost-pines.json'});
    const ruler = page.getByRole('slider',{name:'Region slice'});
    const pixels = () => pane.locator('canvas').first().evaluate(c=>c.toDataURL());
    const frame = await pixels();
    const box = await pane.boundingBox();
    await page.mouse.move(box.x+box.width/2,box.y+box.height/2);
    await page.mouse.down({button:'right'});
    await page.mouse.move(box.x+box.width/2+75,box.y+12,{steps:12});
    await page.mouse.up({button:'right'});
    await page.waitForTimeout(280);
    assert.notEqual(await pixels(),frame);
    await page.screenshot({path:'build/biome-underside.png'});
    await ruler.press('ArrowDown');
    await page.waitForTimeout(160);
    assert.equal(await ruler.getAttribute('aria-valuenow'),'318');
    await click('Fit preview');
    await page.screenshot({path:'build/biome-landscape.png'});
    await openDesign(page,'Regions','Northern reaches','Geography');
    await submit('landBiomes 2 weight','4');
    await page.screenshot({path:'build/region-landscape.png'});
    await make(page,'biome');
    await choose('Start with','Meadow');
    await choose('Land region','Northern reaches');
    await fill('Name','Amber meadow');
    await click('Create');
    await openDesign(page,'Regions','Northern reaches','Geography');
    await click('Move up landBiomes 3');
    await openDesign(page,'Dimension',undefined,'Geography');
    await submit('regions 7 weight','2');
    await page.screenshot({path:'build/dimension-landscape.png'});
    await click('Edit build limits');
    // An empty field has no value, so the one from before the typing stays.
    const sea=page.getByLabel('Sea level',{exact:true}).last(), usual=await sea.inputValue();
    await sea.click();
    await sea.press('End');
    for(const _ of usual) await sea.press('Backspace');
    assert.equal(await sea.inputValue(),'');
    assert.equal(await page.getByRole('button',{name:'Apply limits',exact:true}).count(),0,'a half deleted number can be applied');
    await sea.press('Tab');
    await click('Reset');
    assert.equal(await sea.inputValue(),usual);
    await fill('Sea level','70');
    await click('Apply limits');
    await page.getByRole('button',{name:'Apply limits',exact:true}).waitFor({state:'detached'});
    await openPlace(page,'Map');
    await page.getByRole('button',{name:'Regions',exact:true}).first().click();
    await click('Whole dimension');
    await page.getByRole('option',{name:'Northern reaches',exact:true}).click();
    await page.getByRole('button',{name:'Northern reaches',exact:true}).first().click();
    await page.getByRole('option',{name:'Whole dimension',exact:true}).click();
    await openPlace(page,'Export');
    const download=page.waitForEvent('download');
    await click('Save ZIP');
    await (await download).saveAs('build/amber-hills.zip');
    const read=path=>JSON.parse(execFileSync('unzip',['-p','build/amber-hills.zip','amber-hills/'+path+'.json'],{encoding:'utf8'}));
    const dim=read('dimensions/amber-hills');
    assert.equal(dim.regionZoom,1.4);
    assert.equal(dim.focus,undefined);
    assert.equal(dim.fluidHeight,70);
    assert.deepEqual(dim.regions,['starter','wild/orchards','wild/redwoods','wild/marsh','wild/summits','wild/rainforest',{region:'northern-reaches',weight:2}]);
    assert.deepEqual(read('regions/northern-reaches').landBiomes,['starter','amber-meadow',{biome:'frost-pines',weight:4}]);
    assert.equal(read('regions/northern-reaches').hydrologyPolicy.rainfall,.4);
    const pines=read('biomes/frost-pines');
    assert.equal(pines.generators[0].max,108);
    assert.equal(pines.decorators[0].chance,.03);
    assert.deepEqual(pines.objects[0].place,['procedural/biomes/frost-pines']);
    assert.deepEqual(pines.caves,['biomes/frost-pines']);
    assert.deepEqual(errors,[]);
    console.log('Verified linked region and biomes, terrain, climate, vegetation, caves and weighted assignments.');
  }catch(e){
    console.error(errors,(await page.locator('body').innerText()).slice(-1400));
    throw e;
  }finally{await browser.close();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});
