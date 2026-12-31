// Wild objects and homes, built click by click. ../wild.cjs has them finished.
const fs = require('node:fs'), {join} = require('node:path');
const apps = require('../apps.cjs');
const {canvas, input, inDialog, option, settle, row, open, view, prepare, frame, portrait, part, amount, start} = require('../kit.cjs');
const {Desk} = require('../desk.cjs');
const {parts, builds, towns} = require('../wild.cjs');
const files = objects => Object.fromEntries(Object.entries(objects).map(([name, object]) => [`procedural/wild/${name}.json`, object]));
const words = name => name[0].toUpperCase() + name.slice(1).replaceAll('-', ' ');
/** Opens an object that has its materials and only some of its parts, with the whole window for it. */
const begin = async (s, name, some, more = {}) => {
  await prepare(s, 'Rolling hills', files({...parts, [name]: {...builds[name], parts: some, ...more}}));
  await open(s, 'Objects', words(name));
  await s.click('Toggle sidebar'); await s.quiet(); await s.wait(.6);
};
/** Types several numbers of the selected part. */
const fill = async (s, values) => { for (const [name, value] of Object.entries(values)) await amount(s, input(name), String(value)); };
/** Adds a part with the button for it. An object without parts shows the kinds by itself. */
const add = async (s, where, shape) => { if (where) await s.click(where); await s.click('Add ' + shape); await s.quiet(); };
/** Duplicates a part from its menu. The copy is selected. */
const copy = async (s, key) => {
  await s.click('Part ' + key, {after: .4});
  await s.click(app => app.getByRole('menuitem', {name: 'Duplicate', exact: true}).first());
  await s.quiet();
};
const choose = async (s, field, value) => { await s.click('Choose ' + field); await s.wait(.3); await option(s, value); await s.quiet(); };
const role = (s, name) => choose(s, 'Role', name);
/** Moves the selected part. */
const offset = async (s, values) => { for (const open of ['Add Offset', 'Open Offset']) if (await s.has(open)) await s.click(open); for (const [axis, value] of Object.entries(values)) await amount(s, input('Offset ' + axis.toLowerCase()), String(value)); };
const range = async (s, field, low, high) => {
  await s.click('Value of ' + field); await s.click('Range');
  await s.type('Minimum value', String(low)); await s.type('Maximum value', String(high));
  await s.click('Apply ' + field); await s.quiet();
};
const turn = (s, by = 150, seconds = 2.2) => s.drag(canvas, by, 14, {button: 'right', seconds});
/** Goes close to the model and turns it. */
const near = async (s, by) => { await s.zoom(canvas); await turn(s, by); };
/** Adds another object of the pack to the selected part. */
const link = async (s, where, name) => {
  await s.click(where); await s.click('Add object'); await s.wait(.3);
  await s.type('Choose object', name); await s.wait(.3); await option(s, name); await s.quiet();
};

/** Starts a town in the desktop app from a template. */
const found = async (s, name, kind, template) => {
  const desk = await Desk.open(s, name, 'map');
  const press = (target, next) => desk.click(desk.area(target), next);
  await s.roll();
  await s.say('In the app, Iris plans the whole place while you edit.');
  await desk.click(desk.row('New ' + kind), 'new');
  await desk.type('Name', words(name), 'name');
  await press('Choose start', 'start');
  await press(template, 'chosen');
  await press('Create', 'made');
  await s.wait(1);
  return {
    desk, press,
    /** Scrolls to a setting and clicks it. */
    set: async (step, target) => { await desk.play(step + '-to', .5); await press(target, step); await s.wait(.5); },
    /** Scrolls to a number and types another one. */
    number: async (step, target, value) => { await desk.play(step + '-to', .5); await desk.type(target, value, step); },
    /** Puts another object into a list. */
    place: async (step, list, object) => {
      await desk.play(step + '-to', .5);
      await press('Open ' + list, step + '-list');
      const closed = [`Open ${list} 1 place`, `Open ${list} 1`].find(name => desk.list.some(item => item[1] === name));
      if (closed) await press(closed, step + '-place');
      await press(`Choose ${list} 1 place 1`, step + '-choose');
      await desk.type('Search choices', object, step + '-found');
      await press(object, step + '-set');
      await s.wait(1);
      await press('Close ' + list, step + '-closed');
    },
    end: async () => {
      await press('Next seed', 'seed-1');
      await s.wait(1);
      await s.move(plan, {x: .5, y: .5});
      await desk.play('near', .7);
      await desk.drag(plan, 240, 0, 'turn', 30, {seconds: 3.4});
      await s.wait(1.6);
      await frame(s, 'wild/' + name, await desk.cut('seed-1', {x: 62, y: 222, width: 816, height: 290}), box);
    },
  };
};
/** The size of the pictures in the table of the page. */
const box = {width: 640, height: 480};
/** Where the app draws a town. */
const plan = {x: 215, y: 232, width: 498, height: 275};

module.exports = {
  'wild/kraken': async s => {
    await begin(s, 'kraken', []);
    await s.roll();
    await s.say('The body is a blob. Make it 20 blocks tall.');
    await add(s, null, 'blob');
    await fill(s, {Radius: 8, Height: 20, Depth: 3});
    await s.say('The arms are a cluster: eight copies in a ring.');
    await add(s, 'Add part', 'cluster');
    await fill(s, {Count: 8, Radius: 8});
    await choose(s, 'Layout', 'RING');
    await s.say('An arm is a stem that grows out of each copy.');
    await part(s, 'parts.1.cluster.part');
    await add(s, 'Add child', 'stem');
    await fill(s, {Length: 34, Radius: 2.2, Pitch: 25});
    await s.click('Value of Taper'); await s.click('Keyframes'); await s.click('Reset points'); await s.click('Apply Taper'); await s.quiet();
    await s.say('Bend curls it down. A range gives each arm its own curl.');
    await range(s, 'Bend', 150, 260);
    await s.say('An eye is a blob of light with a black one in front.');
    await part(s, 'parts.0');
    await add(s, 'Add child', 'blob');
    await role(s, 'eye');
    await s.cut(async () => {
      await offset(s, {X: 6, Y: -11, Z: 6});
      await add(s, 'Add child', 'blob'); await role(s, 'pupil'); await fill(s, {At: 0, Radius: 1.3}); await offset(s, {X: 1, Y: 2, Z: 1});
      await part(s, 'parts.0.children.0');
    });
    await s.say('Duplicate the eye and move the copy to the other side.');
    await copy(s, 'parts.0.children.0');
    await offset(s, {X: -6});
    await s.say('Every variant holds its arms another way.');
    await s.click('Variant 1'); await s.wait(.7); await s.click('Variant 2'); await s.wait(.7);
    await near(s);
    await s.wait(1);
  },
  'wild/held-house': async s => {
    await prepare(s, 'Rolling hills', files(parts));
    await row(s, 'Objects');
    await s.roll();
    await s.say('Start with the template Giant hand.');
    await s.click('New object', {after: .4});
    await s.type(inDialog('Name'), 'Held house');
    await start(s, 'Giant hand');
    await s.click('Create'); await s.quiet();
    await s.click('Toggle sidebar'); await s.quiet();
    await part(s, 'parts.0');
    await s.say('The pose CUPPED holds its palm up.');
    await s.click('Choose pose'); await s.wait(.3);
    await s.type('Search choices', 'CUPPED'); await option(s, 'CUPPED'); await s.quiet();
    await s.say('Make it a giant: about 34 blocks from the wrist to the fingertips.');
    await range(s, 'Size', 32, 36);
    await s.say('A child stands in the palm. Fingertips would put one on every finger.');
    await s.click('Add child'); await s.click('Child');
    await s.click('Add object'); await s.wait(.3);
    await s.type('Choose object', 'Hill cottage'); await s.wait(.3); await option(s, 'Hill cottage'); await s.quiet();
    await s.wait(.8);
    await turn(s, -120);
    await s.say('Any object of the pack fits there. Try the toadstool house.');
    await s.click('Open Place'); await s.click('Choose Place 1');
    await s.type('Search choices', 'Toadstool house'); await s.wait(.4); await option(s, 'Toadstool house'); await s.quiet();
    await s.wait(.8);
    await s.click('Variant 1'); await s.wait(.7); await s.click('Variant 3'); await s.wait(.7);
    await near(s, 120);
    await s.wait(1);
  },
  'wild/sky-island': async s => {
    await begin(s, 'sky-island', []);
    await s.roll();
    await s.say('A field is rock. With a height below 0 it hangs down.');
    await add(s, null, 'field');
    await fill(s, {Radius: 15, Height: -24});
    await s.say('Lift it 34 blocks into the air.');
    await offset(s, {Y: 34});
    await s.say('A flat blob of grass covers the top.');
    await add(s, 'Add part', 'blob');
    await role(s, 'grass');
    await fill(s, {Radius: 14, Height: 1.5, Depth: 1});
    await offset(s, {Y: 34});
    await s.say('Put a cottage and a cherry tree on the grass.');
    await link(s, 'Add child', 'Hill cottage');
    await offset(s, {X: 4, Z: -3});
    await part(s, 'parts.1');
    await link(s, 'Add child', 'Cherry');
    await offset(s, {X: -8, Z: 3});
    await s.say('In Variants, the dice beside Seed gives you another island and another cottage.');
    await s.click('Variants');
    for (let i = 0; i < 3; i++) { await s.click('New seed'); await s.quiet(); await s.wait(.6); }
    await near(s);
    await s.wait(1);
  },
  'wild/corkscrew-tree': async s => {
    const [first] = builds['corkscrew-tree'].parts;
    await begin(s, 'corkscrew-tree', [{...first, stem: {length: 44, radius: 1.3}}]);
    await s.roll();
    await s.say('A straight trunk with a clump of leaves.');
    await part(s, 'parts.0');
    await s.say('Helix radius winds it like a corkscrew.');
    await fill(s, {'Helix radius': 4, 'Helix turns': 2.5});
    await s.say('A second trunk turns the other way around.');
    await add(s, 'Add part', 'stem');
    await role(s, 'bark');
    await fill(s, {Length: 44, Radius: 1.3, 'Helix radius': 4, 'Helix turns': -2.5});
    await turn(s);
    await s.say('Place it in a biome, two in every chunk.');
    await s.click('Place');
    await option(s, 'Rolling hills');
    await s.cut(async () => { await s.wait(1); await settle(s, .5); });
    await s.type('Chance per chunk', '1');
    await s.type('Density per chunk', '2');
    await s.cut(async () => { await s.wait(1); await settle(s, 1); });
    await s.click('Add placement');
    await s.quiet();
    await s.say('Open the 3D world to see the forest.');
    await s.click('Toggle sidebar'); await s.quiet();
    await view(s, '3D world');
    await s.wheel({x: 700, y: 380, width: 80, height: 80}, -500);
    await s.wait(1.6);
  },
  'wild/bird-hut': async s => {
    const [hut, one] = builds['bird-hut'].parts;
    await begin(s, 'bird-hut', [{...hut, offset: undefined}]);
    await s.roll();
    await s.say('A crooked hut. Lift it 18 blocks off the ground.');
    await part(s, 'parts.0');
    await offset(s, {Y: 18});
    await s.say('A leg is two stems. The first leans back to the knee.');
    await add(s, 'Add part', 'stem');
    await role(s, 'leg');
    await fill(s, {Length: 10, Radius: 1.1, Pitch: 62, Azimuth: 180});
    await s.say('The second grows from the knee and leans forward.');
    await add(s, 'Add child', 'stem');
    await fill(s, {Length: 10, Radius: 1.5, Pitch: 62, Azimuth: 0});
    await s.say('Three branches in a fan make the toes.');
    await part(s, 'parts.1');
    await add(s, 'Add child', 'branches');
    await fill(s, {Count: 3, Pitch: 0});
    await choose(s, 'Azimuth', 'FAN');
    await s.click('Open Along');
    await fill(s, {'Along from': 0, 'Along to': 0});
    await s.say('Duplicate the leg and set the two apart.');
    await part(s, 'parts.1');
    await offset(s, {X: -4, Y: 1});
    await copy(s, 'parts.1');
    await offset(s, {X: 4});
    await s.say('Six huts from one object, each with its own roof.');
    await s.click('Variant 1'); await s.wait(.7); await s.click('Variant 2'); await s.wait(.7);
    await near(s);
    await s.wait(1);
  },
  'wild/witch-tower': async s => {
    const plain = {width: 23, depth: 23, storeys: 2, storeyHeight: 5, footprints: ['RECTANGLE'], frames: ['TIMBER'], doors: [{porch: 'NONE'}], windows: [{width: 1, height: 2}], roofs: [{shape: 'GABLE'}]};
    await begin(s, 'witch-tower', [{building: plain}]);
    await part(s, 'parts.0');
    await s.roll();
    await s.say('Start with a plain house of two storeys.');
    await s.wait(.6);
    await s.say('Make it round and eight storeys tall.');
    await s.click('Round'); await s.click('Rectangle'); await s.quiet();
    await fill(s, {Storeys: 8});
    await s.say('Sway pushes every storey another way. Swell widens the top.');
    await fill(s, {Sway: 2, Swell: .4, Foot: 3});
    await s.say('Bay windows and a balcony that runs all around.');
    await fill(s, {Oriels: 1, Galleries: 1});
    await s.say('Now the hat. Make it steep and let the tip hang over.');
    await s.click('Open Roofs'); await s.click('Open Roofs 1');
    await choose(s, 'Roofs 1 shape', 'WITCH_HAT');
    await fill(s, {'Roofs 1 pitch': 3, 'Roofs 1 bend': 10, 'Roofs 1 overhang': 3});
    await s.say('Ribs with a twist paint a spiral up to the tip.');
    await fill(s, {'Roofs 1 ribs': 6, 'Roofs 1 twist': .5, 'Roofs 1 turrets': 3});
    await s.say('No two variants lean the same way.');
    await s.click('Variant 1'); await s.wait(.7); await s.click('Variant 2'); await s.wait(.7);
    await near(s);
    await s.wait(1);
  },
  'wild/mushroom-manor': async s => {
    const [main] = builds['mushroom-manor'].parts;
    await begin(s, 'mushroom-manor', [{building: {...main.building, width: 13, depth: 13, storeys: 2}}]);
    await part(s, 'parts.0');
    await s.roll();
    await s.say('A small mushroom house. Give it room for four storeys.');
    await fill(s, {Width: 25, Depth: 25, Storeys: 4});
    await s.say('A cluster puts five mossy mounds around it.');
    await add(s, 'Add part', 'cluster');
    await role(s, 'foundation');
    await fill(s, {Count: 5, Radius: 20});
    await choose(s, 'Layout', 'RING');
    await part(s, 'parts.1.cluster.part');
    await fill(s, {Radius: 7, Height: 2, Depth: 0});
    await s.say('Put a toadstool house on the mound. All five get one.');
    await link(s, 'Add child', 'Toadstool house');
    await turn(s);
    await s.say('Two numbers make it a village.');
    await part(s, 'parts.1');
    await fill(s, {Count: 9, Radius: 34});
    await near(s);
    await s.wait(1);
  },
  'wild/tree-home': async s => {
    const [tree, , , , stairs] = builds['tree-home'].parts;
    await begin(s, 'tree-home', [tree]);
    await s.roll();
    await s.say('A jungle giant with a trunk of seven blocks.');
    await s.wait(.6);
    await s.say('A round box is the deck. Lift it into the branches.');
    await add(s, 'Add part', 'box');
    await role(s, 'deck');
    await fill(s, {Width: 13, Height: 1, Depth: 13});
    await s.click(app => app.locator('label', {has: app.getByRole('switch', {name: 'Round', exact: true})}).getByText('True')); await s.quiet();
    await offset(s, {X: -9, Y: 14, Z: 7});
    await s.say('The cottage stands on the deck.');
    await link(s, 'Add child', 'Hill cottage');
    await s.say('Duplicate both and move them. Two more homes are done.');
    await part(s, 'parts.1');
    await copy(s, 'parts.1');
    await offset(s, {X: 8, Y: 20, Z: 5});
    await copy(s, 'parts.2');
    await offset(s, {X: 0, Y: 27, Z: -8});
    await s.say('Spiral steps wind up around the trunk.');
    await add(s, 'Add part', 'steps');
    await role(s, 'deck');
    await choose(s, 'Shape', 'SPIRAL');
    await fill(s, {Height: stairs.steps.height, Width: stairs.steps.width});
    await near(s, 170);
    await s.wait(1);
  },
  'wild/stacked-homes': async s => {
    const [ground] = builds['stacked-homes'].parts;
    await begin(s, 'stacked-homes', [ground]);
    await part(s, 'parts.0');
    await s.roll();
    await s.say('One timber house. Duplicate it.');
    await copy(s, 'parts.0');
    await s.say('Lift the copy 11 blocks and turn it a quarter.');
    await offset(s, {Y: 11, X: 3, Z: -2});
    await choose(s, 'Turn', '90');
    await s.say('Do it again, and once more for the top.');
    await copy(s, 'parts.1');
    await offset(s, {Y: 22, X: -3, Z: 1});
    await choose(s, 'Turn', '180');
    await copy(s, 'parts.2');
    await offset(s, {Y: 33, X: 1, Z: 2});
    await choose(s, 'Turn', '270');
    await turn(s);
    await s.say('Play build stacks them one by one.');
    await s.click('Play build'); await s.wait(3); await s.click('Close playback');
    await near(s, -150);
    await s.wait(1);
  },
  /** Saves the pack that desktop/film.dart draws the towns from, and the one that the page offers. */
  'wild/project': async s => {
    const objects = files({...parts, ...builds});
    for (const [name, more] of [['wild-parts', {}], ['wild-builds', towns]]) {
      await prepare(s, 'Rolling hills', {...objects, ...Object.fromEntries(Object.entries(more).map(([town, plan]) => [`structures/${town}.json`, plan]))});
      await s.save(name);
    }
    fs.mkdirSync(join(apps.pictures, 'packs'), {recursive: true});
    fs.copyFileSync(join(process.env.IRIS_FILM_PACKS || join(process.env.IRIS_FILM_CACHE || '.cache/film', 'packs'), 'wild-parts.zip'), join(apps.pictures, 'packs/wild-parts.zip'));
  },
  'wild/pictures': async s => {
    await prepare(s, 'Rolling hills', files({...parts, ...builds}));
    for (const name of Object.keys(builds)) {
      await open(s, 'Objects', words(name));
      await portrait(s, 'wild/' + name, box);
    }
  },
  'wild/toadstool-town': async s => {
    const {set, place, end} = await found(s, 'toadstool-town', 'town', 'Hamlet');
    await s.say('Buildings lists the houses. Put the toadstool house there.');
    await place('house', 'Buildings', 'Toadstool house');
    await s.say('A theme paints every house. Without one they keep their own blocks.');
    await set('own', 'Reset Themes');
    await s.say('Center is what the village is built around.');
    await place('tree', 'Center', 'Corkscrew tree');
    await s.say('Furniture lines the roads.');
    await place('lamp', 'Furniture', 'Mushroom lamp');
    await s.say('The next seed plans another village from the same rules.');
    await end();
  },
  'wild/pagoda-city': async s => {
    const {desk, press, set, number, place, end} = await found(s, 'pagoda-city', 'town', 'Hamlet');
    await s.say('Big buildings need room. Raise Radius in chunks.');
    await number('radius', 'Radius in chunks', '10');
    await s.say('Remove the themes, so the pagodas keep their own blocks.');
    await set('own', 'Reset Themes');
    await s.say('Pagodas for the houses, and a great one in the middle.');
    await place('house', 'Buildings', 'Pagoda');
    await place('temple', 'Center', 'Great pagoda');
    await s.say('Cherry trees instead of lamps.');
    await place('tree', 'Furniture', 'Cherry');
    await s.say('Count makes the village a city.');
    await desk.play('count-to', .5);
    await press('Value of Count', 'count');
    await s.cut(async () => { await desk.show('counted'); });
    await s.wait(.7);
    await press('Apply Count', 'large');
    await s.wait(1);
    await s.say('Add a wall, then a moat around it.');
    await set('wall', 'Add Wall');
    await set('moat', 'Add Wall moat');
    await s.say('The next seed plans another city.');
    await end();
  },
  'wild/witch-fort': async s => {
    const {desk, press, set, number, place, end} = await found(s, 'witch-fort', 'castle', 'Border fort');
    await s.say('Give it room, and let every building keep its own blocks.');
    await number('radius', 'Radius in chunks', '8');
    await set('own', 'Reset Themes');
    await s.say('The witch tower is the keep. Huts on bird legs are the houses.');
    await place('tower', 'Main', 'Witch tower');
    await place('hut', 'Buildings', 'Bird hut');
    await s.say('And a kraken in the courtyard.');
    await place('kraken', 'Center', 'Kraken');
    await s.say('Add a moat to the wall and fill it with lava.');
    await set('wall', 'Open Wall');
    await set('moat', 'Add Wall moat');
    await set('fluid', 'Add Wall moat fluid');
    await set('palette', 'Open Wall moat fluid palette');
    await set('entry', 'Open Wall moat fluid palette 1');
    await set('block', 'Choose Wall moat fluid palette 1 block');
    await desk.type('Find a block', 'lava', 'lava');
    await press('lava', 'picked');
    await press('Use block', 'burning');
    await s.wait(1);
    await s.say('The towers of the wall get witch hats too.');
    await set('towers', 'Open Wall towers');
    await set('roofs', 'Open Wall towers roofs');
    await set('roof', 'Open Wall towers roofs 1');
    await set('shape', 'Choose Wall towers roofs 1 shape');
    await press('WITCH_HAT', 'hats');
    await number('pitch', 'Wall towers roofs 1 pitch', '3');
    await number('bend', 'Wall towers roofs 1 bend', '4');
    await s.say('The next seed plans another fort.');
    await end();
  },
};
