// Find the layouts of a pack in Views, fill in a walled town and a dungeon in Pack, and look into
// the dungeon that Iris planned.
// IRIS_LAYOUT names an answer of Iris, as desktop/check_layouts.dart writes it, instead of a small crypt.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {readFileSync} = require('node:fs');
const {resolve} = require('node:path');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');

const buffer = execFileSync('python3',['-c',`
import json,sys,zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as pack:
    def write(name,value): pack.writestr('hamlet/'+name+'.json',json.dumps(value))
    write('dimensions/hamlet',dict(name='Hamlet',regions=['plains']))
    write('regions/plains',dict(name='Plains',landBiomes=['meadow']))
    write('biomes/meadow',dict(name='Meadow',derivative='minecraft:plains'))
    write('procedural/house',dict(materials=[dict(role='wall',block='minecraft:stone_bricks')],parts=[dict(building=dict(width=7,depth=7))]))
    write('structures/town',dict(layout=dict(town=dict(buildings=[dict(place=['procedural/house'])]))))
    write('structures/shrine',dict(layout=dict(site=dict(objects=[dict(place=['procedural/house'])]))))
    write('structures/abbey',dict(layout=dict(compound=dict(buildings=[dict(place=['procedural/house'])]))))
    write('structures/crypt',dict(layout=dict(dungeon=dict(levels=2))))
    def recipe(name,role,block,part): write('procedural/'+name,dict(materials=[dict(role=role,block=block),dict(role='roof',block='minecraft:spruce_planks')],parts=[part]))
    recipe('barn','wall','minecraft:oak_planks',dict(building=dict(width=9,depth=13)))
    recipe('tower','wall','minecraft:cobblestone',dict(building=dict(width=5,depth=5,floors=3)))
    recipe('well','ring','minecraft:cobblestone',dict(role='ring',box=dict(width=3,height=2,depth=3)))
    recipe('apple','log','minecraft:oak_log',dict(role='log',stem=dict(length=5,radius=.5)))
    recipe('cart','bed','minecraft:barrel',dict(role='bed',box=dict(width=3,height=1,depth=2)))
    def pieces(*names): return [dict(place=['procedural/'+name for name in names])]
    write('structures/village',dict(layout=dict(town=dict(buildings=pieces('house','barn'),center=pieces('well'),
        furniture=pieces('cart'),fields=[dict(objects=pieces('apple'))],gardens=[dict(objects=pieces('apple'))],
        wall=dict(towers=dict(objects=pieces('tower')),gates=dict(objects=pieces('gatehouse')))))))
`]);

function crypt() {
  const floors = [-14,-24], voxels = [];
  const put = (x,y,z,block) => voxels.push(x,y,z,block);
  for (const [level,floor] of floors.entries()) {
    for (let x=-6;x<=6;x++) for (let z=-6;z<=6;z++) {
      put(x+16*level,floor,z,0);
      put(x+16*level,floor+5,z,0);
      if (Math.max(Math.abs(x),Math.abs(z)) === 6) for (let y=1;y<5;y++) put(x+16*level,floor+y,z,0);
    }
    put(16*level,floor+1,0,1);
  }
  const land = [];
  for (let x=-8;x<=24;x++) for (let z=-8;z<=8;z++) land.push(x,0,z,0);
  return {
    replay:{outcome:'COMPLETE · 1 piece',omitted:0,steps:[{action:'PLACE',key:'drawn:site',reason:'Planned by the layout',
      bounds:{minX:-8,minY:-24,minZ:-8,maxX:24,maxY:24,maxZ:8}}]},
    transforms:[{x:0,y:0,z:0,north:'NORTH_NEGATIVE_Z',object:'drawn:site',drawn:true,model:0}],
    diagnostics:[],floors,
    models:[{palette:['minecraft:stone_bricks','minecraft:gold_block'],voxels}],
    ground:{palette:[],voxels:[]},
    land:{palette:['minecraft:grass_block'],voxels:land},
  };
}
const plan = process.env.IRIS_LAYOUT ? JSON.parse(readFileSync(process.env.IRIS_LAYOUT,'utf8')) : crypt();

async function check() {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({viewport:{width:1500,height:1000}});
  page.setDefaultTimeout(8000);
  const errors = [], trace = [], asked = [];
  let answer = {};
  page.on('pageerror',error=>errors.push(error.message));
  // A paired desktop that only exists here. No port is opened.
  await page.route('**/*',async route=>{
    const request = route.request();
    if (request.url().startsWith('file:') || request.url().startsWith('blob:')) return route.continue();
    if (!request.url().endsWith('/iris/v1/preview')) return route.abort();
    const headers = {'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'*'};
    if (request.method() !== 'POST') return route.fulfill({status:204,headers});
    const body = request.postDataJSON();
    if (body.project) return route.fulfill({headers,json:{maps:true,tools:true,regions:false,token:'A'.repeat(43),
      expires:new Date(Date.now()+3600_000).toISOString()}});
    if (body.stop) return route.fulfill({headers,json:{}});
    asked.push(body);
    if (answer.wait) await answer.wait;
    return route.fulfill(answer.fail ? {status:500,headers,json:{}} : {headers,json:{request:body,result:plan}})
      .catch(()=>{});
  });
  const click = async name => {
    trace.push(name);
    await page.getByRole('button',{name,exact:true}).or(page.getByRole('option',{name,exact:true})).last().click();
  };
  const enter = async (name,value) => {
    trace.push(`${name} = ${value}`);
    const field = page.locator(`input[name="${name}"]`).last();
    await field.fill(value);
    await field.press('Enter');
  };
  const open = async path => {
    await click('Search everywhere');
    await enter('Search pack, settings and actions',path);
    await click('Design');
  };
  const source = async () => {
    await click('Source');
    const value = JSON.parse(await page.locator('textarea').last().inputValue());
    await click('Design');
    return value.layout;
  };
  const shots = async (name,height=3200) => {
    for (const width of [1500,1360,390]) {
      await page.setViewportSize({width,height:width === 390 ? height : 1000});
      await page.waitForTimeout(400);
      assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),`${name} is wider than ${width} px`);
      await page.screenshot({path:`build/${name}-${width}.png`});
    }
    await page.setViewportSize({width:1500,height:1000});
  };
  const drawn = key => page.locator(`img[alt="${key}"]`);
  const button = name => page.getByRole('button',{name,exact:true});
  const pair = async () => {
    await click('Iris');
    await click('Connection');
    await page.getByLabel('Preview code',{exact:true}).last().fill('IRP1.41739.'+'A'.repeat(43));
    await click('Connect preview');
  };
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    const chooser = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await chooser).setFiles({name:'hamlet.zip',mimeType:'application/zip',buffer});

    await open('structures/town.json');
    await click('Structure');
    await click('Add Wall');
    await click('Defaults of Wall towers');
    await click('Defaults of Wall gates');
    await click('Add Wall moat');
    await enter('Wall height','9');
    await click('Choose Wall towers shape');
    await click('SQUARE');
    await enter('Wall towers rise','6');
    await enter('Wall gates width','5');
    await enter('Wall moat depth','3');
    await shots('layout-wall');
    assert.deepEqual((await source()).town.wall,{towers:{shape:'SQUARE',rise:6},gates:{width:5},moat:{depth:3},height:9});

    await click('Add Themes');
    await click('Open Themes 1 materials');
    await click('Open Themes 1 materials 1');
    for (const width of [1500,1360,390]) {
      await page.setViewportSize({width,height:1000});
      await click('Choose Themes 1 materials 1 role');
      await page.getByRole('option',{name:'rampart-floor',exact:true}).waitFor();
      await page.screenshot({path:`build/layout-theme-role-${width}.png`});
      await page.keyboard.press('Escape');
    }
    await page.setViewportSize({width:1500,height:1000});
    await click('Choose Themes 1 materials 1 role');
    await click('rampart-trim');
    assert.equal((await source()).themes[0].materials[0].role,'rampart-trim');

    await open('structures/shrine.json');
    await click('Structure');
    await enter('Max cut','40');
    await enter('Max cut','8');
    await enter('Terraces','3');
    for (const setting of ['Retaining','Steps','Fence']) await click('Add '+setting);
    await enter('Blocks to next site','240');
    await shots('layout-site');
    const {apart,site:{objects,...site}} = await source();
    assert.equal(apart,240);
    assert.deepEqual([site.maxCut,site.terraces],[8,3]);
    assert.deepEqual(Object.keys(site).filter(name=>['retaining','steps','fence'].includes(name)).length,3);

    await open('structures/abbey.json');
    await click('Structure');
    for (const name of ['Add Cloister','Add Ward','Defaults of Ward wall']) await click(name);
    await shots('layout-compound');

    await open('structures/town.json');
    await click('Structure');
    for (const name of ['Add Fields','Add Gardens','Defaults of Road','Defaults of Lane']) await click(name);
    await shots('layout-town',4200);

    await open('structures/crypt.json');
    await click('Structure');
    await click('Defaults of Entrance');
    await click('Choose Entrance way');
    await click('SHAFT');
    await click('Add Corridors');
    await click('Choose Corridors 1 style');
    await click('CANAL');
    await enter('Corridors 1 doors','0.5');
    await click('Close Corridors');
    await click('Add Chambers');
    await click('Choose Chambers 1 shape');
    await click('HALL');
    await click('Add Chambers 1 furniture');
    await click('Add Contents');
    await click('Choose Chambers 1 furniture 1 at');
    await click('CORNER');
    await click('Close Chambers 1 furniture');
    await page.locator('input[name="Chambers 1 zone 2"]').fill('0.5');
    await page.keyboard.press('Enter');
    await click('Choose Contents 1 area');
    await click('END');
    await shots('layout-dungeon-form');
    assert.deepEqual((await source()).dungeon,{levels:2,entrance:{way:'SHAFT'},corridors:[{style:'CANAL',doors:.5}],
      chambers:[{shape:'HALL',furniture:[{blocks:[{}],at:'CORNER'}],zone:[0,.5]}],contents:[{area:'END'}]});

    for (const name of ['Hall','Canal']) await drawn(name).waitFor();
    assert.equal(await button('Connect Iris').count(),0);
    await page.screenshot({path:'build/layout-rooms.png'});

    await open('structures/village.json');
    await page.getByText('Sketch · 7 objects',{exact:true}).waitFor();
    const names = ['House','Barn','Well','Cart','Apple','Tower'];
    for (const name of names) await drawn(name).waitFor();
    for (const gone of ['Footprint','Textured model','Start','Final layout','Next','Assemble','Next seed'])
      assert.equal(await page.getByRole('button',{name:gone,exact:true}).count(),0,gone+' is still there');
    assert.equal(await page.locator('input[name="Assembly seed"]').count(),0);
    assert.equal(await button('Structure templates').count(),1);
    await shots('layout-sketch',1500);
    const sound = await drawn('House').getAttribute('src');
    await page.getByRole('slider',{name:'Decay',exact:true}).press('End');
    await page.waitForFunction(old=>document.querySelector('img[alt="House"]').src!==old,sound);
    await page.waitForTimeout(600);
    await shots('layout-sketch-decayed',1500);
    await click('Open Barn');
    await page.getByText('Hierarchy',{exact:true}).waitFor();
    await button('Switch to Building part Barn').waitFor();

    await click('Used by (1)');
    await page.getByRole('option',{name:'Village',exact:true}).click();
    await page.getByText('Sketch · 7 objects',{exact:true}).waitFor();

    const begin = async kind => {
      await click('Pack');
      if (await button('Back to Pack').count()) await click('Back to Pack');
      await click('New');
      await click(kind);
    };
    const named = name => page.getByLabel('Name',{exact:true}).last().fill(name);
    // A new structure begins with something that Iris can plan.
    for (const [kind,layout] of [['Town',{town:{buildings:[{place:['procedural/barn']}]}}],['Structure',{site:{center:[{place:['procedural/barn']}]}}],
      ['Castle',{compound:{main:[{place:['procedural/barn']}]}}],['Dungeon',{dungeon:{}}]]) {
      await begin(kind);
      assert.equal(await button('Required fields only').count(),0);
      await named('New '+kind.toLowerCase());
      await click('Create');
      await click('Design');
      await page.getByText(kind === 'Dungeon' ? 'Needs Iris' : 'Sketch · 1 object',{exact:true}).waitFor();
      assert.deepEqual(await source(),layout);
    }
    // A template brings the recipes of what it places.
    for (const [kind,template,layout,objects] of [['Structure','Stone circle','site',2],['Town','Hamlet','town',4],['Castle','Border fort','compound',3],['Dungeon','Crypt','dungeon',0]]) {
      await begin(kind);
      await click('Choose start');
      await click(template);
      await named('My '+template.toLowerCase());
      await click('Create');
      await (objects ? page.getByText(`Sketch · ${objects} objects`,{exact:true}) : page.locator('input[name="Levels"]')).waitFor();
      assert((await source())[layout],template+' has no '+layout);
    }

    // The view shows every layout by what it is, and changes none.
    await click('Views');
    await click('Structures');
    await button('Edit in Pack').waitFor();
    const search = page.locator('input[name="Search structures"]').last();
    await search.fill('crypts');
    await click('Crypt');
    await search.fill('');
    for (const gone of ['Structure templates','Compound'])
      assert.equal(await button(gone).count(),0,gone+' is in the view');
    await button('New town').waitFor();
    await click('Towns');
    assert.equal(await button('New town').count(),0);
    await click('Towns');
    await button('New town').waitFor();

    // Iris plans what is on the screen, and again after a change. The last plan stays until then.
    let go;
    answer = {wait:new Promise(done=>{go=done;})};
    await pair();
    await click('Views');
    await click('Structures');
    await page.getByText('Sampling with Iris on desktop',{exact:true}).first().waitFor();
    assert.equal(await page.locator('canvas').count(),0);
    await page.screenshot({path:'build/layout-planning.png'});
    go();
    await button('Level 2').waitFor();
    await page.locator('canvas').first().waitFor();
    assert.deepEqual(asked.map(body=>body.path),['structures/crypt.json']);
    answer = {wait:new Promise(done=>{go=done;})};
    await click('Next seed');
    await click('Next seed');
    await page.getByText('Sampling with Iris on desktop',{exact:true}).first().waitFor();
    assert(await page.locator('canvas').count()>0,'The last plan went away');
    await click('Cancel');
    await button('Assemble').waitFor();
    assert.equal(await page.locator('canvas').count(),0);
    await page.waitForTimeout(900);
    assert.equal(asked.length,2,'A cancelled plan was asked for again');
    go();
    answer = {fail:true};
    await click('Assemble');
    await page.getByText(/Preview unavailable/).first().waitFor();
    await page.waitForTimeout(900);
    assert.equal(asked.length,3,'A failed plan was asked for again');
    answer = {};
    await click('Town');
    await button('Footprint').waitFor();
    await click('Crypt');
    await button('Level 2').waitFor();
    await shots('layout-view',1500);
    await click('Edit in Pack');
    await click('Structure');
    await page.locator('canvas').first().waitFor();
    await shots('layout-pack',2600);
    await click('Footprint');
    assert.equal(await page.getByRole('button',{name:'Level '+plan.floors.length,exact:true}).count(),1);
    assert.equal(await page.getByText('drawn:site').count(),0);
    await shots('layout-dungeon-plan',1500);
    await click('Textured model');
    await page.waitForTimeout(1500);
    await shots('layout-dungeon-level',1500);
    const canvas = page.locator('canvas').last();
    const picture = () => canvas.evaluate(node=>node.toDataURL());
    const first = await picture();
    for (const name of ['Level 2','Outside']) {
      await click(name);
      await page.waitForTimeout(1500);
      assert.notEqual(await picture(),first,name+' shows the same as Level 1');
      await page.screenshot({path:`build/layout-dungeon-${name.toLowerCase().replace(' ','-')}.png`});
    }
    assert.deepEqual(errors,[]);
    console.log('A town takes a wall, a dungeon its rooms, and a level of it opens, at 1500, 1360 and 390 px.');
  } catch (error) {
    await page.screenshot({path:'build/layouts-failed.png'});
    console.error(trace.slice(-6),errors);
    throw error;
  } finally {
    await browser.close();
  }
}
check().catch(error=>{console.error(error);process.exitCode=1;});
