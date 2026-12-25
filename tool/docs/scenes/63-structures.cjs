// Houses, villages and other structures that follow rules.
const name = (s, text) => s.click(app => app.getByRole('button', {name: text, exact: true}).last());
const option = (s, text) => s.click(app => app.getByRole('option', {name: text}).first());
const input = label => app => app.locator(`input[aria-label="${label}"]`).first();
const canvas = app => app.locator('canvas').first();
const settings = {x: 894, y: 116, width: 386, height: 584};
/** Opens a new project in Pack, off camera. */
const project = async s => { await s.create('Rolling hills', 'Amber Hills'); await name(s, 'Pack'); await s.quiet(); };
/** Creates a file from a template of New resource. */
const make = async (s, kind, template, key, create) => {
  await s.click('New resource'); await name(s, kind); await name(s, 'New template'); await s.wait(.4);
  if (kind === 'procedural') await option(s, template); else await s.click(app => app.getByRole('button', {name: new RegExp('^' + template)}).last());
  await s.wait(.3);
  await s.type(app => app.getByLabel('Resource key', {exact: true}).last(), key, {pace: .03});
  await name(s, create);
  await s.quiet(); await s.wait(.6);
};
const house = async s => { await make(s, 'procedural', 'Cottage', 'homes/cottage', 'Create procedural object'); await name(s, 'Design'); await s.quiet(); };
const layout = (s, template, key) => make(s, 'structures', template, key, 'Create structure');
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
    await s.say('The plus in Pack makes a new file.');
    await s.click('New resource');
    await s.say('A house is a procedural object. Start from a template.');
    await name(s, 'procedural');
    await name(s, 'New template');
    await s.wait(.4);
    await option(s, 'Cottage');
    await s.type(app => app.getByLabel('Resource key', {exact: true}).last(), 'homes/cottage');
    await name(s, 'Create procedural object');
    await s.quiet();
    await s.say('Design shows the house. One recipe makes eight of them.');
    await name(s, 'Design');
    await s.quiet();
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
    await s.drag(canvas, 120, 15, {button: 'right', seconds: 1.5});
    await s.wait(1);
  },
  'structures/rooms': async s => {
    await project(s); await house(s);
    const rooms = app => app.getByRole('button', {name: /^Open Rooms$/}).first();
    await lift(s, rooms);
    await s.click(rooms);
    await s.click(app => app.getByRole('button', {name: /^Open Rooms 1$/}).first());
    await lift(s, app => app.getByRole('button', {name: /^Close Rooms 1$/}).first(), 170);
    await s.still('structures/room', [], {crop: settings, pad: 0});
    const furniture = app => app.getByRole('button', {name: /^Open Rooms 1 furniture$/}).first();
    await lift(s, furniture, 170);
    await s.click(furniture);
    await s.click(app => app.getByRole('button', {name: /^Open Rooms 1 furniture 1$/}).first());
    await s.click(app => app.getByRole('button', {name: /^Open Rooms 1 furniture 1 blocks$/}).first());
    await lift(s, app => app.getByRole('button', {name: /^Close Rooms 1 furniture 1$/}).first(), 170);
    await s.still('structures/furniture', [], {crop: settings, pad: 0});
  },
  'structures/kinds': async s => {
    await project(s);
    await s.click('New resource'); await name(s, 'structures'); await s.wait(.4);
    await s.still('structures/kinds', [], {crop: {x: 300, y: 32, width: 680, height: 460}, pad: 0});
  },
  'structures/town': async s => {
    await project(s);
    await s.roll();
    await s.say('A village is a structure. Hamlet is one of the templates.');
    await s.click('New resource');
    await name(s, 'structures');
    await name(s, 'New template');
    await s.wait(.3);
    await s.click(app => app.getByRole('button', {name: /^Hamlet/}).last());
    await s.type(app => app.getByLabel('Resource key', {exact: true}).last(), 'homes/hamlet');
    await s.say('Studio writes the village and the recipes of its buildings.');
    await name(s, 'Create structure');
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
    await option(s, /barn/);
    await s.quiet();
    await s.say('Max limits it to two in each village.');
    await s.type(input('Buildings 3 max'), '2', {enter: true});
    await s.quiet();
    await s.say('A click on a picture opens the building.');
    await s.click('Open procedural/homes/hamlet/cottage');
    await s.quiet();
    await s.wait(1.5);
  },
  'structures/designs': async s => {
    await project(s);
    for (const [template, key] of [['Hamlet', 'town'], ['Border fort', 'compound'], ['Stone circle', 'site'], ['Crypt', 'dungeon']]) {
      await layout(s, template, 'own/' + key);
      await s.wait(1); await s.quiet();
      await s.still('structures/' + key, [], {crop: {x: 270, y: 116, width: 1010, height: 584}, pad: 0});
    }
  },
  'structures/place': async s => {
    await project(s); await layout(s, 'Hamlet', 'homes/hamlet');
    await s.roll();
    await s.say('The Placement tab puts the village into the world.');
    await name(s, 'Placement');
    await s.quiet();
    await s.click('Add placement');
    await s.say('Choose the region that gets it.');
    await s.wait(.4);
    await option(s, /starter/);
    await s.quiet();
    await s.say('Each dot is a place for a village. A smaller spacing gives more of them.');
    await s.type(input('regions/starter.json 1 spacing'), '16', {enter: true});
    await s.quiet();
    await s.wait(2);
  },
};
