// Every setting with a fixed set of values, by keyboard, pointer and touch.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

const buffer = execFileSync('python3',['-c',`
import json, sys, zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as archive:
    def write(path, **values):
        archive.writestr('coast/'+path+'.json',json.dumps(values))
    write('dimensions/coast',regions=['first','lost'],terrainSamplingStep=3,
        blockFallbacks={'minecraft:oak_log':'mod:pillar'},regionStyle=dict(style='SIMPLEX'),
        hydrology=dict(fluids=[dict(name='water'),dict(name='lava')],tiers=[dict(name='stream',fluid='water')]),
        importedFeatures=dict(disabled=['minecraft:ore']),
        terrainTransform=dict(id='mod:raise',version='2'))
    write('regions/first',landBiomes=['dunes'])
    write('biomes/dunes',derivative='minecraft:desert',vanillaDerivative='mod:dunes',
        layers=[dict(palette=[dict(block='minecraft:sand')])],color='#aabbcc',
        customDerivitives=[dict(id='dunes',tags=['minecraft:is_beach'])])
    write('image-maps/coast',source='coast',type='RGB_HEIGHT',outOfBounds='CLAMP',colors={'#aabbcc':'dunes'})
    write('biomes/odd',caveMode=True,derivative=['minecraft:plains'],color=dict(red=1),
        layers=[dict(palette=[dict(block='')])])
    write('blocks/blank',block='')
    write('blocks/crank',block='mod:crank',data=dict(turn='left'))
    write('blocks/beam',block='minecraft:oak_log',data=dict(axis='w'))
`]);
const page = resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html');
const screens = {
  desktop: {viewport:{width:1440,height:900}},
  phone: {viewport:{width:390,height:844},hasTouch:true,isMobile:true},
};

async function check(browser, name) {
  const touch = name === 'phone';
  const context = await browser.newContext({offline:true,...screens[name]});
  const tab = await context.newPage();
  tab.setDefaultTimeout(7000);
  const errors = [];
  tab.on('pageerror',e=>errors.push(e.message));
  const press = target => touch ? target.tap() : target.click();
  const button = label => tab.getByRole('button',{name:label,exact:true}).last();
  const click = label => press(button(label));
  const row = value => tab.getByRole('option',{name:value,exact:true});
  const search = tab.getByRole('combobox');
  const list = tab.getByRole('listbox');
  const status = text => tab.getByRole('status').filter({hasText:text}).waitFor();
  const key = value => tab.keyboard.press(value);
  const focused = () => tab.evaluate(()=>document.activeElement.getAttribute('aria-label'));
  const returns = label => tab.waitForFunction(label=>
    document.activeElement.getAttribute('aria-label') === label && !document.querySelector('[role=listbox]'),label);
  const settled = () => tab.evaluate(()=>new Promise(done=>
    requestAnimationFrame(()=>requestAnimationFrame(done))));
  // The row Enter takes, read the way a screen reader finds it.
  const active = () => search.evaluate(field=>
    document.getElementById(field.getAttribute('aria-activedescendant'))?.getAttribute('aria-label') ?? '');
  const seen = async value => {
    const [box,area] = [await row(value).boundingBox(),await list.boundingBox()];
    return box.y >= area.y-1 && box.y+box.height <= area.y+area.height+1;
  };
  const shown = () => tab.getByRole('option').evaluateAll(rows=>rows.map(e=>e.getAttribute('aria-label')));
  const file = async path => {
    await click('Search everywhere');
    const field = tab.locator('input[name="Search files, settings and actions"]');
    await field.fill(path);
    await field.press('Enter');
  };
  const setting = query => tab.locator('input[name="Find a setting"]').fill(query);
  const shot = part => process.env.IRIS_CAPTURES
    ? tab.screenshot({path:`build/options-${name}-${part}.png`}) : null;

  try {
    await tab.goto(pathToFileURL(page).href);
    const chooser = tab.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await chooser).setFiles({name:'coast.zip',mimeType:'application/zip',buffer});

    // A long list opens on its value with the field ready for typing.
    await file('biomes/dunes.json');
    await setting('derivative');
    await click('Edit derivative');
    await search.waitFor();
    await tab.waitForFunction(()=>document.activeElement.getAttribute('role') === 'combobox');
    assert.equal(await search.getAttribute('aria-expanded'),'true');
    assert.equal(await search.getAttribute('aria-controls'),await list.getAttribute('id'));
    assert.equal(await focused(),await list.getAttribute('aria-label'));
    assert.equal(await active(),'minecraft:desert');
    assert.equal(await row('minecraft:desert').getAttribute('aria-selected'),'true');
    assert.ok(await seen('minecraft:desert'));
    const total = Number(await row('minecraft:desert').getAttribute('aria-setsize'));
    assert.ok(total > 60);
    assert.ok((await shown()).length < total);
    await shot('long');
    const width = tab.viewportSize().width;
    for (const target of [search,list,row('minecraft:desert')]) {
      const box = await target.boundingBox();
      assert.ok(box.x >= 0 && box.x+box.width <= width);
    }
    assert.equal(await tab.evaluate(()=>document.documentElement.scrollWidth),width);
    if (touch) {
      assert.ok((await row('minecraft:desert').boundingBox()).height >= 44);
      assert.equal(await search.evaluate(e=>e.inputMode),'none');
      await search.tap();
      assert.equal(await search.evaluate(e=>e.inputMode),'search');
    }

    // Keys move through the whole list and keep the row in view.
    await key('Home');
    const first = await active();
    assert.ok(await seen(first));
    await key('ArrowUp');
    assert.equal(await active(),first);
    await key('ArrowDown');
    assert.equal(await active(),(await shown())[1]);
    await key('PageDown');
    assert.notEqual(await active(),first);
    assert.ok(await seen(await active()));
    await key('End');
    const last = await active();
    assert.equal(await row(last).getAttribute('aria-posinset'),String(total));
    assert.ok(await seen(last));
    await key('PageUp');
    assert.notEqual(await active(),last);
    await key('Escape');
    await returns('Edit derivative');
    await tab.getByText('minecraft:desert',{exact:true}).first().waitFor();

    // Typing filters at once and puts the closest name first.
    await key('Enter');
    await search.waitFor();
    await search.fill('Minecraft:PLAINS');
    assert.equal(await active(),'minecraft:plains');
    assert.deepEqual((await shown()).slice(0,2),['minecraft:plains','minecraft:snowy_plains']);
    await search.fill('no such biome');
    await status('No matching choices.');
    assert.equal(await tab.getByRole('option').count(),0);
    await search.dispatchEvent('keydown',{key:'Escape',isComposing:true});
    await settled();
    assert.equal(await search.inputValue(),'no such biome');
    await search.fill('');
    assert.equal(await active(),'minecraft:desert');
    await search.fill('snowy plains');
    await tab.keyboard.down('Enter');
    await returns('Edit derivative');
    // Holding the key does not open the picker again.
    await tab.keyboard.down('Enter');
    await settled();
    assert.equal(await search.count(),0);
    await tab.keyboard.up('Enter');
    await tab.getByText('minecraft:snowy_plains',{exact:true}).first().waitFor();

    // A value a mod adds is marked and stays possible.
    await setting('vanillaDerivative');
    await button('Edit vanillaDerivative').getByText('Unknown',{exact:true}).waitFor();
    const [value,mark] = await Promise.all(['mod:dunes','Unknown'].map(text=>
      button('Edit vanillaDerivative').getByText(text,{exact:true}).boundingBox()));
    assert.ok(Math.abs(value.y-mark.y) < 1);
    await click('Edit vanillaDerivative');
    assert.equal(await active(),'mod:dunes');
    assert.equal(await row('mod:dunes').getAttribute('aria-description'),'Unknown');
    await shot('unknown');
    await search.fill('mod:shore');
    await click('Use mod:shore');
    await returns('Edit vanillaDerivative');
    await button('Edit vanillaDerivative').getByText('mod:shore',{exact:true}).waitFor();
    await click('Edit vanillaDerivative');
    await search.fill('beach');
    await press(row('minecraft:beach'));
    await returns('Edit vanillaDerivative');
    assert.equal(await button('Edit vanillaDerivative').getByText('Unknown',{exact:true}).count(),0);

    // A short list shows every value in one press and takes no other.
    await file('image-maps/coast.json');
    await click('Settings');
    await setting('outOfBounds');
    await click('Edit outOfBounds');
    assert.deepEqual(await shown(),['FALLBACK','CLAMP','REPEAT','MIRROR','ERROR']);
    for (const value of await shown()) assert.ok(await seen(value));
    await shot('short');
    await search.fill('SMEAR');
    assert.equal(await button('Use SMEAR').count(),0);
    await search.fill('');
    await press(row('MIRROR'));
    await returns('Edit outOfBounds');
    await button('Edit outOfBounds').getByText('MIRROR',{exact:true}).waitFor();
    if (!touch) {
      await tab.setViewportSize({width:540,height:844});
      await click('Edit outOfBounds');
      for (const value of await shown()) assert.ok(await seen(value));
      await key('Escape');
      await returns('Edit outOfBounds');
      await tab.setViewportSize(screens[name].viewport);
      await tab.getByPlaceholder('Search pack').waitFor();
    }

    // List entries and map keys use it too.
    await file('dimensions/coast.json');
    await click('Settings');
    await setting('terrainSamplingStep');
    await button('Edit terrainSamplingStep').getByText('Unknown',{exact:true}).waitFor();
    await setting('regions');
    await click('Edit regions');
    await button('Edit #2').getByText('Unknown',{exact:true}).waitFor();
    await click('Edit #2');
    // A region has to exist, so a name without a file is only offered as a new one.
    await search.fill('inland');
    await status('No matching choices.');
    assert.equal(await button('Use inland').count(),0);
    await shot('footer');
    // A dialog that follows the picker keeps the keyboard to itself.
    await click('Create regions');
    await tab.getByLabel('Resource key',{exact:true}).waitFor();
    await settled();
    await key('Enter');
    await settled();
    assert.equal(await search.count(),0);
    await click('Close');
    await click('Edit #2');
    await press(row('first'));
    await returns('Edit #2');
    await click('Up one level');
    await click('Add property');
    await search.fill('fluid height');
    await key('Enter');
    await tab.locator('input[name="fluidHeight"]').first().waitFor();
    await click('Add property');
    await search.fill('customRules');
    await click('Use customRules');
    await press(row('array'));
    await tab.getByText('customRules',{exact:true}).first().waitFor();
    await click('Up one level');
    await setting('blockFallbacks');
    await click('Edit blockFallbacks');
    await button('Edit minecraft:oak_log').getByText('Unknown',{exact:true}).waitFor();
    await click('Add property');
    await tab.getByLabel('Find a block',{exact:true}).fill('birch_log');
    await click('birch_log');
    await click('Use block');
    await click('Use block');
    await tab.getByText('minecraft:birch_log',{exact:true}).first().waitFor();

    // Each kind of option opens its own list in Settings.
    const open = async (path,...steps) => {
      await file(path);
      await click('Settings');
      await setting('');
      const up = tab.getByRole('button',{name:'Up one level',exact:true});
      while (await up.count()) { await press(up); await settled(); }
      for (const step of steps) await click('Edit '+step);
    };
    const kinds = [
      ['an enum',['image-maps/coast.json','type'],
        ['GRAYSCALE_HEIGHT','RGB_HEIGHT','COLOR_MAP','BINARY_MASK','GRAYSCALE_MASK','ALPHA_MASK'],'COLOR_MAP'],
      ['suggestions',['dimensions/coast.json','hydrology','tiers','#1','name'],
        ['stream','river','major','major_river'],'river','brook'],
      ['names of the same file',['dimensions/coast.json','hydrology','tiers','#1','fluid'],['water','lava'],'lava'],
      ['resources',['regions/first.json','landBiomes','#1'],['dunes'],'dunes'],
      ['a registry with prefixes',['dimensions/coast.json','importedFeatures','disabled','#1'],
        ['minecraft:ore_coal_lower'],'minecraft:ore_coal_lower','minecraft:ore_c'],
      ['tags',['biomes/dunes.json','customDerivitives','#1','tags','#1'],
        ['minecraft:is_forest'],'minecraft:is_forest','mod:is_dune'],
      ['a provider without a server',['dimensions/coast.json','terrainTransform','id'],[],null,'mod:lower'],
      ['noise styles',['dimensions/coast.json','regionStyle','style'],['STATIC','PERLIN'],'PERLIN'],
    ];
    for (const [kind,[path,...steps],expected,pick,typed] of kinds) {
      await open(path,...steps);
      await search.waitFor();
      const opener = 'Edit '+steps.at(-1);
      if (typed) {
        await search.fill(typed);
        await click('Use '+typed);
        await returns(opener);
        await button(opener).getByText(typed,{exact:true}).waitFor();
        if (!pick) continue;
        await click(opener);
        await search.waitFor();
      }
      for (const value of expected) {
        await search.fill(value);
        assert.equal(await active(),value,`${kind} lists ${value}`);
      }
      if (!typed) {
        await search.fill('nothing-like-it');
        await status('No matching choices.');
        assert.equal(await button('Use nothing-like-it').count(),0,`${kind} takes no other value`);
      }
      await search.fill(pick);
      await press(row(pick));
      await returns(opener);
      await button(opener).getByText(pick,{exact:true}).waitFor();
    }
    // A color, as a value and as the key of a map.
    await open('biomes/dunes.json','color');
    await tab.getByLabel('Hex color',{exact:true}).fill('#112233');
    await click('Use color');
    await button('Edit color').getByText('#112233',{exact:true}).waitFor();
    await open('image-maps/coast.json','colors');
    await button('Edit #aabbcc').getByText('dunes',{exact:true}).waitFor();

    // A block state is a name of the block and then one of its values.
    await file('biomes/dunes.json');
    await click('Settings');
    await setting('');
    await click('layers');
    await click('#1');
    await click('palette');
    await click('#1');
    await click('Edit block');
    await tab.getByLabel('Find a block',{exact:true}).fill('oak_stairs');
    await click('oak_stairs');
    await click('Set state');
    await press(row('facing'));
    await press(row('west'));
    await tab.getByText('minecraft:oak_stairs[facing=west]',{exact:true}).first().waitFor();
    await click('Use block');

    // A value of the wrong type is marked, and picking a value replaces it.
    for (const [name,value] of [['caveMode','REPLACE'],['derivative','minecraft:desert']]) {
      await open('biomes/odd.json');
      await setting(name);
      await button('Edit '+name).getByText('Unknown',{exact:true}).waitFor();
      await click('Edit '+name);
      await search.fill(value);
      await press(row(value));
      await returns('Edit '+name);
      await button('Edit '+name).getByText(value,{exact:true}).waitFor();
    }
    await open('biomes/odd.json','color');
    await tab.getByLabel('Hex color',{exact:true}).fill('#112233');
    await click('Use color');
    await button('Edit color').getByText('#112233',{exact:true}).waitFor();

    // A block without a name opens on the default one.
    await file('blocks/blank.json');
    await click('Design');
    await click('Edit block and states');
    await click('Use block');
    await tab.getByText('minecraft:grass_block',{exact:true}).first().waitFor();

    // An unlisted value takes a row of its own and hides none of the others.
    await file('blocks/beam.json');
    await click('Design');
    await click('Choose State axis');
    assert.deepEqual(await shown(),['w','Default','x','y','z']);
    for (const value of await shown()) assert.ok(await seen(value));
    await key('Escape');
    await returns('Choose State axis');

    // Without a list for the block, no state is called unknown.
    await file('blocks/crank.json');
    await click('Design');
    await button('Choose State turn').getByText('left',{exact:true}).waitFor();
    assert.equal(await button('Choose State turn').getByText('Unknown',{exact:true}).count(),0);

    // A picker over a dialog gives way to it, on Escape as well.
    await file('regions/first.json');
    await click('Design');
    await click('Create spawn group');
    await click('Choose Creature');
    await search.waitFor();
    await key('Escape');
    await returns('Choose Creature');
    await click('Choose Creature');
    await search.fill('cave_sp');
    await key('Enter');
    await returns('Choose Creature');
    await button('Choose Creature').getByText('minecraft:cave_spider',{exact:true}).waitFor();
    await click('Cancel');

    // The biome planner keeps its preview next to the choices.
    await click('Create biome');
    await click('Choose Climate');
    await search.waitFor();
    await shot('planner');
    await key('Escape');
    await returns('Choose Climate');
    await click('Choose Minecraft biome');
    await search.fill('old growth birch');
    await key('Enter');
    await returns('Choose Minecraft biome');
    await button('Choose Minecraft biome').getByText('minecraft:old_growth_birch_forest',{exact:true}).waitFor();
    await key('Escape');
    assert.equal(await button('Choose Climate').count(),0);

    assert.deepEqual(errors,[]);
  } catch (error) {
    await tab.screenshot({path:`build/options-${name}-failed.png`});
    console.error(name,errors,(await tab.locator('body').innerText()).slice(-700));
    throw error;
  } finally { await context.close(); }
}

(async () => {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  try {
    for (const name of Object.keys(screens)) await check(browser,name);
    console.log('Verified pickers by keyboard, pointer and touch at 1440 and 390 px.');
  } finally { await browser.close(); }
})().catch(error => {console.error(error);process.exitCode=1;});
