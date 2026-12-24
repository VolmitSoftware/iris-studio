// The programs that scenes/70-server.cjs needs beside the browser: the desktop app and a Paper server with Iris.
const {execFile, spawn} = require('node:child_process');
const fs = require('node:fs');
const {dirname, join, resolve} = require('node:path');
const {promisify} = require('node:util');

const root = resolve(__dirname, '../..');
const pictures = join(root, 'build/film-desktop');
const pack = 'pine-coast', saved = join(pictures, 'packs', pack + '.zip');
const ports = {game: 25671, studio: 25672};
const pause = ms => new Promise(done => setTimeout(done, ms));

async function until(done, what, seconds = 60) {
  for (const end = Date.now() + seconds * 1000; ;) {
    const found = await done();
    if (found) return found;
    if (Date.now() > end) throw new Error(`Still waiting for ${what}`);
    await pause(200);
  }
}

// The desktop app

/** Draws the scenes of desktop/film.dart, all or those named. */
function draw(names = []) {
  const engine = fs.readFileSync(join(root, 'build/engine-path'), 'utf8').trim();
  return new Promise((done, fail) => {
    const child = spawn('flutter', ['test', '--no-pub', '--timeout', '20m', 'film.dart'], {
      cwd: join(root, 'desktop'), stdio: 'inherit',
      env: {...process.env, IRIS_STUDIO_ENGINE: engine, IRIS_FILM_SCENES: names.join(' ')},
    });
    child.on('error', fail);
    child.on('exit', code => code === 0 ? done() : fail(new Error('The desktop app was not drawn')));
  });
}

/** Lets the desktop app share its engine and gives the code for the browser. */
async function share() {
  const file = join(pictures, 'share/code');
  fs.rmSync(dirname(file), {recursive: true, force: true});
  const app = draw(['share']);
  return Promise.race([
    until(() => fs.existsSync(file) && fs.readFileSync(file, 'utf8'), 'the desktop app', 300),
    app.then(() => { throw new Error('The desktop app ended too early'); }),
  ]);
}

function unshare() { fs.writeFileSync(join(pictures, 'share/end'), ''); }

// The server

/** The folder of the Multiplexor: IRIS_MULTIPLEXOR, or ServerMultiplexor in a folder above this one. */
function workspace() {
  if (process.env.IRIS_MULTIPLEXOR) return resolve(process.env.IRIS_MULTIPLEXOR);
  for (let folder = root; ; folder = dirname(folder)) {
    if (fs.existsSync(join(folder, 'ServerMultiplexor/multiplexor'))) return join(folder, 'ServerMultiplexor');
    if (folder === dirname(folder)) throw new Error('Name the folder of the Multiplexor in IRIS_MULTIPLEXOR');
  }
}

const minecraft = () => /minecraftVersion = '([^']+)'/.exec(fs.readFileSync(join(root, 'app/lib/iris_release.dart'), 'utf8'))[1];
const instance = () => `iris-studio-pairing-paper-${minecraft().replaceAll('.', '-')}`;

async function multiplexor(...args) {
  const {stdout} = await promisify(execFile)('./multiplexor', args, {cwd: workspace(), maxBuffer: 1 << 26});
  return stdout.trim();
}

const type = command => multiplexor('runtime', 'command', instance(), ...command.split(' '));
const plugin = async () => join(await multiplexor('instance', 'path', instance()), 'plugins/Iris');

/** Waits for a line that the server writes from now on. */
async function logged(what, work, seconds) {
  const log = join(await multiplexor('instance', 'path', instance()), 'logs/latest.log');
  const read = () => fs.existsSync(log) ? fs.readFileSync(log, 'utf8').replace(/\x1b\[[\d;]*m/g, '') : '';
  const before = read().length;
  await work();
  await until(() => what.test(read().slice(before)), what, seconds);
}

async function start() {
  const name = instance();
  if (!fs.existsSync(saved)) throw new Error('Run draw first. It makes the pack of the server');
  if ((await multiplexor('instance', 'list')).split('\n').includes(name)) throw new Error(`${name} exists. Stop it first`);
  await multiplexor('server', 'create', name, '--type', 'paper', '--mc', minecraft(), '--isolated', '--artifact', 'iris.jar');
  await multiplexor('instance', 'port', name, String(ports.game));
  const iris = await plugin();
  fs.mkdirSync(iris, {recursive: true});
  fs.writeFileSync(join(iris, 'iris.json'), JSON.stringify({studio: {editor: {port: ports.studio}}}));
  await fresh();
  await logged(/Done \(/, () => multiplexor('runtime', 'start', name, '--no-console'), 180);
  await logged(/Successfully created your world/, () => type(`iris create name=${pack.replace('-', '_')} type=${pack} seed=1337`), 180);
  console.log(`${name} runs on port ${ports.game} and answers Studio on port ${ports.studio}`);
}

/** Stops the server through its console and deletes it. */
async function stop() {
  const name = instance();
  const running = async () => /^state:\s+running/m.test(await multiplexor('runtime', 'status', name));
  if (await running()) await type('stop');
  await until(async () => !await running(), 'the server to stop');
  await multiplexor('instance', 'delete', name);
}

/** Puts the pack on the server as the desktop app saved it. */
async function fresh() {
  const packs = join(await plugin(), 'packs');
  fs.rmSync(join(packs, pack), {recursive: true, force: true});
  fs.rmSync(join(packs, '.backups'), {recursive: true, force: true});
  fs.mkdirSync(packs, {recursive: true});
  await promisify(execFile)('unzip', ['-q', saved, '-d', packs]);
}

/** Restores the pack and gives a pairing code for it. */
async function code(options) {
  await fresh();
  const iris = await plugin();
  const codes = () => fs.readdirSync(iris).filter(file => file.endsWith('.pair')).map(file => join(iris, file));
  for (const old of codes()) fs.rmSync(old);
  await type(`iris studio editor pack=${pack} ${options}`);
  return until(() => codes().map(file => fs.readFileSync(file, 'utf8').trim())[0], 'the code');
}

/** What another author does to the pack while Studio has it open. */
async function change() {
  const biomes = join(await plugin(), 'packs', pack, 'biomes/frozen');
  for (const [name, edit] of Object.entries({
    'tundra-winter': biome => { biome.generators[0].max = 120; },
    'ice-spikes': biome => { biome.rarity = 3; },
    hills: biome => { biome.generators[0].max = 60; },
  })) {
    const file = join(biomes, name + '.json'), biome = JSON.parse(fs.readFileSync(file, 'utf8'));
    edit(biome);
    fs.writeFileSync(file, JSON.stringify(biome));
  }
}

const pregen = options => type(`iris pregen start ${options}`);
const stopPregen = () => type('iris pregen stop');

module.exports = {pictures, share, unshare, code, change, pregen, stopPregen};

/** node apps.cjs draw [scene ...] | start | stop */
if (require.main === module) {
  const [what, ...names] = process.argv.slice(2);
  const work = {draw: () => draw(names), start, stop}[what];
  if (!work) throw new Error('Use draw, start or stop');
  work().catch(error => { console.error(error.message); process.exitCode = 1; });
}
