// The first page of the course: a dimension from a template, from the start page to a ZIP.
const {row} = require('../kit.cjs');
const button = name => app => app.getByRole('button', {name, exact: true}).first();

module.exports = {
  'first/create': async s => {
    await s.open();
    await s.still('first/start', [
      ['Create dimension', 'Starts an empty design'],
      ['Rolling hills', 'A ready-made landscape'],
      ['Use template', 'Starts a design from the chosen landscape'],
    ]);
    await s.roll();
    await s.say('This is the start page. The list in the middle holds ready-made landscapes.');
    await s.click('Rolling hills');
    await s.quiet();
    await s.say('The picture shows a real piece of that landscape.');
    const land = {x: 700, y: 230, width: 370, height: 260};
    await s.click(land, {after: .1});
    await s.cut(() => s.quiet());
    await s.say('Click it once. Then drag with the right mouse button to turn it.');
    await s.drag(land, 170, 20, {button: 'right', seconds: 1.8});
    await s.wait(.5);
    await s.say('Use template copies the landscape into a new design.');
    await s.mark('Use template', 'Copy this landscape');
    await s.click('Use template');
    await s.say('Give your dimension a name.');
    await s.type('Dimension name', 'Amber Hills');
    await s.wait(.6);
    await s.say('The steps on the left can wait. Go straight to Review.');
    await s.click(app => app.getByRole('button', {name: 'Review', exact: true}).last(), {after: .1});
    await s.cut(() => s.quiet());
    await s.wait(.6);
    await s.say('Review lists what will be made. Create project makes the files.');
    await s.click('Create project');
    await s.ready();
    await s.quiet();
    await s.say('This is the workspace. Your dimension is ready to look at.');
    await s.wait(1.5);
  },
  'first/look': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await s.still('first/workspace', [
      [{x: 8, y: 44, width: 254, height: 28}, 'Search', 'end'], [{x: 3, y: 82, width: 264, height: 616}, 'What the dimension is made of', 'right'],
      [{x: 274, y: 80, width: 678, height: 618}, 'The map', 'inside'], [{x: 957, y: 80, width: 320, height: 618}, 'The biomes on the map', 'left'],
    ]);
    await s.roll();
    await s.say('The map shows your world from above: biomes, with water over them.');
    await s.wait(1);
    await s.say('Choose 3D world to see the land itself.');
    await s.click(await row(s, '3D world'));
    await s.quiet();
    await s.say('Hold the right mouse button and drag to turn the land.');
    const land = {x: 480, y: 160, width: 600, height: 400};
    await s.drag(land, 210, 30, {button: 'right', seconds: 2});
    await s.say('Scroll to come closer. Drag with the left button to move it.');
    await s.wheel(land, -420);
    await s.drag(land, -150, -60);
    await s.wait(.4);
    await s.say('The arrows at the top move on to the land next door.');
    await s.click('East region', {after: .2});
    await s.quiet();
    await s.wait(1);
  },
  'first/save': async s => {
    await s.create('Rolling hills', 'Amber Hills');
    await s.roll();
    await s.say('To take the dimension to a server, open Export at the end of the tree.');
    await s.click(await row(s, 'Export'));
    await s.quiet();
    await s.say('Save ZIP downloads the whole pack as one file.');
    await s.mark('Save ZIP', 'Download');
    const [file] = await Promise.all([s.page.waitForEvent('download'), s.click('Save ZIP')]);
    await file.cancel();
    await s.say('Your design also stays in this browser. Projects brings you back to it.');
    await s.click('Projects');
    await s.quiet();
    await s.wait(1);
  },
};
