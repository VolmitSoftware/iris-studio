// Offline, against the same file bundle that ships to authors.
const { chromium } = require('playwright');
const { pathToFileURL } = require('node:url');
const { resolve } = require('node:path');
const assert = require('node:assert/strict');
const fs = require('node:fs');

async function check() {
  const browser = await chromium.launch({ executablePath: process.env.BROWSER });
  const page = await browser.newPage({ viewport: { width: 1360, height: 880 }, offline: true });
  page.setDefaultTimeout(4500);
  const errors = [];
  const trace = [];
  const button = name => page.getByRole('button', { name, exact: true }).first();
  const click = async name => {
    trace.push(name);
    await page.getByRole('button',{name, exact:true}).or(page.getByRole('option',{name, exact:true})).last().click();
  };
  const field = name => page.locator('input[name="' + name + '"]').first();
  const fill = (name, value) => page.getByLabel(name,{exact:true}).first().fill(value);
  const enter = async (name, value) => {
    await field(name).fill(value);
    await field(name).press('Enter');
  };
  const file = async path => {
    await field('Search pack').fill(path);
    await click(path);
  };
  const find = query => field('Find a setting').fill(query);
  const shot = async name => {
    if (process.env.IRIS_CAPTURES) await page.screenshot({path:'build/property-' + name + '.png'});
  };
  fs.mkdirSync('build', {recursive:true});
  page.on('pageerror', e => errors.push(e.message));
  try {
    await page.goto(pathToFileURL(resolve('web/build/index.html')).href);
    await click('Create dimension');
    await fill('Dimension name','Hill Country');
    await click('Review');
    await click('Create project');
    await click('Pack');
    await file('dimensions/hill-country.json');
    await click('Search nested');
    await field('Search keys, paths and values').fill('hydrology climate enabled');
    await shot('nested');
    await click('Add path hydrology › climate › enabled');
    await page.locator('label',{has:page.getByRole('switch',{name:'enabled',exact:true})}).getByText('True').click();
    await click('Root');
    // The switch keeps the focus. The history has to work from there.
    await find('requireAllContent');
    await click('Add requireAllContent');
    const all = checked => page.getByRole('switch',{name:'requireAllContent',exact:true,checked}).waitFor();
    await page.locator('label',{has:page.getByRole('switch',{name:'requireAllContent',exact:true})}).getByText('True').click();
    await all(true);
    await page.keyboard.press('Control+z');
    await all(false);
    await page.keyboard.press('Control+y');
    await all(true);
    await click('Undo');
    await click('Undo');
    await find('regions');
    await click('Edit regions');
    await click('Format #1');
    await click('Weighted entry');
    if (await button('Add weight').count()) await click('Add weight');
    await enter('weight','5');
    await click('Up one level');
    await click('Add item');
    await click('Reference');
    await click('Create region');
    await fill('Resource key','coast');
    await click('Create region');
    await click('Open regions/coast.json');
    await find('color');
    await click('Add color');
    await fill('Hex color','#0D84AE');
    await shot('color');
    await click('Use color');
    await find('landBiomes');
    await click('landBiomes');
    await click('Add item');
    await click('Weighted entry');
    await click('Edit biome');
    await click('Create biome');
    await fill('Resource key','coastal/hill');
    await click('Create biome');
    if (await button('Add weight').count()) await click('Add weight');
    await enter('weight','3');
    await click('Open biomes/coastal/hill.json');
    await click('Manage resource');
    await fill('New key','coastal/cliff');
    await click('Rename');
    await click('References');
    await shot('references');
    await click('Settings');
    await click('layers');
    await click('Format #1');
    await click('Snippet');
    await click('Create biome palette');
    await fill('Resource key','custom');
    await click('Create biome palette');
    await click('Inline copy');
    await click('palette');
    await click('Edit #1');
    await page.getByText('minecraft:grass_block', {exact:true}).first().waitFor();
    await click('Undo');
    await click('layers');
    await click('Open snippet/biome-palette/custom.json');
    await shot('snippet');
    await file('dimensions/hill-country.json');
    await click('Add property');
    await field('Search choices').fill('customRules');
    await click('Use customRules');
    await click('array');
    await click('Add item');
    await click('Object');
    await click('Add property');
    await fill('Property name','point');
    await click('Add property');
    await click('number');
    await enter('point','5.75');
    await click('Up one level');
    await click('Duplicate #1');
    await click('Edit #2');
    await enter('point','-2');
    await click('Up one level');
    await click('Move #2 up');
    await click('Root');
    await find('fluidHeight');
    await click('Add fluidHeight');
    await enter('fluidHeight','-1');
    await page.getByText('Minimum 0',{exact:true}).first().waitFor();
    await shot('error');
    await click('Reset');
    await field('fluidHeight').fill('77');
    await field('Find a setting').click();
    await click('History');
    await shot('history');
    await click('Export dimension');
    const archive = page.waitForEvent('download');
    await click('Save ZIP');
    await (await archive).saveAs('build/properties.zip');
    await page.reload();
    await page.getByText('hill-country', {exact:true}).first().click();
    await click('Pack');
    await file('dimensions/hill-country.json');
    await find('fluidHeight');
    assert.equal(await field('fluidHeight').inputValue(), '77');
    const top = async name => (await field(name).boundingBox()).y;
    const filterTop = await top('Search pack');
    await field('Search pack').fill('no such file');
    await page.getByText('No files match this path.', {exact:true}).waitFor();
    assert.equal(await top('Search pack'), filterTop, 'a filter without a match keeps its place');
    await field('Search pack').fill('');
    // On a narrow page the field has a line of 32 px and sits in its middle.
    await page.setViewportSize({width:760, height:880});
    await find('name');
    await page.waitForFunction(() =>
      document.querySelector('input[name="name"]')?.getBoundingClientRect().x < 300);
    const [middle, line] = await field('name').evaluate(input => {
      const row = [...document.querySelectorAll('div')].filter(e => e.contains(input) &&
        Math.round(e.getBoundingClientRect().height) === 68).at(-1).getBoundingClientRect();
      const box = input.getBoundingClientRect();
      return [box.y + box.height / 2, row.bottom - 16];
    });
    await shot('narrow');
    assert(Math.abs(middle - line) < 1, `field ${middle}, line ${line}`);
    assert.deepEqual(errors, []);
    console.log('Nested search, optional settings, references, weights, renames, colors, snippets and custom JSON passed.');
  } catch (e) {
    console.log('Last actions', trace.slice(-7), errors);
    await page.screenshot({path:'build/property-failed.png'});
    console.log(await page.evaluate(()=>document.body.innerText.slice(-850)));
    throw e;
  } finally {
    await browser.close();
  }
}
check().catch(e=>{ console.error(e); process.exitCode=1; });
