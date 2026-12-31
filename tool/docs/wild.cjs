// The procedural objects of scenes/56-wild.cjs. Each is complete, so the pictures and the download of the page show what a scene builds.
const {make, mat, mix} = require('./kit.cjs');

const timber = [mat('wall', 'white_terracotta'), mat('foundation', 'cobblestone'), mat('frame', 'dark_oak_log'), mat('trim', 'dark_oak_planks'), mat('floor', 'spruce_planks'), mat('roof', 'deepslate_tiles'), mat('chimney', 'bricks')];
const witch = [
  mix('wall', ['spruce_planks', 'dark_oak_planks'], 'SIMPLEX', .3), mat('foundation', 'mossy_cobblestone'), mat('frame', 'stripped_dark_oak_log'), mat('trim', 'dark_oak_planks'), mat('floor', 'spruce_planks'),
  mat('roof', 'warped_planks'), mat('chimney', 'mossy_cobblestone'), mat('light', 'soul_lantern'), mat('spot', 'purple_wool'), mat('finial', 'lightning_rod'),
];
const shroom = [mat('wall', 'mushroom_stem'), mat('foundation', 'mossy_cobblestone'), mat('trim', 'birch_planks'), mat('floor', 'birch_planks'), mat('roof', 'red_mushroom_block'), mat('spot', 'mushroom_stem'), mat('gill', 'stripped_birch_wood')];
const building = more => ({building: {width: 13, depth: 13, storeyHeight: 5, footprints: ['RECTANGLE'], doors: [{porch: 'NONE'}], windows: [{width: 1, height: 2}], ...more}});
const linked = place => ({object: {place: ['procedural/wild/' + place]}});

const cottage = make(timber, [building({width: 11, depth: 11, storeys: 2, storeyHeight: 4, frames: ['TIMBER'], windows: [{width: 1, height: 2, shutters: 1}], roofs: [{shape: 'GABLE', pitch: 1.5}]})], {variants: 4});
const cap = {shape: 'MUSHROOM', pitch: .9, overhang: 1, bulge: 3, spots: .3};
const toadstool = make(shroom, [building({width: 13, depth: 13, storeys: [2, 3], footprints: ['ROUND'], foot: 1, windows: [{width: 1, height: 2, sills: false}], doors: [{shape: 'ROUND', porch: 'NONE'}], roofs: [cap]})], {variants: 8});
const cherry = make([mat('wood', 'cherry_wood'), mat('leaves', 'cherry_leaves')], [
  {role: 'wood', colony: {radius: 5, height: 7, trunk: 3, trunkRadius: .8, part: {role: 'leaves', mode: 'FILL', blob: {radius: 1.8, height: 1.3}}}}], {variants: 4});

const eye = side => ({role: 'eye', offset: {x: 6 * side, y: -11, z: 6}, blob: {radius: 2}, children: [{role: 'pupil', at: 0, offset: {x: side, y: 2, z: 1}, blob: {radius: 1.3}}]});
const kraken = make([mix('skin', ['warped_wart_block', 'prismarine', 'dark_prismarine'], 'SIMPLEX', .25), mat('eye', 'shroomlight'), mat('pupil', 'black_concrete')], [
  {role: 'skin', blob: {radius: 8, height: 20, depth: 3}, children: [eye(1), eye(-1)]},
  {role: 'skin', cluster: {layout: 'RING', count: 8, radius: 8, part: {blob: {radius: 3}, children: [{stem: {length: [26, 38], radius: 2.2, taper: [[0, 1], [1, .25]], pitch: 25, bend: [150, 260]}}]}}},
], {variants: 6});

const flesh = [mix('skin', ['stone', 'andesite'], 'SIMPLEX', .2), mat('nail', 'cobbled_deepslate')];
const heldHouse = make(flesh, [{role: 'skin', hand: {size: 34, pose: 'CUPPED', facing: 0}, children: [linked('hill-cottage')]}], {variants: 6});

const skyIsland = make([mix('rock', ['stone', 'andesite', 'tuff'], 'SIMPLEX', .3), mat('grass', 'grass_block'), mat('chain', 'iron_chain')], [
  {role: 'rock', offset: {y: 34}, field: {radius: 15, height: -24, erosion: .5}},
  {role: 'grass', offset: {y: 34}, blob: {radius: 14, height: 1.5, depth: 1}, children: [{offset: {x: 4, z: -3}, ...linked('hill-cottage')}, {offset: {x: -8, z: 3}, ...linked('cherry')}]},
], {variants: 6});

const spiral = (role, turns) => ({role, joined: true, stem: {length: 44, radius: 1.3, helixRadius: [[0, 5], [1, 1.5]], helixTurns: turns}});
const corkscrew = make([mat('wood', 'stripped_cherry_wood'), mat('bark', 'crimson_hyphae'), mat('leaves', 'cherry_leaves')], [
  {...spiral('wood', 2.5), children: [{role: 'leaves', blob: {radius: 9, height: 6, depth: 2, roughness: .5}}]}, spiral('bark', -2.5),
], {variants: 6});

const leg = x => ({role: 'leg', joined: true, offset: {x, y: 1, z: 1}, stem: {length: 10, radius: 1.1, pitch: 62, azimuth: 180}, children: [
  {joined: true, stem: {length: 10, radius: 1.5, pitch: 62, azimuth: 0}},
  {at: 0, branches: {count: 3, along: {from: 0, to: 0}, azimuth: 'FAN', fan: 38, pitch: 0, relative: false, part: {joined: true, stem: {length: 6, radius: .7}, children: [{role: 'claw', blob: {radius: .8}}]}}},
]});
const hut = {role: 'wall', ...building({storeys: 2, storeyHeight: 4, lean: 1, sway: .5, frames: ['TIMBER'], beamEnds: true, windows: [{width: 1, height: 2, shutters: 1}], roofs: [{shape: 'GABLE', pitch: 2, bend: 5, tilt: 2, overhang: 2}]})};
const birdHut = make([...witch, mat('leg', 'yellow_terracotta'), mat('claw', 'black_concrete')], [{...hut, offset: {y: 18}}, leg(-4), leg(4)], {variants: 6});

const witchTower = make(witch, [building({
  width: 23, depth: 23, storeys: 8, footprints: ['ROUND'], sway: 2, swell: .4, foot: 3, oriels: 1, galleries: 1, frames: ['TIMBER'], roofs: [{shape: 'WITCH_HAT', pitch: 3, bend: 10, turrets: 3, overhang: 3, ribs: 6, twist: .5}],
})], {variants: 6});

const manor = make(shroom, [
  building({width: 25, depth: 25, storeys: 4, footprints: ['ROUND'], foot: 3, galleries: 1, windows: [{width: 1, height: 2, sills: false}], doors: [{shape: 'ROUND', porch: 'NONE'}], roofs: [cap]}),
  {role: 'foundation', cluster: {layout: 'RING', count: 5, radius: 20, part: {blob: {radius: 7, height: 2, depth: 0}, children: [linked('toadstool-house')]}}},
], {variants: 6});

const deck = (x, y, z) => ({role: 'deck', offset: {x, y, z}, box: {width: 13, height: 1, depth: 13, round: true}, children: [linked('hill-cottage')]});
const treeHome = make([mat('wood', 'jungle_wood'), mat('leaves', 'jungle_leaves'), mat('deck', 'dark_oak_planks')], [
  {role: 'wood', colony: {radius: 20, height: 22, trunk: 18, trunkRadius: 3.4, points: 60, gnarl: .4, spacing: 3, hollow: .5, taper: 3, part: {role: 'leaves', mode: 'FILL', blob: {radius: [3.5, 5], height: 2.6}}}},
  deck(-9, 14, 7), deck(8, 20, 5), deck(0, 27, -8), {role: 'deck', steps: {shape: 'SPIRAL', width: 6, height: 28}},
], {variants: 6});

const floor = building({width: 13, depth: 13, storeys: 2, storeyHeight: 4, frames: ['TIMBER'], jetty: 1, oriels: 1, roofs: [{shape: 'GABLE', pitch: 1.5, bend: 2}]});
const stacked = make(timber, [floor, ...[1, 2, 3].map(i => ({...floor, offset: {x: [0, 3, -3, 1][i], y: i * 11, z: [0, -2, 1, 2][i]}, turn: i * 90, salt: i}))], {variants: 6});

const pagoda = make([
  mat('wall', 'white_terracotta'), mat('foundation', 'stone_bricks'), mat('frame', 'stripped_mangrove_log'), mat('trim', 'mangrove_planks'), mat('floor', 'dark_oak_planks'), mat('roof', 'dark_prismarine'), mat('finial', 'lightning_rod'), mat('light', 'lantern'),
], [building({
  width: 19, depth: 19, storeys: [2, 4], footprints: ['RECTANGLE', 'OCTAGON'], raised: 1, frames: ['TIMBER'], taper: 1, skirt: 2, windows: [{width: 2, height: 2, sills: false}], doors: [{width: 2, porch: 'NONE'}], roofs: [{shape: 'HIP', overhang: 3, sweep: 2, finial: 3, lanterns: true}],
})], {variants: 8});
const temple = {...pagoda, parts: [building({...pagoda.parts[0].building, width: 31, depth: 31, storeys: 8, footprints: ['OCTAGON']})], variants: 2};
const lamp = make([mat('stalk', 'mushroom_stem'), mat('cap', 'shroomlight')], [{role: 'stalk', stem: {length: 4, radius: .5}, children: [{role: 'cap', blob: {radius: 1.4, height: 1, depth: 0}}]}], {variants: 2});

const paving = (...blocks) => ({palette: blocks.map(block => ({block: 'minecraft:' + block}))});
const place = (name, more) => ({place: ['procedural/wild/' + name], ...more});
const field = (ground, plants, fence) => ({ground: paving(ground), plants: paving(...plants), planted: .6, fence: {blocks: paving(fence), gate: 1}});
const towns = {
  'toadstool-town': {maxSizeChunks: 8, layout: {town: {
    count: [14, 18], roads: 3, square: 25, squareSurface: paving('moss_block', 'podzol'), center: [place('corkscrew-tree')],
    buildings: [place('toadstool-house')], road: {surface: paving('podzol', 'coarse_dirt', 'dirt_path')}, lane: {surface: paving('podzol', 'dirt_path'), width: 3},
    furniture: [place('mushroom-lamp')], fieldCount: [3, 5], fields: [field('mycelium', ['red_mushroom', 'brown_mushroom'], 'birch_fence')],
  }}},
  'witch-fort': {maxSizeChunks: 8, layout: {themes: [{name: 'witch', materials: witch}], compound: {
    outline: 'ROUNDED', main: [place('witch-tower')], buildings: [place('bird-hut')], count: 6, spacing: 3, center: [place('kraken')], path: paving('soul_soil', 'coarse_dirt'),
    wall: {blocks: paving('deepslate_bricks', 'cracked_deepslate_bricks'), height: 9, battlements: 'SPIKED', towers: {shape: 'ROUND', width: 9, roofs: [{shape: 'WITCH_HAT', pitch: 3, bend: 4, ribs: 4}]}, moat: {width: 6, depth: 4, fluid: paving('lava')}},
  }}},
  'pagoda-city': {maxSizeChunks: 10, layout: {themes: [{name: 'pagoda', materials: pagoda.materials}], town: {
    count: [18, 22], roads: 4, square: 37, center: [place('great-pagoda')], buildings: [place('pagoda')], furniture: [place('cherry')], furnitureSpacing: 12, fieldCount: 0,
    squareSurface: paving('smooth_stone', 'polished_andesite'), road: {surface: paving('polished_andesite', 'andesite'), width: 5},
    wall: {blocks: paving('smooth_sandstone'), trim: paving('stone_bricks'), height: 8, towers: {shape: 'SQUARE', width: 9, roofs: [{shape: 'HIP', pitch: 1.5, overhang: 2, sweep: 2}]}, moat: {width: 6}},
  }}},
};

module.exports = {
  parts: {'hill-cottage': cottage, 'toadstool-house': toadstool, cherry, pagoda, 'great-pagoda': temple, 'mushroom-lamp': lamp},
  builds: {kraken, 'held-house': heldHouse, 'sky-island': skyIsland, 'corkscrew-tree': corkscrew, 'bird-hut': birdHut, 'witch-tower': witchTower, 'mushroom-manor': manor, 'tree-home': treeHome, 'stacked-homes': stacked},
  towns,
};
