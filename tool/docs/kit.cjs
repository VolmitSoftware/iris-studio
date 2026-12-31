// What the scenes about objects and recipes share: finding things in Pack, projects with files of our own, and recipes in short form.
const {inflateRawSync} = require('node:zlib');
const fs = require('node:fs'), {tmpdir} = require('node:os'), {join} = require('node:path');
const canvas = app => app.locator('canvas').first();
const input = label => app => app.locator(`input[name="${label}"], input[aria-label="${label}"]`).first();
const inDialog = label => app => app.getByLabel(label, {exact: true}).last();
const option = (s, text) => s.click(app => app.getByRole('option').filter({hasText: text}).first());
/** Waits for the picture. The film shows the first second of it. */
const settle = async (s, seconds = .8) => {
  const busy = () => s.frame.evaluate(() => /Drawing |Planning water|Partial coverage|so far|Updating…|Refining…|Loading terrain|\/ 1,024 chunks/.test(document.body.innerText));
  await s.wait(.3);
  for (let i = 0; i < 4 && await busy(); i++) await s.wait(.2);
  if (await busy()) await s.cut(async () => { for (let i = 0; i < 200 && await busy(); i++) await s.wait(.2); });
  await s.quiet();
  await s.wait(seconds);
};
/** Where an entry of the list on the left is. */
const row = async (s, name) => {
  for (let i = 0; i < 80; i++, await s.wait(.1)) {
    for (const item of await s.app.getByRole('button', {name, exact: true}).all()) {
      const box = await s.box(item).catch(() => undefined);
      if (!box || box.width < 2 || box.x > 200) continue;
      await item.scrollIntoViewIfNeeded().catch(() => {});
      return s.box(item);
    }
  }
  throw new Error(`The list has no ${name}`);
};
/** Shows the kinds of the pack, or the entries of one. */
const list = async (s, kind) => {
  await s.click('Pack', {after: .3});
  while (await s.has('Back to Pack')) await s.click('Back to Pack', {after: .3});
  if (kind) await s.click(await row(s, kind), {after: .3});
};
/** Searches for an entry that is too far down in the list. */
const seek = async (s, entry) => {
  await s.quiet();
  await s.wait(.4);
  if (!await s.app.getByRole('button', {name: 'Open ' + entry, exact: true}).count()) await s.app.locator('input[placeholder^="Search "]').first().fill(entry);
};
/** Opens an entry of the pack on one of its tabs, or its editor on one of the editor's tabs. */
const open = async (s, kind, entry, tab, page = 'Design') => {
  await list(s, kind);
  if (entry) {
    await seek(s, entry);
    await s.click(await row(s, 'Open ' + entry), {after: .3});
  }
  await s.quiet();
  await alone(s, entry);
  await s.click(page, {after: .3});
  if (tab) await s.click(tab, {after: .3});
  await settle(s, .5);
};
/** Closes the other open entries, so that the row of tabs goes away. */
const alone = async (s, entry) => {
  for (;;) {
    const tabs = await s.app.getByRole('button', {name: /^Close [A-Z][a-z]+ ./}).all();
    if (tabs.length < 2) break;
    const names = await Promise.all(tabs.map(tab => tab.getAttribute('aria-label')));
    await tabs[Math.max(0, names.findIndex(name => !entry || !name.endsWith(' ' + entry)))].click();
    await s.wait(.3);
  }
};
const view = async (s, name) => {
  await s.click('Views', {after: .3});
  await s.click(await row(s, name), {after: .3});
  await settle(s);
};
/** The space that several things take up together. */
const around = async (s, ...targets) => {
  const boxes = [];
  for (const target of targets) boxes.push(await s.area(target));
  const x = Math.min(...boxes.map(box => box.x)), y = Math.min(...boxes.map(box => box.y));
  return {x, y, width: Math.max(...boxes.map(box => box.x + box.width)) - x, height: Math.max(...boxes.map(box => box.y + box.height)) - y};
};
/** Saves the open model from the Download menu of its picture. */
const download = async (s, kind) => {
  await (await s.find('Download')).click();
  const saved = s.page.waitForEvent('download');
  await (await s.find(app => app.getByRole('menuitem', {name: kind, exact: true}))).click();
  return saved;
};

const crc = data => {
  let sum = -1;
  for (const byte of data) {
    sum ^= byte;
    for (let i = 0; i < 8; i++) sum = sum >>> 1 ^ (sum & 1 ? 0xedb88320 : 0);
  }
  return ~sum >>> 0;
};
const unzip = zip => {
  const files = {}, end = zip.lastIndexOf(Buffer.from('PK\x05\x06', 'latin1'));
  for (let i = 0, at = zip.readUInt32LE(end + 16); i < zip.readUInt16LE(end + 10); i++) {
    const size = zip.readUInt32LE(at + 20), nameSize = zip.readUInt16LE(at + 28), head = zip.readUInt32LE(at + 42);
    const start = head + 30 + zip.readUInt16LE(head + 26) + zip.readUInt16LE(head + 28), data = zip.subarray(start, start + size);
    const file = zip.toString('utf8', at + 46, at + 46 + nameSize);
    if (!file.endsWith('/')) files[file] = zip.readUInt16LE(at + 10) === 8 ? inflateRawSync(data) : Buffer.from(data);
    at += 46 + nameSize + zip.readUInt16LE(at + 30) + zip.readUInt16LE(at + 32);
  }
  return files;
};
const zipOf = files => {
  const local = [], central = [];
  let at = 0;
  for (const [file, data] of Object.entries(files)) {
    const path = Buffer.from(file), head = Buffer.alloc(30), entry = Buffer.alloc(46), sum = crc(data);
    head.writeUInt32LE(0x04034b50, 0); head.writeUInt16LE(20, 4); head.writeUInt16LE(0x21, 12);
    head.writeUInt32LE(sum, 14); head.writeUInt32LE(data.length, 18); head.writeUInt32LE(data.length, 22); head.writeUInt16LE(path.length, 26);
    entry.writeUInt32LE(0x02014b50, 0); entry.writeUInt16LE(20, 4); entry.writeUInt16LE(20, 6); entry.writeUInt16LE(0x21, 14);
    entry.writeUInt32LE(sum, 16); entry.writeUInt32LE(data.length, 20); entry.writeUInt32LE(data.length, 24); entry.writeUInt16LE(path.length, 28); entry.writeUInt32LE(at, 42);
    local.push(head, path, data); central.push(entry, path);
    at += head.length + path.length + data.length;
  }
  const list = Buffer.concat(central), end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(central.length / 2, 8); end.writeUInt16LE(central.length / 2, 10);
  end.writeUInt32LE(list.length, 12); end.writeUInt32LE(at, 16);
  return Buffer.concat([...local, list, end]);
};
/** Opens a project of a template with some of its files changed, off camera. Edits are JSON values, functions of the old JSON or null. */
const prepare = async (s, template, edits) => {
  await s.create(template, 'Amber Hills');
  await (await s.find('Export dimension')).click();
  const button = await s.find('Save ZIP');
  const [saved] = await Promise.all([s.page.waitForEvent('download'), button.click()]);
  const folder = fs.mkdtempSync(join(tmpdir(), 'pack-')), path = join(folder, 'amber-hills.zip');
  await saved.saveAs(path);
  const files = unzip(fs.readFileSync(path)), root = Object.keys(files).find(file => file.includes('dimensions/')).split('dimensions/')[0];
  for (const [file, edit] of Object.entries(edits)) {
    if (edit === null) delete files[root + file];
    else if (Buffer.isBuffer(edit)) files[root + file] = edit;
    else {
      const old = files[root + file] && JSON.parse(files[root + file]);
      files[root + file] = Buffer.from(JSON.stringify(typeof edit === 'function' ? edit(old) ?? old : edit, null, 2));
    }
  }
  fs.writeFileSync(path, zipOf(files));
  await s.load(path);
  fs.rmSync(folder, {recursive: true, force: true});
};
const mat = (role, block, more) => ({role, block: 'minecraft:' + block, ...more});
const mix = (role, blocks, style, zoom, more) => ({role, palette: {style: {style}, zoom, palette: blocks.map(block => ({block: 'minecraft:' + block}))}, ...more});
const make = (materials, parts, more) => ({variants: 1, seed: 1337, materials, parts, ...more});
/** Keeps a picture of a model without the space around it, in a box of a size when there are several side by side. */
const frame = async (s, id, picture, size) => {
  const sharp = require('sharp'), file = join(s.out, id + '.webp');
  fs.mkdirSync(join(file, '..'), {recursive: true});
  const trimmed = await sharp(picture).trim({threshold: 6}).toBuffer();
  const fitted = size ? await sharp(trimmed).resize({...size, fit: 'contain', background: '#1a1c1d'}).toBuffer() : trimmed;
  await sharp(fitted).extend({top: 26, bottom: 26, left: 26, right: 26, background: '#1a1c1d'}).flatten({background: '#1a1c1d'}).webp({quality: 88, effort: 6}).toFile(file);
  s.stills.push({name: id, labels: []});
};
/** Keeps the model in the preview as a picture. */
const portrait = async (s, id, size) => frame(s, id, await (await download(s, 'Picture')).path(), size);
/** Takes a block in the block picker. */
const pick = async (s, block) => {
  await s.type('Find a block', block, {pace: .05});
  await s.wait(.6);
  await s.click(app => app.getByRole('button', {name: block, exact: true}).first());
  await s.wait(.3);
  await s.click('Use block');
  await s.quiet();
};
/** Selects a part in the hierarchy. */
const part = (s, key) => s.click('Select ' + key);
const amount = async (s, field, value) => { await s.type(field, value, {enter: true}); await s.quiet(); };
/** Chooses what a new entry starts with. */
const start = async (s, choice) => {
  await s.click('Choose start', {after: .5});
  await option(s, choice);
  await s.wait(.3);
};

module.exports = {canvas, input, inDialog, option, settle, row, list, seek, open, alone, view, around, download, crc, unzip, zipOf, prepare, mat, mix, make, frame, portrait, pick, part, amount, start};
