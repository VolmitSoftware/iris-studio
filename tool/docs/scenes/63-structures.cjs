// Houses, villages and other structures that follow rules.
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
    for (const [kind, template, file] of [['Town', 'Hamlet', 'town'], ['Castle', 'Border fort', 'compound'], ['Structure', 'Stone circle', 'site'], ['Dungeon', 'Crypt', 'dungeon']]) {
      await make(s, kind, new RegExp('^' + template), 'Old ' + template.toLowerCase());
      await s.page.mouse.move(700, 40); await s.wait(1); await s.quiet();
      await s.still('structures/' + file, [], {crop: {x: 270, y: 116, width: 1010, height: 584}, pad: 0});
      if (await s.has('Back to Pack')) await s.click('Back to Pack');
    }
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
