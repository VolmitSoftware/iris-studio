// The later design steps of a new dimension: water, underground, vegetation, structures and review.
const {mkdtempSync, writeFileSync} = require('node:fs');
const {tmpdir} = require('node:os');
const {join} = require('node:path');
const {gunzipSync} = require('node:zlib');

const step = name => app => app.getByRole('button', {name, exact: true}).first();

/** A new design from a foundation, open at one of its steps. `alone` leaves the starter region only and shows region 0, 0. */
async function design(s, foundation, name, {seed, alone = false} = {}) {
  await s.open();
  await (await s.find('Create dimension')).click();
  await (await s.find('Dimension name')).fill('Amber Hills');
  await step('Foundation')(s.app).click();
  await (await s.find(foundation)).click();
  if (alone) {
    await step('Regions')(s.app).click();
    await (await s.find('Clear regions')).click();
    await step('Water')(s.app).click();
    await s.quiet();
  }
  if (seed !== undefined) {
    await step('Geography')(s.app).click();
    await (await s.find('World seed')).fill(String(seed));
  }
  await step(name)(s.app).click();
  await s.quiet();
}

/** Makes the project of the open design. */
async function create(s) {
  await step('Review')(s.app).click();
  await (await s.find('Create project')).click();
  await s.find('Search everywhere', {limit: 60});
  await s.quiet();
}

/** Opens Water on the side Pack of the workspace. */
async function openWater(s) {
  await (await s.find('Pack')).click();
  await (await s.find('Water')).click();
  await s.quiet();
}

const fill = async (s, label, value) => (await s.find(label)).fill(String(value));
const flip = async (s, label) => (await s.find(label)).click();
const pick = async (s, row, value) => {
  await (await s.find('Choose ' + row)).click();
  await s.wait(.3);
  await (await s.find(value)).click();
};
const block = async (s, row, name) => {
  await (await s.find(row)).click();
  await (await s.find('Find a block')).fill(name);
  await (await s.find(name)).click();
  await (await s.find('Use block')).click();
};
const slug = name => name.toLowerCase().replaceAll(' ', '-');

// Places in the wizard and the workspace, in Studio's pixels.
const map = {x: 820, y: 117, width: 397, height: 397};
const land = {x: 809, y: 117, width: 419, height: 369};
const high = {...land, y: 82};
const panel = {x: 240, y: 40, width: 508, height: 650};
const idle = {x: 620, y: 700, width: 4, height: 4};
const model = {x: 580, y: 152, width: 354, height: 322};
const channel = {x: 428, y: 222, width: 346, height: 298};
const sample = {x: 638, y: 170, width: 480, height: 324};

/** Waits until the land in 3D is complete. */
async function drawn(s) {
  await s.wait(.6);
  await s.quiet();
  while (await s.app.getByText(/Loading terrain|\/ 1,024 chunks/).count()) await s.wait(.3);
}

/** A picture of one place without numbers, after the preview has settled. */
async function shot(s, name, crop = land) {
  await drawn(s);
  await s.wait(.6);
  await s.still('wizard2/' + name, [], {crop, pad: 0});
}

/** Turns the wheel once over a place of the map, so that it shows `zoom` times as much land. */
const zoomMap = (s, zoom, at = map) => s.wheel(at, 690 * Math.log(zoom), {turns: 1});

/** Shows the square of `size` blocks from X and Z on. The map has to be open at region 0, 0. */
async function look(s, x, z, size) {
  await zoomMap(s, 2);
  await s.quiet();
  const zoom = 1024 / size, side = (from, start, width) => start + (from + 256) / (1 - 1 / zoom) / 1024 * width - 1;
  await zoomMap(s, 1 / zoom, {x: side(x, map.x, map.width), y: side(z, map.y, map.height), width: 2, height: 2});
  await s.quiet();
}

const bottom = async s => { await s.wheel(panel, 3000); await s.wait(.3); };
const threeD = async s => { await (await s.find('3D')).click(); await s.quiet(); };

// The watchtower model of the Overworld pack, as an object file to import.
const tower = 'H4sIAAAAAAACA7VVTVMbRxCdmVVsHGMTJxAD+eKYA4eUj07pkptPzgFIJRRRrdEKVKy1qtVSsn9kflBAO5vu188GAi5WilIq6W3v9Lzu6X49cs49dM6tOcXVV+VwsnPwYufV619+djvu9dvhKDsu00H1cjIuz4+z3iAbye9JWmWHg/R4ODrpTrNJtTsc9aZpnncHaT7JdotxNuLjuJhmZdY366gVYZbOQfj7LcKqTMf9oihv5Hea5oNuVYyNqSrP/0W0O5UEyrw4Obmifn6Lepyno7NJi5g4wiIx9++uz6EScteoKKtTo5sU5x8eb3Ht6rk/0G5e0eJXcuxV6Zs8c3tLDqhrR+63tqz2bLSfKMqNg/x4jbgqh+Nx1u/10/KsV6RnvWlR9A/Td8NJ9/09lcQJbmfQopK/thAwyForeH+RWt3fgoMFzt+mAwdLb63lu9cy3/mEfzTHqL4pqqp4+8lO3TWuBwtMT5sir13xVkV5fOpeXhvgU3G8cblV78dZdyJmfmeSP13tzdN+P/t4dKT2n4415/D8eW83LKVF2/HHPPzLvJnv1mebTu8vW0E2TW2uKatF22tqb8nntzyP5vj7XkAQ+8u+BC3r+3VsfwH/n46v8c+pY+f+csGFpnGuic2FoBfrgnZNu6YdaUeznTcbqLby+KZ2nwmKFzCRL1BiGXpiICbAjvg/UF9ZV3wg64oPNS/Zi7wEkRftmnakHc2WZ2d50Q60A2zJTwD5CSI/Rc0P6ImBmACRH3yCocT9W96tCKPiI2GEjTpG93nTAB/L+gXWPe0AXBW/S+6/5P5L7p/x/YzvFZ9IpopP0Zfo1oS/Jn9N/pr8iqvir/gF+mb5RPpH+kf6R+bTMG7DuI3lgxqusJaPtIqCz9B/8AIfa42Nl3YArkIX5hfoF+gX6BfolzBOwjgJ43f4vsP3sKGzSJ1F6ixSZ5E6i9RZpM4idWb5KD6F3sSG3iwP0Zz7Umwg9OepP0/9eerPs5qep/HUn6f+PPXnqT9P/Xnqz1N/nvrz1J+n/jz156k/W1P8CjqEVkVPtVuHjgxnitBJ7TagD7M18695gnX0GYic1qFjxQB7A/0029s+nHgd/THsGK/UtXbPUX9B1F/XPe3AdZkXeV7ROVFEXYPb1DkRxJwAPTEAt3ROuO+S+2a0Z7Rr8ihuI3tFTwzALUxDcE/Qr+C+gbotbmTcyLiR/qJY9y1uO4vXWDythNrADfQb8YHbvGu22fNtdF3iobNB5xdK2ARbsHmw+MSAzxYUEHR+8aTxEsbv0AZCT4F6CtRToJ4C9RSop0A9BerJ8lD8TvwNPTEAt3QeBDEPRL0Vn+FcifsecRP3A+IKIq6iJ4aP790/+zpxQ18QAAA=';

/** The row with the structure templates. */
async function templates(s) {
  const all = [];
  for (const name of ['None', 'Stone circle', 'Hamlet', 'Border fort', 'Crypt', 'Sunken vaults', 'Cloister', 'Keep over crypts']) all.push(await s.area(name));
  const x = Math.min(...all.map(box => box.x)), y = Math.min(...all.map(box => box.y));
  return {x, y, width: Math.max(...all.map(box => box.x + box.width)) - x, height: Math.max(...all.map(box => box.y + box.height)) - y};
}

module.exports = {
  // Water

  'wizard2/water-pictures': async s => {
    await design(s, 'Rolling hills', 'Water', {seed: 28});
    await s.still('wizard2/water', [
      ['Rivers, ponds and lakes', 'The main switch'], ['Density (0–1)', 'How much water'], ['Climate zones', 'Wet and dry zones'],
      ['Choose Channel fluid', 'Water or lava'], ['Water templates', 'Shapes'], [{x: 775, y: 82, width: 186, height: 28}, 'Preview'],
    ]);
    await design(s, 'Rolling hills', 'Water', {seed: 19, alone: true});
    await threeD(s);
    await shot(s, 'density-half');
    await fill(s, 'Density (0–1)', 0);
    await shot(s, 'density-none');
    await fill(s, 'Density (0–1)', .2);
    await shot(s, 'density-low');
    await fill(s, 'Density (0–1)', 1);
    await shot(s, 'density-full');
    await pick(s, 'Channel fluid', 'lava');
    await shot(s, 'channels-lava');
    await pick(s, 'Channel fluid', 'water');
    await pick(s, 'Pond fluid', 'lava');
    await shot(s, 'ponds-lava');
    await design(s, 'Rolling hills', 'Water', {seed: 42, alone: true});
    await threeD(s);
    for (const policy of ['Inherit region', 'Wetlands', 'Dry uplands', 'Oasis', 'No local sources', 'Headwaters']) {
      await pick(s, 'Water policy for Starter', policy);
      await shot(s, 'policy-' + slug(policy));
    }
  },
  'wizard2/climate-pictures': async s => {
    await design(s, 'Rolling hills', 'Water', {seed: 23, alone: true});
    await zoomMap(s, 4);
    await shot(s, 'climate-on', map);
    await flip(s, 'Climate zones');
    await shot(s, 'climate-off', map);
  },
  'wizard2/coast-pictures': async s => {
    await design(s, 'Rolling hills', 'Water', {seed: 18, alone: true});
    await threeD(s);
    await shot(s, 'coast-off');
    await flip(s, 'Dedicated ocean and shore biomes');
    await shot(s, 'coast-on');
    await bottom(s);
    await s.still('wizard2/coast-panel', [
      ['Ocean water', 'Water or lava'], ['Dedicated ocean and shore biomes', 'Sea and beach'], ['Shallow depth', 'Shallow'], ['Deep depth', 'Deep'],
      ['Minimum shore width', 'Beach width'], ['Choose Seabed layers', 'Seabed'], ['Choose Shore layers', 'Beach'],
    ], {crop: {x: 196, y: 40, width: 580, height: 650}, pad: 0});
    await fill(s, 'Shallow depth', 2);
    await fill(s, 'Deep depth', 10);
    await shot(s, 'coast-shallow');
    await fill(s, 'Deep depth', 60);
    await fill(s, 'Shallow depth', 20);
    await shot(s, 'coast-deep');
    await fill(s, 'Shallow depth', 5);
    await fill(s, 'Deep depth', 38);
    await fill(s, 'Minimum shore width', 0);
    await shot(s, 'shore-none');
    await fill(s, 'Minimum shore width', 24);
    await shot(s, 'shore-wide');
    await fill(s, 'Minimum shore width', 8);
    for (const layers of ['Forest floor', 'Sedimentary rock', 'Volcanic stone', 'Glacial shelf', 'Reef bed', 'Sandstone']) {
      await pick(s, 'Shore layers', layers);
      await shot(s, 'shore-' + slug(layers));
    }
    await fill(s, 'Minimum shore width', 3);
    await flip(s, 'Ocean lava');
    await shot(s, 'coast-lava');
  },
  ...Object.fromEntries([
    ['Mountain stream', {seed: 19, at: [-240, -240, 736]}],
    ['River delta', {seed: 8, sea: true, low: true, at: [-110, -10, 290]}],
    ['Winding river', {seed: 35, at: [190, 200, 310]}],
    ['Lake country', {seed: 19, scale: 3, at: [140, -240, 520]}],
    ['Oases', {seed: 8, at: [0, 0, 512]}],
    ['Tidal caves', {seed: 68, sea: true, at: [0, 0, 512]}],
  ].map(([template, {seed, sea, low, scale, at}]) => [`wizard2/${slug(template)}-pictures`, async s => {
    await design(s, 'Rolling hills', 'Geography', {seed, alone: true});
    if (low) {
      await fill(s, 'Low offset', 1);
      await fill(s, 'High offset', 6);
    }
    if (scale) await fill(s, 'Terrain scale', scale);
    await step('Water')(s.app).click();
    await s.quiet();
    await flip(s, 'Winding river');
    if (sea) await flip(s, 'Dedicated ocean and shore biomes');
    await s.quiet();
    await look(s, ...at);
    await shot(s, `template-${slug(template)}-off`, map);
    await flip(s, template);
    await shot(s, `template-${slug(template)}-on`, map);
  }])),
  'wizard2/channel-pictures': async s => {
    for (const [template, tier] of [['', 'stream'], ['', 'river'], ['Mountain stream', 'stream'], ['Winding river', 'river']]) {
      await design(s, 'Rolling hills', 'Water', {seed: 28, alone: true});
      if (template !== 'Winding river') await flip(s, 'Winding river');
      if (template === 'Mountain stream') await flip(s, template);
      await create(s);
      await openWater(s);
      await (await s.find(tier)).click();
      await shot(s, `channel-${template ? slug(template) : 'plain-' + tier}`, channel);
    }
  },
  'wizard2/sample-pictures': async s => {
    await s.open();
    for (const name of ['Rolling hills', 'Continental', 'Archipelago', 'Frozen']) {
      await (await s.find(name)).click();
      await s.wait(1);
      await s.quiet();
      await shot(s, 'iris-' + slug(name), sample);
    }
  },
  'wizard2/water-clip': async s => {
    await design(s, 'Rolling hills', 'Water', {seed: 19, alone: true});
    await s.roll();
    await s.say('This is the Water step. Rivers, ponds and lakes are on already.');
    await s.mark('Rivers, ponds and lakes', 'Main switch');
    await s.say('The map shows the water from above.');
    await s.mark(map, 'Rivers, streams and ponds');
    await s.wait(.6);
    await s.click('3D');
    await s.quiet();
    await s.say('3D shows the same piece of land from the side.');
    await s.wait(.8);
    await s.say('Lower Density to 0.2. Most streams and ponds disappear.');
    await s.type('Density (0–1)', '0.2');
    await s.quiet();
    await s.wait(1.6);
    await s.say('Raise it to 1 to get all the water the land can hold.');
    await s.type('Density (0–1)', '1');
    await s.quiet();
    await s.wait(1.6);
    await s.say('Ponds and lakes can also hold lava.');
    await s.click('Choose Pond fluid');
    await s.click('lava');
    await s.quiet();
    await s.wait(1.6);
    await s.say('Streams have their own choice, so they stay blue.');
    await s.wait(1);
  },
  'wizard2/coast-clip': async s => {
    await design(s, 'Rolling hills', 'Water', {seed: 18, alone: true});
    await threeD(s);
    await bottom(s);
    await s.roll();
    await s.say('This land has a river and streams, and no sea.');
    await s.wait(.5);
    await s.say('Dedicated ocean and shore biomes adds a sea and a beach.');
    await s.click('Dedicated ocean and shore biomes');
    await s.quiet();
    await s.wait(1.4);
    await s.cut(() => bottom(s));
    await s.say('Deep depth is how far the deepest seabed lies below the surface.');
    await s.type('Deep depth', '60');
    await s.quiet();
    await s.wait(1.2);
    await s.say('A larger shore width makes a wider beach.');
    await s.type('Minimum shore width', '10');
    await s.quiet();
    await s.wait(1.2);
    await s.say('Shore layers are the blocks of the beach. Glacial shelf is snow and ice.');
    await s.click('Choose Shore layers');
    await s.click('Glacial shelf');
    await s.quiet();
    await s.wait(1.5);
  },
  'wizard2/policy-clip': async s => {
    await design(s, 'Rolling hills', 'Water', {seed: 42, alone: true});
    await threeD(s);
    await s.wheel(panel, 160);
    await s.roll();
    await s.say('A water policy makes one biome wetter or drier than its region.');
    await s.mark('Choose Water policy for Starter', 'Policy of the biome');
    await s.wait(.5);
    await s.click('Choose Water policy for Starter');
    await s.say('Wetlands brings more rain, and the rivers grow much wider.');
    await s.click('Wetlands');
    await s.quiet();
    await s.wait(1.8);
    await s.click('Choose Water policy for Starter');
    await s.say('Oasis makes ponds instead. No river or stream starts here.');
    await s.click('Oasis');
    await s.quiet();
    await s.wait(1.8);
    await s.click('Choose Water policy for Starter');
    await s.say('No local sources leaves the biome without its own water.');
    await s.click('No local sources');
    await s.quiet();
    await s.wait(1.6);
  },

  // Underground

  'wizard2/cave-pictures': async s => {
    for (const [seed, ...names] of [
      [8, 'Flooded chambers', 'Fungal caverns', 'Crystal vaults'],
      [18, 'Rock arches'],
      [19, 'Basalt gorge', 'Noise network'],
      [5, 'Pillar halls', 'Dripstone hall', 'Terraced lake', 'Winding passages', 'Magma tubes'],
    ]) {
      await design(s, 'Rolling hills', 'Underground', {seed, alone: true});
      for (const name of names) {
        await (await s.find(name)).click();
        await s.wait(.8);
        await shot(s, 'cave-' + slug(name));
      }
    }
    await (await s.find('Region caves')).click();
    await (await s.find('Noise network')).click();
    await s.wait(1);
    await shot(s, 'caves-region-noise');
    await (await s.find('Pillar halls')).click();
    await s.wait(1);
    await shot(s, 'caves-region-halls');
    await (await s.find('Winding passages')).click();
    await s.wait(1);
    await shot(s, 'caves-region-passages');
  },
  'wizard2/underground-pictures': async s => {
    await design(s, 'Standard Overworld', 'Underground', {seed: 5});
    await s.still('wizard2/underground', [
      ['Caverns with stone pillars', 'Caves on or off'], [{x: 250, y: 132, width: 488, height: 102}, 'Cave layouts'], ['Underground landmarks', 'Rooms'],
      [{x: 775, y: 82, width: 206, height: 28}, 'Preview'],
    ]);
    await shot(s, 'cave-dressed');
    await design(s, 'Standard Overworld', 'Underground', {seed: 10});
    await (await s.find('Terrain')).click();
    await s.wait(1);
    await shot(s, 'caves-terrain');
    await bottom(s);
    await s.move(idle);
    await s.wait(.6);
    await s.still('wizard2/underground-regions', [], {crop: panel, pad: 0});
  },
  'wizard2/caves-clip': async s => {
    await design(s, 'Rolling hills', 'Underground', {seed: 5, alone: true});
    await s.roll();
    await s.say('This dimension is solid rock. Click a layout to give it caves.');
    await s.click('Pillar halls');
    await s.quiet();
    await s.wait(1);
    await s.say('You see a cube of rock, 64 blocks wide, with its roof cut off.');
    await s.drag(land, 150, 10, {button: 'right', seconds: 1.8});
    await s.wait(.5);
    await s.say('Flooded chambers has smaller rooms and tunnels, partly under water.');
    await s.click('Flooded chambers');
    await s.quiet();
    await s.wait(1.4);
    await s.say('Fungal caverns has pillars shaped like mushrooms.');
    await s.click('Fungal caverns');
    await s.quiet();
    await s.wait(1.4);
    await s.say('Region caves shows every opening under 512 by 512 blocks.');
    await s.click('Region caves');
    await s.quiet();
    await s.wait(2);
    await s.say('Winding passages fills the same rock with tunnels.');
    await s.click('Winding passages');
    await s.quiet();
    await s.wait(2);
  },

  // Vegetation

  'wizard2/vegetation-pictures': async s => {
    await design(s, 'Rolling hills', 'Vegetation', {seed: 12});
    await shot(s, 'plants-on', high);
    await flip(s, 'Regional vegetation and objects');
    await shot(s, 'plants-off', high);
    await flip(s, 'Regional vegetation and objects');
    await flip(s, 'Procedural trees');
    await s.wait(1.5);
    await s.quiet();
    await s.wait(.6);
    await s.still('wizard2/vegetation', [
      ['Regional vegetation and objects', 'Plants of template regions'], ['Procedural trees', 'Trees'], ['Trunk height', 'Height'], ['Branches', 'Branches'],
      ['Trunk · oak log', 'Wood'], ['Canopy · oak leaves', 'Leaves'], ['Poppies', 'Flowers'], [{x: 775, y: 82, width: 103, height: 28}, 'Preview'],
    ]);
  },
  'wizard2/tree-pictures': async s => {
    await design(s, 'Rolling hills', 'Vegetation', {seed: 28, alone: true});
    await shot(s, 'trees-off', high);
    await flip(s, 'Procedural trees');
    await shot(s, 'trees-on');
    await fill(s, 'Trunk height', 24);
    await shot(s, 'trees-tall');
    await fill(s, 'Trunk height', 8);
    await flip(s, 'Poppies');
    await shot(s, 'poppies-on');
    await flip(s, 'Poppies');
    await (await s.find('Tree')).click();
    for (const height of [4, 8, 20, 40]) {
      await fill(s, 'Trunk height', height);
      await shot(s, 'tree-height-' + height);
    }
    await fill(s, 'Trunk height', 8);
    for (const count of [1, 5, 12, 30]) {
      await fill(s, 'Branches', count);
      await shot(s, 'tree-branches-' + count);
    }
    await fill(s, 'Branches', 5);
    await block(s, 'Trunk · oak log', 'cherry log');
    await block(s, 'Canopy · oak leaves', 'cherry leaves');
    await shot(s, 'tree-cherry');
    await block(s, 'Trunk · cherry log', 'mushroom stem');
    await block(s, 'Canopy · cherry leaves', 'red mushroom block');
    await shot(s, 'tree-mushroom');
  },
  'wizard2/trees-clip': async s => {
    await design(s, 'Rolling hills', 'Vegetation', {seed: 28, alone: true});
    await s.roll();
    await s.say('The hills are bare. Turn on Procedural trees.');
    await s.click('Procedural trees');
    await s.quiet();
    await s.wait(1.2);
    await s.say('Tree shows one of them up close.');
    await s.click('Tree');
    await s.quiet();
    await s.wait(.8);
    await s.say('Make the trunk 20 blocks high.');
    await s.type('Trunk height', '20');
    await s.quiet();
    await s.wait(1);
    await s.say('More branches close the gaps between the leaves.');
    await s.type('Branches', '12');
    await s.quiet();
    await s.wait(1.2);
    await s.say('Trunk and Canopy choose the blocks. Search for cherry leaves.');
    await s.click('Canopy · oak leaves');
    await s.type('Find a block', 'cherry leaves');
    await s.click('cherry leaves');
    await s.click('Use block');
    await s.quiet();
    await s.wait(1);
    await s.say('Region shows the forest these trees make.');
    await s.click('Region');
    await s.quiet();
    await s.wait(1.8);
  },

  // Structures

  'wizard2/structure-pictures': async s => {
    // With one region from the library all six places fit on the screen.
    await design(s, 'Rolling hills', 'Regions', {seed: 12});
    await (await s.find('Redwood foothills')).click();
    await step('Structures')(s.app).click();
    await s.quiet();
    await (await s.find('Hamlet')).click();
    await (await s.find('Distribution')).click();
    await s.wait(1);
    await s.quiet();
    // The last label is below the edge at first. Scrolling later would move the others.
    await s.find('Spacing in chunks'); await s.wait(.4);
    await s.still('wizard2/structures', [
      [await templates(s), 'Templates'], ['Generated buildings, ruins and dungeons', 'Regional structures'], ['Browse landmarks', 'Landmarks'],
      ['Import a fixed model', 'Own model'], ['Spacing in chunks', 'Distance'], ['Distribution', 'Map of the places'],
    ]);
    await bottom(s);
    await s.move(idle);
    await s.wait(.6);
    await s.still('wizard2/structures-more', [
      ['Overworld container loot', 'Loot'], ['Night spawner with zombie drops', 'Zombies'],
    ], {crop: panel, pad: 0});
  },
  'wizard2/template-pictures': async s => {
    await design(s, 'Rolling hills', 'Structures', {seed: 19, alone: true});
    for (const template of ['Stone circle', 'Hamlet', 'Border fort', 'Crypt']) {
      await (await s.find(template)).click();
      await s.wait(.8);
      await shot(s, 'template-' + slug(template));
    }
    await (await s.find('Hamlet')).click();
    await (await s.find('Distribution')).click();
    for (const spacing of [9, 32, 64]) {
      await fill(s, 'Spacing in chunks', spacing);
      await s.wait(.6);
      await shot(s, 'spacing-' + spacing, map);
      console.log(spacing, (await s.look()).match(/.*candidate chunks.*/)?.[0]);
    }
    await design(s, 'Rolling hills', 'Structures', {seed: 19, alone: true});
    const file = join(mkdtempSync(join(tmpdir(), 'film-')), 'tower.iob');
    writeFileSync(file, gunzipSync(Buffer.from(tower, 'base64')));
    await s.choose('Import a fixed model', file);
    await s.quiet();
    await s.still('wizard2/import', [
      ['Replace the fixed model', 'Another file'], ['Remove model', 'Take it out'], ['Place as a structure', 'Rare instead of often'],
    ]);
  },
  'wizard2/landmark-pictures': async s => {
    await design(s, 'Rolling hills', 'Structures', {seed: 19, alone: true});
    await (await s.find('Browse landmarks')).click();
    await s.wait(1.5);
    await s.quiet();
    await s.still('wizard2/landmarks', [
      [{x: 311, y: 74, width: 182, height: 27}, 'Two lists'], ['Watchtowers', 'A set'], ['Model 1', 'Its models'], ['Add set', 'Choose it'], ['Use selection', 'Done'],
    ]);
    for (const name of ['Watchtowers', 'Broken mill', 'Woodland homes', 'Temple ruins', 'Sandstone ruins', 'Lost outposts', 'Fallen swords', 'Stone gates',
      'Oak spindles', 'Amethyst geodes', 'Marsh giants', 'Buried hands']) {
      await (await s.find(name)).click();
      await shot(s, 'mark-' + slug(name), model);
    }
    await (await s.find('Underworld')).click();
    for (const name of ['Titan skull', 'Magma spires', 'Soul crystals', 'Bone spires', 'Crimson spires']) {
      await (await s.find(name)).click();
      await shot(s, 'mark-' + slug(name), model);
    }
  },
  'wizard2/template-clip': async s => {
    await design(s, 'Rolling hills', 'Structures', {seed: 19, alone: true});
    await s.roll();
    await s.say('A structure template brings its rules and its buildings.');
    await s.click('Hamlet');
    await s.quiet();
    await s.wait(1);
    await s.say('A hamlet has cottages, a tower, a well and lamps. Right-drag turns them.');
    await s.drag(land, 160, 20, {button: 'right', seconds: 1.8});
    await s.wait(.5);
    await s.say('Distribution shows where villages can stand.');
    await s.click('Distribution');
    await s.quiet();
    await s.mark(map, 'One dot, one possible village');
    await s.wait(1);
    await s.say('Spacing in chunks sets how far apart they are. A chunk is 16 blocks.');
    await s.type('Spacing in chunks', '16');
    await s.quiet();
    await s.wait(1.4);
    await s.say('A larger number makes them rare.');
    await s.type('Spacing in chunks', '64');
    await s.quiet();
    await s.wait(1.6);
  },
  'wizard2/landmark-clip': async s => {
    await design(s, 'Rolling hills', 'Structures', {seed: 19, alone: true});
    await s.roll();
    await s.say('Landmarks are finished models that stand alone in the landscape.');
    await s.click('Browse landmarks');
    await s.quiet();
    await s.say('Click a set to see its models.');
    await s.click('Model 2');
    await s.quiet();
    await s.wait(.8);
    await s.say('Add set puts it into your dimension.');
    await s.click('Add set');
    await s.wait(.4);
    await s.say('You can add as many sets as you like.');
    await s.click('Temple ruins');
    await s.quiet();
    await s.wait(.8);
    await s.click('Add set');
    await s.say('Use selection takes them back to your design.');
    await s.click('Use selection');
    await s.quiet();
    await s.wait(.8);
    await s.say('Distribution shows the places where one of them can stand.');
    await s.click('Distribution');
    await s.quiet();
    await s.wait(1.8);
  },

  // Review

  'wizard2/review-pictures': async s => {
    await design(s, 'Standard Overworld', 'Review', {seed: 12});
    await drawn(s);
    await s.still('wizard2/review', [
      [{x: 246, y: 100, width: 494, height: 50}, 'Checked'], [{x: 246, y: 156, width: 494, height: 536}, 'Files by kind'], [high, 'The land', 'inside'],
    ]);
    await (await s.find('Show names')).click();
    await s.wait(.4);
    await s.wheel(panel, 420);
    await s.still('wizard2/review-files', [], {crop: panel, pad: 0});
    await create(s);
    await (await s.find('Pack')).click();
    await s.move(idle);
    await s.still('wizard2/after');
  },
  'wizard2/message-pictures': async s => {
    await design(s, 'Rolling hills', 'Water', {seed: 18, alone: true});
    await flip(s, 'Dedicated ocean and shore biomes');
    await fill(s, 'Deep depth', 200);
    await step('Review')(s.app).click();
    await s.wait(.6);
    console.log(await s.look());
    await s.still('wizard2/message', [
      ['Ocean floor Y -137 is below the build floor Y -64. Reduce deep depth in Water or raise sea level.', 'What is wrong'],
      ['Create project', 'Waits'],
    ]);
  },
  'wizard2/review-clip': async s => {
    await design(s, 'Standard Overworld', 'Review', {seed: 12});
    await s.roll();
    await s.say('Review is the last step. Studio has checked every file.');
    await s.mark(app => app.getByText(/^\d+ files ready$/), 'Ready');
    await s.wait(.6);
    await s.say('The list counts them by kind. The third line has the biomes.');
    await s.mark({x: 246, y: 215, width: 494, height: 27}, 'Biomes');
    await s.wait(.6);
    await s.say('Show names lists all of them.');
    await s.click('Show names');
    await s.wheel(panel, 320);
    await s.wait(.6);
    await s.say('Create project saves the design and opens the workspace.');
    await s.click('Create project');
    await s.cut(async () => { await s.find('Search everywhere', {limit: 60}); await s.quiet(); });
    await s.say('Your dimension is saved in this browser. You can change everything here.');
    await s.wait(1.2);
  },
  'wizard2/message-clip': async s => {
    await design(s, 'Rolling hills', 'Water', {seed: 18, alone: true});
    await flip(s, 'Dedicated ocean and shore biomes');
    await bottom(s);
    await s.roll();
    await s.say('This sea is far too deep for the world. The message says why.');
    await s.type('Deep depth', '200');
    await s.wait(.8);
    await s.say('Review shows the same message, and Create project waits.');
    await s.click(step('Review'));
    await s.wait(1.4);
    await s.say('The message names the step to open: Water.');
    await s.click(step('Water'));
    await s.cut(() => bottom(s));
    await s.type('Deep depth', '30');
    await s.quiet();
    await s.say('The message is gone, and Create project works again.');
    await s.click(step('Review'));
    await s.quiet();
    await s.mark('Create project', 'Ready');
    await s.wait(1);
  },
  'wizard2/change-clip': async s => {
    await design(s, 'Rolling hills', 'Water', {seed: 19, alone: true});
    await create(s);
    await s.roll();
    await s.say('The project exists. Now you want more water in it.');
    await s.click('Pack');
    await s.say('Pack has an editor for every design step. This one is Water.');
    await s.click('Water');
    await s.quiet();
    await s.click('3D');
    await s.quiet();
    await s.wait(1);
    await s.say('Water density is the number you set in the Water step.');
    await s.type('density', '1');
    await s.click('Set');
    await s.quiet();
    await s.wait(1.8);
    await s.say('Studio saves the change by itself. Undo takes it back.');
    await s.mark({x: 1171, y: 8, width: 20, height: 20}, 'Undo');
    await s.wait(.8);
  },
};
