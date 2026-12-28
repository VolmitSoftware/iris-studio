// The programs that scenes/70-server.cjs needs beside the browser: the desktop app and a Purpur server with Iris.
const {execFile, spawn} = require('node:child_process');
const fs = require('node:fs');
const {dirname, join, resolve} = require('node:path');
const {promisify} = require('node:util');

const root = resolve(__dirname, '../..');
const pictures = join(root, 'build/film-desktop');
const pack = 'pine-coast', server = 'Survival', saved = join(pictures, 'packs', pack + '.zip');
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
const instance = () => `iris-studio-pairing-purpur-${minecraft().replaceAll('.', '-')}`;

async function multiplexor(...args) {
  const {stdout} = await promisify(execFile)('./multiplexor', args, {cwd: workspace(), maxBuffer: 1 << 26});
  return stdout.trim();
}

const type = command => multiplexor('runtime', 'command', instance(), ...command.split(' '));
const plugin = async () => join(await multiplexor('instance', 'path', instance()), 'plugins/Iris');

const latest = async () => join(await multiplexor('instance', 'path', instance()), 'logs/latest.log');

/** Waits for a line that the server writes from now on, and gives what it found there. */
async function logged(what, work, seconds) {
  const log = await latest();
  const read = () => fs.existsSync(log) ? fs.readFileSync(log, 'utf8').replace(/\x1b\[[\d;]*m/g, '') : '';
  const before = read().length;
  await work();
  return until(() => what.exec(read().slice(before)), what, seconds);
}

async function start() {
  const name = instance();
  if (!fs.existsSync(saved)) throw new Error('Run draw first. It makes the pack of the server');
  if ((await multiplexor('instance', 'list')).split('\n').includes(name)) throw new Error(`${name} exists. Stop it first`);
  const jar = process.env.IRIS_JAR;
  if (jar && !fs.existsSync(jar)) throw new Error(`There is no ${jar}`);
  await multiplexor('server', 'create', name, '--type', 'purpur', '--mc', minecraft(), '--isolated', ...jar ? [] : ['--artifact', 'iris.jar']);
  await multiplexor('instance', 'port', name, String(ports.game));
  const iris = await plugin();
  fs.mkdirSync(iris, {recursive: true});
  if (jar) fs.copyFileSync(jar, join(dirname(iris), 'iris.jar'));
  // Without the relay, the link has the address of this computer.
  fs.writeFileSync(join(iris, 'iris.json'), JSON.stringify({editor: {serverName: server, port: ports.studio, relayEnabled: false}}));
  await fresh();
  await resume();
  await logged(/Successfully created your world/, () => type(`iris create name=${pack.replace('-', '_')} type=${pack} seed=1337`), 180);
  console.log(`${name} runs on port ${ports.game} and answers Studio on port ${ports.studio}`);
}

const running = async () => /^state:\s+running/m.test(await multiplexor('runtime', 'status', instance()));

/** Stops the server through its console. */
async function pauseServer() {
  if (await running()) await type('stop');
  await until(async () => !await running(), 'the server to stop');
}

/** Starts the server, with the worlds and pairings that it has. */
async function resume() {
  fs.rmSync(await latest(), {force: true});
  await logged(/Done \(/, () => multiplexor('runtime', 'start', instance(), '--no-console'), 180);
}

/** Stops the server and deletes it. */
async function stop() {
  await pauseServer();
  await multiplexor('instance', 'delete', instance());
}

/** Puts the pack on the server as the desktop app saved it. */
async function fresh() {
  const packs = join(await plugin(), 'packs');
  fs.rmSync(join(packs, pack), {recursive: true, force: true});
  fs.rmSync(join(packs, '.backups'), {recursive: true, force: true});
  fs.mkdirSync(packs, {recursive: true});
  await promisify(execFile)('unzip', ['-q', saved, '-d', packs]);
}

/** Restores the pack and gives a pairing link for it. */
async function link() {
  await fresh();
  const [, url] = await logged(/Link ready\. Open it within \d+ minutes: (\S+)/, () => type(`iris editor pair pack=${pack}`), 30);
  return url;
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

module.exports = {pictures, server, share, unshare, link, change, pregen, stopPregen, pauseServer, resume};

/** node apps.cjs draw [scene ...] | start | stop */
if (require.main === module) {
  const [what, ...names] = process.argv.slice(2);
  const work = {draw: () => draw(names), start, stop}[what];
  if (!work) throw new Error('Use draw, start or stop');
  work().catch(error => { console.error(error.message); process.exitCode = 1; });
}
