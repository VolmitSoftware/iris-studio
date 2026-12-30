// Houses, villages and other structures that follow rules.
const fs = require('node:fs'), {tmpdir} = require('node:os'), {join} = require('node:path'), {gunzipSync, gzipSync} = require('node:zlib');
const name = (s, text) => s.click(app => app.getByRole('button', {name: text, exact: true}).last());
const option = (s, text) => s.click(app => app.getByRole('option', {name: text}).first());
const input = label => app => app.locator(`input[aria-label="${label}"]`).first();
const canvas = app => app.locator('canvas').first();
const title = app => app.getByLabel('Name', {exact: true}).last();
/** Takes a picture of the settings from one control down to another, without the pointer on them. */
const settings = async (s, file, from, to) => {
  await s.page.mouse.move(1000, 40);
  const top = (await s.area(from)).y - 5;
  await s.still(file, [], {crop: {x: 896, y: top, width: 384, height: (await s.area(to)).y - 8 - top}, pad: 0});
};
/** Takes a picture of a part of a window that is taller than the film. */
const tall = async (s, file, clip) => {
  await s.page.mouse.move(700, 1000); await s.wait(.6);
  await s.page.evaluate(() => { film.clear(); film.plain(true); });
  const shot = await s.page.screenshot({clip, type: 'png'}), path = join(s.out, file + '.webp');
  fs.mkdirSync(join(path, '..'), {recursive: true});
  await require('sharp')(shot).webp({quality: 88, effort: 6}).toFile(path);
  await s.page.evaluate(() => film.plain(false));
  s.stills.push({name: file, labels: []});
};
/** Opens a new project in Pack, off camera. */
const project = async s => { await s.create('Rolling hills', 'Amber Hills'); await name(s, 'Pack'); await s.quiet(); };
/** Chooses what a new file starts with. */
const start = async (s, template) => { await s.click('Choose start'); await s.wait(.4); await option(s, template); await s.wait(.3); };
/** Creates a file from a template of New. */
const make = async (s, kind, template, text) => {
  await name(s, 'New'); await name(s, kind); await s.wait(.3);
  await s.type(title, text, {pace: .03});
  await start(s, template);
  await name(s, 'Create');
  await s.quiet(); await s.wait(.6);
};
/** Brings a control to the upper part of the settings on the right. */
const lift = async (s, target, y = 210) => {
  for (let i = 0; i < 24; i++) {
    const away = (await s.area(target)).y - y;
    if (Math.abs(away) < 24) break;
    const before = (await s.area(target)).y;
    await s.page.mouse.move(1000, 420);
    await s.page.mouse.wheel(0, Math.max(-320, Math.min(320, away)));
    await s.wait(.12);
    if ((await s.area(target)).y === before) break;
  }
  await s.wait(.3);
};
/** Opens a piece of the vaults that a template brought, off camera. */
const piece = async (s, text) => {
  await project(s); await make(s, 'Structure', /^Sunken vaults/, 'My vaults');
  if (await s.has('Back to Pack')) await s.click('Back to Pack');
  await name(s, 'Building parts');
  await s.type(app => app.locator('input[placeholder^="Search "]').first(), text);
  await s.click('Open ' + text); await s.click('Design');
  await s.quiet(); await s.wait(1);
};

module.exports = {
  'structures/house': async s => {
    await project(s);
    await s.roll();
    await s.say('The plus in Pack makes something new.');
    await name(s, 'New');
    await s.say('A house is a recipe. Start with the cottage.');
    await name(s, 'Recipe');
    await s.type(title, 'Hill cottage');
    await start(s, /^Cottage/);
    await name(s, 'Create');
    await s.quiet();
    await s.say('One recipe makes eight houses.');
    await s.click('Variant 1'); await s.wait(.8);
    await s.click('Variant 2'); await s.wait(.8);
    await s.say('Make all of them taller.');
    await s.click('Value of Storeys');
    await s.type('Minimum value', '2');
    await s.type('Maximum value', '3');
    await s.click('Apply Storeys');
    await s.quiet();
    await s.click('Variant 0');
    await s.say('Themes are sets of materials. Give the oak theme another roof.');
    await name(s, 'Themes');
    await s.click('Open oak materials');
    await s.click('Open oak materials 6');
    await s.click('Choose oak materials 6 block');
    await s.type('Find a block', 'deepslate_tiles', {pace: .05});
    await s.wait(.6);
    await s.click(app => app.getByRole('button', {name: 'deepslate_tiles', exact: true}).first());
    await s.wait(.3);
    await s.click('Use block');
    await s.quiet();
    await s.drag(canvas, 130, 12, {button: 'right', x: .12, y: .8, seconds: 1.8});
    await s.wait(1.5);
  },
  'structures/route': async s => {
    await project(s); await make(s,'Dungeon',/^Crypt/,'Lower chambers');
    await s.roll(); await s.say('Design route gives the crypt an entrance, a guard room and a vault.');
    await s.click('Design route'); await s.wait(.6);
    await s.say('Grow a library from the guard room.');
    await s.click('Grow from guard'); await s.type('Room name','library'); await s.click('Add room');
    await s.say('The blue path runs from the entrance to the vault. The library is a side room.');
    await s.click('Room graph'); await s.wait(1);
    await s.click('Select room vault');
    await s.say('Connect the vault to the library. Iris has to fit every room.');
    await s.click('Connect room'); await option(s,/^library/i); await s.wait(1.1);
    await s.say('Give the deeper rooms a larger share of the spawners.');
    await s.click('Encounters'); await s.wait(.8); await s.click('Add spawners'); await s.wait(.6);
    await s.say('Show dungeon returns to the preview. The spawners are in the room furniture.');
    await s.click('Show dungeon'); await s.wait(1.2);
  },
  'structures/lean': async s => {
    await project(s); await make(s, 'Recipe', /^Crooked house/, 'Hill house');
    await s.roll();
    await s.say('Open Params to change the whole house.');
    await name(s, 'Params');
    await s.say('Keep the same variant. Change how far the walls lean.');
    for (const setting of ['Straight', 'Slight', 'Crooked']) {
      await name(s, setting); await s.quiet(); await s.wait(.65);
    }
    await s.say('Mixed lets each variant choose its lean. The roof has its own bend.');
    await name(s, 'Mixed'); await s.click('Variant 1'); await s.wait(.8);
    await s.click('Variant 2'); await s.wait(.8);
    await s.say('Weighted favors a slight lean. The two sliders leave the rest for it.');
    await name(s, 'Weighted'); await s.wait(.8);
    await (await s.find('Straight share')).fill('40'); await s.quiet();
    await (await s.find('Crooked share')).fill('10'); await s.quiet(); await s.wait(.8);
    await s.say('Keep the walls and change the roof. Level removes both bend and tilt.');
    for (const choice of ['Level', 'Bent', 'Vary roof']) {
      await name(s, choice); await s.quiet(); await s.wait(.6);
    }
    await s.say('Reroll the roof or decor without changing the house seed.');
    await lift(s, 'Reroll roof', 505);
    await name(s, 'Reroll roof'); await s.quiet(); await name(s, 'Reroll decor'); await s.quiet();
    await s.say('Give the furniture the far wall and fill the rooms.');
    await name(s, 'Far wall'); await name(s, 'Full');
    await s.say('On desktop, generate the variants and lower Object layer to look inside.');
    await s.wait(1.5);
  },
  'structures/manor': async s => {
    await project(s); await make(s, 'Recipe', /^Branching manor/, 'Gable court');
    await name(s, 'Params'); await s.quiet();
    await (await s.find('Age')).fill('0'); await s.quiet();
    await s.roll();
    await s.say('Start with the main house. Keep the same variant as it grows.');
    await s.wait(1);
    await s.say('At twenty percent the side wings start to grow.');
    for (const age of [.12,.2,.29,.45]) {
      await (await s.find('Age')).fill(String(age)); await s.quiet(); await s.wait(.6);
    }
    await s.say('After halfway, the manor starts to decay.');
    for (const age of [.54,.61,.7,.75]) {
      await (await s.find('Age')).fill(String(age)); await s.quiet(); await s.wait(.6);
    }
    await s.say('The upper floors break apart and fall.');
    for (const age of [.82,.89,.98]) {
      await (await s.find('Age')).fill(String(age)); await s.quiet(); await s.wait(.6);
    }
    await s.say('Move back to inspect the building before it fell.');
    await (await s.find('Age')).fill('.45'); await s.quiet(); await s.wait(1);
  },
  'structures/disassembly': async s => {
    await project(s); await name(s, 'New'); await name(s, 'Recipe');
    await s.type(title, 'Open house'); await s.click('Choose start');
    await s.wheel('Crooked house', 290); await option(s, /^Disassembling house/);
    await name(s, 'Create'); await s.quiet();
    await name(s,'Params'); await (await s.find('Floor gap')).fill('0'); await s.quiet();
    await s.roll(); await s.say('Floor gap pulls the storeys apart in five-block sections.');
    for (const gap of [1,2,3,5,7]) {
      await (await s.find('Floor gap')).fill(String(gap)); await s.quiet(); await s.wait(.65);
    }
    await s.say('Return to zero to put them back together.');
    await (await s.find('Floor gap')).fill('0'); await s.quiet(); await s.wait(1);
  },
  'structures/domed-tower': async s => {
    await project(s); await make(s, 'Recipe', /^Domed tower/, 'Sandstone tower');
    await name(s, 'Params'); await s.quiet();
    await s.page.mouse.move(720, 40);
    await s.still('structures/domed-tower', [], {crop: {x: 480, y: 116, width: 800, height: 524}, pad: 0});
  },
  'structures/rooms': async s => {
    await project(s); await make(s, 'Recipe', /^Cottage/, 'Hill cottage');
    const rooms = app => app.getByRole('button', {name: /^Open Rooms$/}).first();
    await lift(s, rooms);
    await s.click(rooms);
    await s.click(app => app.getByRole('button', {name: /^Open Rooms 1$/}).first());
    await lift(s, app => app.getByRole('button', {name: /^Close Rooms 1$/}).first(), 170);
    await settings(s, 'structures/room', app => app.getByRole('button', {name: /^Close Rooms$/}).first(), app => app.getByText('Part', {exact: true}).last());
    const furniture = app => app.getByRole('button', {name: /^Open Rooms 1 furniture$/}).first();
    await lift(s, furniture, 170);
    await s.click(furniture);
    await s.click(app => app.getByRole('button', {name: /^Open Rooms 1 furniture 1$/}).first());
    await s.click(app => app.getByRole('button', {name: /^Open Rooms 1 furniture 1 blocks$/}).first());
    await lift(s, app => app.getByRole('button', {name: /^Close Rooms 1 furniture 1$/}).first(), 170);
    await settings(s, 'structures/furniture', app => app.getByRole('button', {name: /^Close Rooms 1 furniture$/}).first(), app => app.getByRole('button', {name: /^Open Rooms 2$/}).first());
  },
  'structures/kinds': async s => {
    await project(s);
    await name(s, 'New'); await s.wait(.6);
    await s.still('structures/kinds', [], {crop: {x: 300, y: 32, width: 680, height: 490}, pad: 0});
  },
  'structures/town': async s => {
    await project(s);
    await s.roll();
    await s.say('A village is a town. Start with the hamlet.');
    await name(s, 'New');
    await name(s, 'Town');
    await s.type(title, 'Hamlet');
    await start(s, /^Hamlet/);
    await s.say('Studio makes the village and the recipes of its buildings.');
    await name(s, 'Create');
    await s.quiet();
    await s.say('Set how many buildings each village has.');
    await s.click('Value of Count');
    await s.type('Minimum value', '12');
    await s.type('Maximum value', '16');
    await s.click('Apply Count');
    await s.quiet();
    await s.say('Add a barn to the buildings.');
    await s.click('Open Buildings');
    await s.click('Add to Buildings');
    await s.quiet();
    await s.click('Open Buildings 3 place');
    await s.click('Choose Buildings 3 place 1');
    await s.type('Search choices', 'barn');
    await s.wait(.4);
    await option(s, /barn/i);
    await s.quiet();
    await s.say('Max limits it to two in each village.');
    await s.type(input('Buildings 3 max'), '2', {enter: true});
    await s.quiet();
    await s.say('A click on a picture opens the building.');
    await s.click(app => app.getByRole('button', {name: /^Open .*cottage/i}).first());
    await s.quiet();
    await s.wait(1.5);
  },
  'structures/designs': async s => {
    await project(s);
    for (const [kind, template, file] of [['Town', 'Hamlet', 'town'], ['Castle', 'Border fort', 'compound'], ['Structure', 'Stone circle', 'site'], ['Dungeon', 'Crypt', 'dungeon'], ['Structure', 'Sunken vaults', 'assembly']]) {
      await make(s, kind, new RegExp('^' + template), 'Old ' + template.toLowerCase());
      await s.page.mouse.move(700, 40); await s.wait(1); await s.quiet();
      await s.still('structures/' + file, [], {crop: {x: 270, y: 116, width: 1010, height: 584}, pad: 0});
      if (await s.has('Back to Pack')) await s.click('Back to Pack');
    }
  },
  'structures/ground': async s => {
    await project(s);
    await name(s, 'New'); await name(s, 'Structure'); await s.wait(.3);
    await s.type(title, 'Stone hand', {pace: .03});
    await name(s, 'Create'); await s.quiet(); await s.wait(.6);
    await s.click('Choose Ground'); await s.wait(.6);
    await s.page.mouse.move(1000, 760);
    await s.still('structures/ground-choices', [], {crop: {x: 300, y: 182, width: 680, height: 364}, pad: 0});
    await option(s, 'FOLLOW'); await s.quiet();
    // The whole form is taller than the window of a film.
    await s.page.setViewportSize({width: 1280, height: 1040});
    for (const ground of ['FOLLOW', 'KEEP']) {
      if (ground === 'KEEP') { await s.click('Choose Ground'); await s.wait(.4); await option(s, ground); await s.quiet(); }
      await tall(s, 'structures/ground-' + ground.toLowerCase(), {x: 934, y: 193, width: 346, height: 730});
    }
  },
  'structures/doors': async s => {
    await piece(s, 'Cross');
    // Only a door in a roof or a floor has every setting.
    await s.click('Add door'); await s.click('Up'); await s.quiet();
    await s.page.mouse.move(700, 40); await s.wait(.6);
    const span = (a, b, pad = 0) => ({x: a.x - pad, y: a.y - pad, width: b.x + b.width - a.x + 2 * pad, height: b.y + b.height - a.y + 2 * pad});
    const row = async (first, last) => span(await s.area(first), await s.area(last));
    const fields = async (first, last) => span(await s.area(input('Door 5 ' + first)), await s.area(input('Door 5 ' + last)), 4);
    const option = async name => span(await s.box(s.app.getByRole('switch', {name, exact: true})), await s.box(s.app.getByText(name, {exact: true})));
    await s.still('structures/doors', [
      ['Doors', 'Show or hide', 'below'], ['Add door', 'Add', 'below'], [{x: 720, y: 482, width: 98, height: 144}, 'A door', 'right'], [await row('Door 1', 'Door 5'), 'The list', 'left'],
      [await row('North', 'Down'), 'Its side', 'left'], [await fields('x', 'z'), 'Its place', 'left'], [await fields('width', 'kind'), 'Its size and kind', 'left'],
      [await row('Own kind', 'Add kind'), 'What may join', 'left'], [await option('Turns freely'), 'Turning', 'left'], [await option('Cuts an opening'), 'Its blocks', 'left'],
    ], {crop: {x: 270, y: 76, width: 1010, height: 624}, pad: 0});
  },
  'structures/doors-set': async s => {
    await piece(s, 'Hall');
    await s.click('Door 1'); await s.click('Delete door'); await s.quiet(); await s.wait(.8);
    await s.roll();
    await s.say('This hall has a doorway in front, and Iris does not know it yet.');
    await s.click('Add door');
    await s.say('Click the opening. Studio measures it.');
    await s.click({x: 476, y: 512, width: 20, height: 20});
    await s.quiet(); await s.wait(.8);
    await s.say('The glass shows the door, and the carpet the way out.');
    await s.wait(.8);
    await s.say('Doors of the same size and kind join.');
    await s.mark(input('Door 2 kind'), 'Kind', {side: 'below'});
    await s.wait(1.4);
  },
  'structures/markers-set': async s => {
    await piece(s, 'Hall');
    await s.roll();
    await s.say('The dead are to guard this hall. Drag Y down until you see the floor.');
    await s.drag('Object layer', 0, 300, {y: .02});
    await s.quiet(); await s.wait(.6);
    await s.click('Add marker');
    await s.say('Click the block they stand on.');
    await s.click({x: 577, y: 457, width: 20, height: 20});
    await s.wait(.6);
    await s.say('The marker says which creatures come.');
    await s.type('Choose marker', 'undead');
    await s.click(app => app.getByRole('option', {name: 'Undead', exact: true}).first());
    await s.quiet(); await s.wait(.8);
    await s.say('The block turns to glass. The next marker starts with the same choice.');
    await s.click('Add marker');
    await s.click({x: 640, y: 417, width: 20, height: 20});
    await s.quiet(); await s.wait(2);
  },
  'structures/pieces': async s => {
    await project(s); await make(s, 'Structure', /^Sunken vaults/, 'My vaults');
    if (await s.has('Back to Pack')) await s.click('Back to Pack');
    await name(s, 'Building parts'); await s.quiet(); await s.wait(.6);
    const home = fs.mkdtempSync(join(tmpdir(), 'pieces-')), path = join(home, 'hall.schem');
    await s.roll();
    await s.say('The template brought its pieces along. The object grid shows them.');
    await s.click('Object grid');
    await s.click('objects/my-vaults'); await s.quiet(); await s.wait(.8);
    await s.say('Export saves a piece for WorldEdit.');
    await s.click('Select'); await s.click('Select Hall');
    await s.click('Export'); await s.wait(.6);
    const saved = s.page.waitForEvent('download');
    await s.click('Save file');
    await (await saved).saveAs(path);
    // What somebody does with it in the game. Both names have the same length in the file.
    const blocks = gunzipSync(fs.readFileSync(path)).toString('latin1').replaceAll('minecraft:deepslate_bricks', 'minecraft:smooth_sandstone');
    fs.writeFileSync(path, gzipSync(Buffer.from(blocks, 'latin1')));
    await s.say('Change it in Minecraft, then import the file under the same name.');
    await s.click('Done');
    await s.choose('Import', path); await s.quiet(); await s.wait(.6);
    await s.click('Replace'); await s.wait(.4);
    await s.click('Import 1 object'); await s.quiet(); await s.wait(.8);
    await s.say('The hall has other walls, and its doors still fit.');
    await s.wait(1.4);
    await s.click('Switch to Structure My vaults'); await s.quiet(); await s.wait(1);
    await s.say('Every hall in the vaults follows.');
    await s.wait(1.6);
    fs.rmSync(home, {recursive: true, force: true});
  },
  'structures/view': async s => {
    await project(s); await make(s, 'Town', /^Hamlet/, 'Old hamlet');
    await name(s, 'Views'); await name(s, 'Structures');
    await s.quiet();
    const row = app => app.getByRole('button', {name: 'Old hamlet', exact: true}).first();
    await s.type('Search structures', 'hamlet', {enter: false}); await s.wait(.6);
    await s.click(row);
    await s.page.mouse.move(700, 700); await s.wait(1); await s.quiet();
    await s.still('structures/view', [
      [row, 'The structures'], ['Placement', 'Building or map'], ['Decay', 'Show it older'],
      [app => app.getByRole('button', {name: /^Open .*cottage/i}).first(), 'One of its buildings'], ['Edit in Pack', 'Change it'],
    ]);
  },
  'structures/placement': async s => {
    await project(s); await make(s, 'Town', /^Hamlet/, 'Old hamlet');
    await name(s, 'Placement');
    await s.click('Add placement'); await s.wait(.4);
    await option(s, /starter/i);
    await s.quiet();
    await s.type(input('Starter 1 spacing'), '16', {enter: true});
    await s.quiet(); await s.wait(1);
    await s.page.mouse.move(700, 700); await s.wait(.5);
    await s.still('structures/placement', [
      ['World seed', 'The world'], [app => app.getByRole('img', {name: /Structure distribution/}), 'Where one may stand'],
      ['View in 3D', 'The land there'], ['Add placement', 'One more place'],
      [input('Starter 1 spacing'), 'How far apart'], ['Remove from Starter', 'Take it away'],
    ]);
  },
  'structures/place': async s => {
    await project(s); await make(s, 'Town', /^Hamlet/, 'Hamlet');
    await s.roll();
    await s.say('The Placement tab puts the village into the world.');
    await name(s, 'Placement');
    await s.quiet();
    await s.click('Add placement');
    await s.say('Choose the region that gets it.');
    await s.wait(.4);
    await option(s, /starter/i);
    await s.quiet();
    await s.say('Each dot is a place for a village. A smaller spacing gives more of them.');
    await s.type(input('Starter 1 spacing'), '16', {enter: true});
    await s.quiet();
    await s.wait(2);
  },
};
