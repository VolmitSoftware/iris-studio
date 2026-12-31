// Mods and datapacks from files and from a server: the list, the page of a mod, its edits, the storage and the undo.
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const {resolve}=require('node:path');
const {pathToFileURL}=require('node:url');
const {open,close,zip}=require('./fake-iris.cjs');
const {openPlace,row}=require('./tree.cjs');

const site=pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href;
const placed=(feature,...chain)=>({feature,placement:[...chain,{type:'minecraft:in_square'},{type:'minecraft:biome'}]});
const ore={type:'minecraft:ore',config:{size:9,discard_chance_on_air_exposure:0,
  targets:[{target:{predicate_type:'minecraft:tag_match',tag:'minecraft:stone_ore_replaceables'},state:{Name:'tinker:tin_ore'}}]}};
const depths={type:'minecraft:height_range',height:{type:'minecraft:uniform',min_inclusive:{absolute:0},max_inclusive:{absolute:40}}};
const biome=features=>({temperature:.6,downfall:.5,has_precipitation:true,effects:{water_color:4159204},spawners:{},spawn_costs:{},carvers:[],features});
const tinker=version=>({
  'fabric.mod.json':{schemaVersion:1,id:'tinker',name:'Tinker',version},
  'assets/tinker/lang/en_us.json':{'block.tinker.tin_ore':'Tin Ore','block.tinker.lamp':'Lamp','item.tinker.tin':'Tin','biome.tinker.tin_hills':'Tin Hills'},
  ...Object.fromEntries(['tin_ore','lamp'].flatMap(block=>[
    [`assets/tinker/blockstates/${block}.json`,{variants:{'':{model:'minecraft:block/stone'}}}],
    [`assets/tinker/items/${block}.json`,{model:{type:'minecraft:model',model:'minecraft:block/stone'}}]])),
  'assets/tinker/items/tin.json':{model:{type:'minecraft:model',model:'minecraft:item/stone'}},
  'data/tinker/worldgen/configured_feature/tin_ore.json':ore,
  'data/tinker/worldgen/placed_feature/tin_ore.json':placed('tinker:tin_ore',{type:'minecraft:count',count:8},depths),
  'data/tinker/worldgen/biome/tin_hills.json':biome([[],[],[],[],[],[],['tinker:tin_ore']]),
});
// Tinker lays the ground of its biome in its code, so its files do not say what it is.
const land={'minecraft:overworld':{
  'data/minecraft/dimension/overworld.json':{type:'minecraft:overworld',generator:{type:'minecraft:noise',settings:'minecraft:overworld',
    biome_source:{type:'minecraft:fixed',biome:'tinker:tin_hills'}}},
  'data/minecraft/worldgen/noise_settings/overworld.json':{sea_level:63,default_block:'minecraft:stone',noise:{min_y:-64,height:384},
    material_rule:{type:'minecraft:condition',if_true:{type:'minecraft:biome',biome_is:['tinker:tin_hills']},then_run:{type:'minecraft:block',result_state:'tinker:lamp'}}},
  'data/tinker/worldgen/biome/tin_hills.json':biome([]),
}};
const hills={'data/hills/worldgen/biome/green_hills.json':biome([])};

// What the pages share, on a desktop and on a phone.
const studio=(page,button)=>{
  const list=()=>openPlace(page,'Mods and datapacks');
  const add=async(...names)=>{
    const plus=await row(page,'Add mod or datapack'), chooser=page.waitForEvent('filechooser');
    await plus.click();
    await (await chooser).setFiles(names.map(([name,files])=>({name,mimeType:'application/zip',buffer:zip(files)})));
  };
  // The tree has lists with the names of these tabs.
  const tab=name=>page.getByRole('button',{name,exact:true}).first();
  const count=name=>tab(name).evaluate(tab=>tab.textContent.replace(/\D/g,''));
  const absent=async name=>assert.equal(await page.getByRole('button',{name,exact:true}).count(),0,name);
  return {list,add,tab,count,absent};
};

async function fromServer(browser,width) {
  const mods=[{id:'tinker',name:'Tinker',version:'1.0',namespaces:['tinker'],files:tinker('1.0')},
    {id:'green_hills_2',kind:'datapack',name:'green_hills_2',namespaces:['hills'],files:hills},
    {id:'engine',name:'Engine',version:'3',namespaces:[],files:{}}];
  const opened=await open(browser,width,{});
  const {server,page,button,click,fits}=opened;
  const {list,tab,count,absent}=studio(page,button);
  await list();
  await button('Retry').waitFor();
  server.state.mods=mods;
  await click('Retry');
  await button('Add Tinker').waitFor();
  // The blocks of a plugin only have their ids.
  await button('Open Demo').waitFor();
  await absent('Add Engine');
  await fits();
  await click('Add Tinker');
  await button('Update Tinker from a file').waitFor();
  assert.equal(await count('Blocks'),'2');
  await fits();
  await page.getByText('Iris cannot read the land of this server.',{exact:true}).last().waitFor();
  server.state.land=land;
  await list();
  await absent('Add Tinker');
  await click('Update Tinker');
  await button('Update Tinker').waitFor({state:'detached'});
  await page.getByText('Reading',{exact:true}).waitFor({state:'detached'});
  if(width<500) await list();
  await click('Open Tinker');
  await tab('Biomes').click();
  await click('Add Tin Hills to region');
  await click('Add to 1 region');
  await click('Open Tin Hills');
  if(width>500) {
    await click('Source');
    await page.waitForFunction(()=>/tinker:lamp/.test(document.body.innerText+[...document.querySelectorAll('textarea')].map(field=>field.value)));
  }
  await list();
  await click('Add green_hills_2');
  await button('Update Hills from a file').waitFor();
  assert.equal(await count('Biomes'),'1');
  await list();
  await page.getByText('On the server',{exact:true}).waitFor({state:'detached'});
  await page.getByText('Datapack of the server',{exact:true}).last().waitFor();
  assert.equal(server.asked('land'),3);
  assert.equal(server.asked('land/minecraft%3Aoverworld'),1);
  await close(opened);
}

async function fromFiles(browser,width) {
  const context=await browser.newContext({viewport:{width,height:width<500 ? 844 : 900}});
  const page=await context.newPage(), problems=[];
  page.setDefaultTimeout(15_000);
  page.on('pageerror',error=>problems.push(error.stack || error.message));
  await context.route('**/*',route=>/^(file|blob):/.test(route.request().url()) ? route.continue() : route.abort());
  const button=name=>page.getByRole('button',{name,exact:true}).last();
  const click=name=>button(name).click();
  const text=value=>page.getByText(value,{exact:true}).last();
  const {list,add,tab,count,absent}=studio(page,button);
  const fits=async()=>assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),`Wider than ${width}px`);
  await page.goto(site);
  const chooser=page.waitForEvent('filechooser');
  await click('Open ZIP');
  await (await chooser).setFiles({name:'demo.zip',mimeType:'application/zip',buffer:zip({
    'dimensions/demo.json':{name:'Demo',regions:['plains']},
    'regions/plains.json':{name:'Plains',landBiomes:['meadow','field']},
    'biomes/meadow.json':{name:'Meadow',derivative:'minecraft:plains',layers:[{palette:[{block:'minecraft:grass_block'}]}]},
    'biomes/field.json':{name:'Field',derivative:'minecraft:plains',layers:[{palette:[{block:'minecraft:grass_block'}]}]},
    'loot/chest.json':{name:'Chest',loot:[]},
  })});
  await button('Toggle sidebar').waitFor();

  await list();
  await add(['tinker-1.0.jar',tinker('1.0')]);
  await button('Update Tinker from a file').waitFor();
  for(const [name,shown] of [['Ores','1'],['Biomes','1'],['Blocks','2'],['Items','3']]) assert.equal(await count(name),shown,name);
  const tabs=tab('Ores').locator('xpath=ancestor::*[.//button[@aria-label="Items"]][1]');
  assert.equal(await tabs.getByRole('button',{name:'Trees',exact:true}).count(),0,'A mod without trees has a tab for them');
  await fits();

  await tab('Biomes').click();
  await click('Add Tin Hills to region');
  await click('Add to 1 region');
  await button('Open Tin Hills').waitFor();
  await tab('Ores').click();
  await click('Tin Ore: Iris');
  await button('Open Tin Ore').waitFor();
  await click('Tin Ore: Off');
  await button('Open Tin Ore').waitFor({state:'detached'});
  await click('Undo');
  await button('Open Tin Ore').waitFor();

  await tab('Blocks').click();
  await click('Select');
  await click('Select Lamp');
  await click('Select Tin Ore');
  await click('Mix in');
  await fits();
  await page.getByRole('button',{name:/^Mix into \d+ files?$/}).click();
  await tab('Items').click();
  await click('Add Tin to loot');
  await click('Add to 1 table');
  // A phone does not say when the draft is saved.
  await (width<500 ? page.waitForTimeout(3000) : text('Draft saved').waitFor());

  // The mods are there again after the page was closed, and not in the ZIP.
  await page.reload();
  await text('demo').click();
  await button('Toggle sidebar').waitFor();
  await list();
  await click('Open Tinker');
  await button('Update Tinker from a file').waitFor();
  await tab('Ores').click();
  await button('Open Tin Ore').waitFor();

  // Of two files, the one without anything for Studio is named.
  await list();
  await add(['green-hills.zip',hills],['notes.zip',{'readme.json':{}}]);
  await button('Open Hills').waitFor();
  await page.getByText(/^notes\.zip: /).waitFor();
  await absent('Open Notes');
  await click('Open Tinker');
  await click('Remove Tinker');
  await page.getByText(/^\d+ files? deleted  ·  \d+ files? changed$/).waitFor();
  await text('Deleted').waitFor();
  await fits();
  await click('Remove');
  await button('Update Tinker from a file').waitFor({state:'detached'});
  // The list of mods has taken the place of the page.
  await click('Undo');
  await button('Open Tinker').waitFor();
  assert.deepEqual(problems,[]);
  await context.close();
}

async function main() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  try {
    for(const width of [1440,390]) {
      await fromServer(browser,width);
      await fromFiles(browser,width);
      console.log(`Mods work at ${width}px, from files and from a server.`);
    }
  } finally {
    await browser.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
