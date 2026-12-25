// Authors a recipe with params, themes, wear and a snippet, then a structure with a layout.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');
const {inLine} = require('./controls.cjs');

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
    write('structures/hamlet',dict(startPool='none'))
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
    await click('Search everywhere');
    await enter('Search pack, settings and actions',path);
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
    if (name === 'recipe-building') await inLine(page,['Parts','Materials','Params','Themes','Variants','Placement']);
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
    await click('Parts');
    await click('Value of Width');
    await click('Param');
    await enter('Times','0.5');
    await enter('Plus','4');
    await click('Apply Width');
    await click('Add root');
    await click('Add snippet');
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
    await click('Parts');
    await click('Select parts.0');
    await click('Materials');
    await click('Add role');
    await click('floor');
    await click('Parts');
    for (const width of [1500,1360]) {
      await page.setViewportSize({width,height:900});
      await page.waitForTimeout(300);
      await inLine(page,['Parts','Materials','Params','Themes','Variants','Placement']);
      await page.screenshot({path:`build/recipe-building${width===1500?'-wide':''}.png`});
    }
    await shots('recipe-building');
    const recipe = await source();
    assert.deepEqual(recipe.params,[{name:'width',value:13}]);
    assert.deepEqual(recipe.parts[0].building.width,{param:'width',times:.5,plus:4});
    assert.equal(recipe.parts[1],'snippet/procedural-part/yard');
    assert.equal(recipe.themes[0].name,'oak');
    assert(recipe.wear);
    assert.deepEqual(recipe.materials.map(material=>material.role),['wall','roof','floor']);

    await open('procedural/snag.json');
    const blocks = async () => {
      await page.waitForTimeout(300);
      return parseInt(await page.getByText(/^\d+ blocks · #0/).last().textContent());
    };
    const loose = await blocks();
    await click('Variants');
    const joining = page.getByRole('switch',{name:'Joined',exact:true}).last();
    await page.locator('label',{has:joining}).getByText('True').click();
    const joined = await blocks();
    assert(joined>loose,`${loose} blocks, ${joined} when they are joined`);
    await shots('recipe-joined',844,joining);
    await click('Parts');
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

    await click('Pack');
    await click('New');
    await click('Recipe');
    await page.getByLabel('Name',{exact:true}).last().fill('Bare');
    await click('Choose start');
    await click('Required fields only');
    await click('Create');
    await click('Design');
    await click('Add root');
    await click('Add blob');
    assert(await blocks()>0,'The first part of an empty recipe is not drawn');

    await click('Pack');
    if (await page.getByRole('button',{name:'Back to Pack',exact:true}).count()) await click('Back to Pack');
    await click('New');
    await click('Recipe');
    await page.getByLabel('Name',{exact:true}).last().fill('Home');
    await click('Choose start');
    await click('Cottage');
    assert.equal(await page.getByLabel('Name',{exact:true}).last().inputValue(),'Home');
    await click('Create');
    assert(await blocks()>200,'The cottage is not drawn');
    assert.deepEqual(Object.keys((await source()).parts[0]),['building']);

    await click('Search everywhere');
    await enter('Search pack, settings and actions','snippet/procedural-part/yard.json');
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
      assert(!('startPool' in structure));
      await click('Structure');
    }
    await shots('structure-town',3000);
    assert.deepEqual(errors,[]);
    console.log('Recipes take params, themes, wear and snippets, their parts are joined, a drawing is edited cell by cell, and structures take a layout, at 1500, 1360 and 390 px.');
  } catch (error) {
    await page.screenshot({path:'build/recipes-failed.png'});
    console.error(trace.slice(-6),errors);
    throw error;
  } finally {
    await browser.close();
  }
}
check().catch(error=>{console.error(error);process.exitCode=1;});
