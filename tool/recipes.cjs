// Authors a procedural object with params, themes, wear and a shared setting, then a structure with a layout.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');
const {inLine} = require('./controls.cjs');
const {find,make} = require('./tree.cjs');

const buffer = execFileSync('python3',['-c',`
import json, sys, zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as archive:
    def write(path, value):
        archive.writestr('hamlet/'+path+'.json',json.dumps(value))
    write('dimensions/hamlet',dict(regions=['plain']))
    write('regions/plain',dict(landBiomes=['plain']))
    write('biomes/plain',dict(layers=[dict(palette=[dict(block='minecraft:grass_block')])]))
    write('procedural/cottage',dict(
        materials=[dict(role='wall',block='minecraft:white_terracotta'),dict(role='roof',block='minecraft:spruce_planks')],
        parts=[dict(building=dict(width=9,depth=7,windows=[{}],doors=[{}]))]))
    write('procedural/snag',dict(
        materials=[dict(role='wood',block='minecraft:oak_wood')],
        parts=[dict(stem=dict(length=22,lean=45,facing=20),children=[dict(at=0.4,stem=dict(length=12,lean=-55,facing=20))])]))
    write('snippet/procedural-part/yard',[
        dict(role='wall',offset=dict(x=8),box=dict(width=3,depth=3,height=1)),
        dict(role='roof',offset=dict(x=8,y=1),blocks=[{},dict(up=1,fixture=dict(block='minecraft:lantern'))])])
    write('snippet/procedural-drawing/hut',dict(
        legend=[dict(symbol='#',role='wall'),dict(symbol='^>v<',role='roof',form='STAIRS')],
        layers=[dict(height=3,rows=['#####','#   #','#   #','## ##']),dict(rows=['vvvvv','#####','#####','^^^^^'])]))
    write('procedural/hut',dict(
        materials=[dict(role='wall',block='minecraft:white_terracotta'),dict(role='roof',block='minecraft:spruce_planks')],
        parts=[dict(drawing='snippet/procedural-drawing/hut')]))
    write('structures/hamlet',dict())
`]);

async function check() {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({viewport:{width:1360,height:900},offline:true});
  page.setDefaultTimeout(5000);
  const errors = [], trace = [];
  page.on('pageerror',error=>errors.push(error.message));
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
    trace.push(path);
    await find(page,path);
    await click('Design');
  };
  const source = async () => {
    await click('Source');
    const value = JSON.parse(await page.locator('textarea').last().inputValue());
    await click('Design');
    return value;
  };
  const shots = async (name,height=2400,shown) => {
    const show = async () => {
      if (!shown) return;
      const cut = await shown.evaluate(node=>{
        node.scrollIntoView({block:'center'});
        return [node,...node.querySelectorAll('*')].some(part=>part.scrollWidth>part.clientWidth+1);
      });
      assert(!cut,`${name} is cut off`);
    };
    await show();
    await page.screenshot({path:`build/${name}.png`});
    await page.setViewportSize({width:390,height});
    await page.waitForTimeout(300);
    if (name === 'recipe-building') await inLine(page,['Part','Materials','Params','Themes','Variants']);
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),name+' is wider than a phone');
    await show();
    await page.screenshot({path:`build/${name}-phone.png`});
    await page.setViewportSize({width:1360,height:900});
  };
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    const chooser = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await chooser).setFiles({name:'hamlet.zip',mimeType:'application/zip',buffer});

    await open('procedural/cottage.json');
    await click('Params');
    await click('Add param');
    await page.getByLabel('Name',{exact:true}).last().fill('width');
    await click('Add param');
    await enter('width value','13');
    await click('Part');
    await click('Value of Width');
    await click('Param');
    await enter('Times','0.5');
    await enter('Plus','4');
    await click('Apply Width');
    await click('Add part');
    await click('Add shared setting');
    await click('Yard');
    await click('Themes');
    await click('Add theme');
    await page.getByLabel('Name',{exact:true}).last().fill('oak');
    await click('Add theme');
    await click('Add Wear');
    await click('Add Wear overgrowth');
    await shots('recipe-wear',844,page.locator('input[name="Wear rubble"]').last());
    await click('Variants');
    await click('Width');
    await click('Mutate');
    await shots('recipe-variants',844,page.getByRole('button',{name:'Mutate',exact:true}).last());
    await click('Select parts.0');
    await click('Materials');
    await click('Add role');
    await click('floor');
    await click('Part');
    for (const width of [1500,1360]) {
      await page.setViewportSize({width,height:900});
      await page.waitForTimeout(300);
      await inLine(page,['Part','Materials','Params','Themes','Variants']);
      await page.screenshot({path:`build/recipe-building${width===1500?'-wide':''}.png`});
    }
    await shots('recipe-building');
    const object = await source();
    assert.deepEqual(object.params,[{name:'width',value:13}]);
    assert.deepEqual(object.parts[0].building.width,{param:'width',times:.5,plus:4});
    assert.equal(object.parts[1],'snippet/procedural-part/yard');
    assert.equal(object.themes[0].name,'oak');
    assert(object.wear);
    assert.deepEqual(object.materials.map(material=>material.role),['wall','roof','floor']);

    await open('procedural/snag.json');
    const blocks = async () => {
      await page.waitForTimeout(300);
      return parseInt((await page.getByText(/\d+ blocks · #0$/).last().textContent()).match(/(\d+) blocks/)[1]);
    };
    const loose = await blocks();
    await click('Variants');
    const joining = page.getByRole('switch',{name:'Joined',exact:true}).last();
    await page.locator('label',{has:joining}).getByText('True').click();
    const joined = await blocks();
    assert(joined>loose,`${loose} blocks, ${joined} when they are joined`);
    await shots('recipe-joined',844,joining);
    await click('Part');
    const asParent = page.getByRole('button',{name:'Joined as parent',exact:true}).last();
    await shots('part-joined',844,asParent);
    await click('Joined false');
    assert.equal(await blocks(),loose);
    await click('Select parts.0.children.0');
    await click('Joined true');
    const child = await blocks();
    assert(child>loose && child<joined,`${loose} blocks, ${child} when the child is joined and ${joined} when all are`);
    const snag = await source();
    assert.deepEqual([snag.joined,snag.parts[0].joined,snag.parts[0].children[0].joined],[true,false,true]);

    // The mouse drags a part to another place in the list.
    const place = key => page.getByRole('button',{name:`Select ${key}`,exact:true}).last().boundingBox();
    const drag = async (from,to,share,held) => {
      trace.push(`${from} at ${share} of ${to}`);
      const start = await place(from), goal = await place(to);
      await page.mouse.move(start.x+40,start.y+start.height/2);
      await page.mouse.down();
      await page.mouse.move(goal.x+40,goal.y+goal.height*share,{steps:8});
      if (held) await held();
      await page.mouse.up();
      await page.waitForTimeout(200);
    };
    const shapes = async () => (await source()).parts.map(part=>[...Object.keys(part),...(part.children??[]).flatMap(Object.keys)]
      .filter(key=>['stem','blob'].includes(key)).join(' '));
    await click('Add part');
    await click('Add blob');
    assert.deepEqual(await shapes(),['stem stem','blob']);
    await drag('parts.1','parts.0',.5,()=>page.screenshot({path:'build/parts-drag.png'}));
    await page.getByRole('button',{name:'Part parts.0.children.1',exact:true}).last().waitFor();
    assert.deepEqual(await shapes(),['stem stem blob']);
    await drag('parts.0.children.1','parts.0.children.0',.1);
    assert.deepEqual(await shapes(),['stem blob stem']);
    await click('Undo');
    await drag('parts.0.children.1','parts.0',.1,()=>page.keyboard.press('Escape'));
    await drag('parts.0.children.1','parts.0.children.1',.9);
    assert.deepEqual(await shapes(),['stem stem blob']);
    await click('Redo');
    assert.deepEqual(await shapes(),['stem blob stem']);
    await drag('parts.0.children.0','parts.0.children.1',2.5);
    assert.deepEqual(await shapes(),['stem stem','blob']);
    await page.keyboard.press('ControlOrMeta+ArrowUp');
    assert.deepEqual(await shapes(),['blob','stem stem']);
    // The focus goes along, so Enter and Space do not choose the neighbor.
    for (const key of ['Enter','Space']) {
      await click('Select parts.0');
      await page.keyboard.press('ControlOrMeta+ArrowDown');
      await page.locator('[aria-label="Select parts.1"]:focus').waitFor();
      await page.keyboard.press(key);
      await page.keyboard.press('ControlOrMeta+ArrowUp');
      assert.deepEqual(await shapes(),['blob','stem stem'],`${key} chooses the neighbor of a part that moved`);
    }
    // In a field these keys move the cursor.
    await page.locator('input[name="Radius"]').last().press('ControlOrMeta+ArrowDown');
    assert.deepEqual(await shapes(),['blob','stem stem']);
    // Outside of the list the mouse lets go of a part, also when its last move was still over a row.
    const over = await place('parts.0'), out = {x:over.x+over.width+250,y:over.y+over.height};
    await drag('parts.1','parts.0',.1,()=>page.mouse.move(out.x,out.y));
    assert.deepEqual(await shapes(),['blob','stem stem'],'A drop outside of the list moves a part');
    await page.evaluate(()=>addEventListener('pointermove',event=>{globalThis.mouse=event.pointerId;},{once:true}));
    for (const [type,at] of [['pointerup',out],['pointercancel',{x:over.x+40,y:over.y+2}]]) {
      await drag('parts.1','parts.0',.1,()=>page.evaluate(([type,at])=>dispatchEvent(new PointerEvent(type,
        {pointerId:globalThis.mouse,pointerType:'mouse',clientX:at.x,clientY:at.y})),[type,at]));
      assert.deepEqual(await shapes(),['blob','stem stem'],`${type} moves a part`);
    }
    // A finger on the list leaves the drag to the mouse.
    await drag('parts.1','parts.0',.1,()=>page.getByRole('button',{name:'Select parts.0',exact:true}).last().evaluate(row=>{
      for (const type of ['pointerdown','pointercancel'])
        row.dispatchEvent(new PointerEvent(type,{bubbles:true,pointerId:77,pointerType:'touch',buttons:type==='pointerdown'?1:0}));
    }));
    assert.deepEqual(await shapes(),['stem stem','blob']);
    // A press that ends outside of the list is over, and the next one there drags nothing in.
    const row = await place('parts.0'), add = await page.getByRole('button',{name:'Add part',exact:true}).last().boundingBox();
    await page.mouse.move(row.x+40,row.y+row.height/2);
    await page.mouse.down();
    await page.mouse.move(add.x-12,add.y+add.height/2);
    assert.equal(await page.getByText('Root',{exact:true}).count(),0,'A press that leaves the list drags a part');
    await page.mouse.up();
    await page.mouse.down();
    await page.mouse.move(row.x+40,row.y+row.height*1.5,{steps:8});
    assert.equal(await page.getByText('Root',{exact:true}).count(),0,'An old press drags a part');
    await page.mouse.up();
    assert.deepEqual(await shapes(),['stem stem','blob']);
    await click('Undo');
    assert.deepEqual(await shapes(),['blob','stem stem']);
    await click('Select parts.1');
    assert.equal(await page.getByRole('button',{name:/^Delete parts\./}).count(),0,'A row has a button of its own to delete');

    await make(page,'object');
    await page.getByLabel('Name',{exact:true}).last().fill('Bare');
    await click('Create');
    await click('Add blob');
    assert(await blocks()>0,'The first part of an empty object is not drawn');

    await make(page,'object');
    await page.getByLabel('Name',{exact:true}).last().fill('Home');
    await click('Choose start');
    await click('Cottage');
    assert.equal(await page.getByLabel('Name',{exact:true}).last().inputValue(),'Home');
    await click('Create');
    assert(await blocks()>200,'The cottage is not drawn');
    assert.deepEqual(Object.keys((await source()).parts[0]),['building']);

    await open('snippet/procedural-part/yard.json');
    await page.getByText('Part sketch',{exact:true}).waitFor();
    await page.getByText(/^3 × 3 × 3 blocks/).waitFor();

    await open('procedural/hut.json');
    assert(await blocks()>40,'The drawing in a file is not drawn');
    await click('Open Shared procedural drawing Hut');
    await click('Design');
    const cell = 24;
    const grid = async layer => (await page.getByLabel(`Layer ${layer}`,{exact:true}).last().boundingBox());
    const ground = await grid(1);
    await page.mouse.click(ground.x+cell*3.5,ground.y+cell*2.5);
    await click('Layer above');
    await click('Erase');
    const roof = await grid(2);
    await page.mouse.move(roof.x+cell*1.5,roof.y+cell*1.5);
    await page.mouse.down();
    await page.mouse.move(roof.x+cell*3.5,roof.y+cell*1.5,{steps:4});
    await page.mouse.up();
    await shots('drawing-design',2000,page.getByRole('button',{name:'Add symbol',exact:true}).last());
    const layers = (await source()).layers.map(layer=>layer.rows);
    assert.deepEqual(layers,[['#####','# # #','#   #','## ##'],['   vv','#####','#####','^^^^^']]);

    await open('structures/hamlet.json');
    await click('Structure');
    for (const kind of ['Site','Compound','Dungeon','Town']) {
      await click(kind);
      const structure = await source();
      assert.deepEqual(Object.keys(structure.layout),[kind.toLowerCase()]);
      await click('Structure');
    }
    await shots('structure-town',3000);
    assert.deepEqual(errors,[]);
    console.log('Procedural objects take params, themes, wear and shared settings, their parts are joined and dragged, a drawing is edited cell by cell, and structures take a layout, at 1500, 1360 and 390 px.');
  } catch (error) {
    await page.screenshot({path:'build/recipes-failed.png'});
    console.error(trace.slice(-6),errors);
    throw error;
  } finally {
    await browser.close();
  }
}
check().catch(error=>{console.error(error);process.exitCode=1;});
