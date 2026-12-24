// What the editors show for the settings that a pack leaves out.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {readFileSync} = require('node:fs');
const {pathToFileURL} = require('node:url');
const {resolve} = require('node:path');
const assert = require('node:assert/strict');

const read = name => JSON.parse(readFileSync(`build/iris/${name}.json`,'utf8'));
const iris = read('defaults');
const modes = read('options').enums.ObjectPlaceMode.map(mode=>mode.id);
const buffer = execFileSync('python3',['-c',`
import json, sys, zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as archive:
    def write(path, **values):
        archive.writestr('plain/'+path+'.json',json.dumps(values))
    write('dimensions/plain',regions=['plain'],dimensionHeight=dict(min=-32,max=256),fluidHeight=70,caveLavaHeight=20,
        caves=['plain'],hydrology=dict(enabled=True,underground=dict(cavePools=dict(deepFluid='lava')),
            fluids=[dict(name='water'),dict(name='lava')]))
    write('regions/plain',landBiomes=['plain'],shoreBiomes=['plain'],seaBiomes=['plain'])
    write('biomes/plain',generators=[dict(generator='plain')],layers=[dict(palette=[dict(block='minecraft:dirt')])])
    write('generators/plain',composite=[dict(style=dict(style='SIMPLEX'))])
    write('caves/plain',tunnel=dict(coverage=dict(style=dict(style='SIMPLEX'))),allowFluid=True,depth=dict(min=-30))
    write('caves/noise',noise=dict(enabled=True))
    write('spawners/plain',allowedLightLevels=dict(min=3),spawns=[dict(entity='cow')])
    write('entities/cow',type='COW')
    write('mods/plain',biomeObjectPlacementInjectors=[dict(biome='plain',place=[dict(place=['a'])])])
    write('procedural/plain',materials=[dict(role='main',block='minecraft:stone')],parts=[dict(stem=dict(length=6))])
`]);

async function check() {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const context = await browser.newContext({offline:true,viewport:{width:1440,height:1100}});
  const page = await context.newPage();
  page.setDefaultTimeout(7000);
  const errors = [];
  page.on('pageerror',e=>errors.push(e.message));
  const click = name => page.getByRole('button',{name,exact:true}).last().click();
  const shows = async values => {
    for (const [name,value] of Object.entries(values)) {
      const field = page.locator(`input[name="${name}"]`).last();
      await field.waitFor();
      assert.equal(Number(await field.inputValue()),value,name);
    }
  };
  const file = async path => {
    await click('Search everywhere');
    const field = page.locator('input[name="Search pack, settings and actions"]');
    await field.fill(path);
    await field.press('Enter');
    await click('Design');
  };
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    const chooser = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await chooser).setFiles({name:'plain.zip',mimeType:'application/zip',buffer});

    await file('caves/plain.json');
    const width = iris.CaveTunnel.width;
    await shows({'Tunnel width min':width.min,'Tunnel width max':width.max,'Tunnel softness':iris.CaveTunnelCoverage.softness});
    await click('Limits');
    await shows({min:-30,max:iris.CaveDepth.max});
    await click('Fluids');
    await shows({fluidLevel:70,lavaLevel:-32+20});

    // One end of a range that is left out keeps the other end of Iris.
    await file('caves/noise.json');
    const range = iris.IrisCaveProfile.verticalRange;
    await shows({min:range.min,max:range.max});
    const top = page.locator('input[name="max"]').last();
    await top.fill('200');
    await top.press('Enter');
    await click('Preview');
    await click('Design');
    await shows({min:range.min,max:200});

    await file('spawners/plain.json');
    await shows({'Light min':3,'Light max':iris.IrisRange.max});
    await file('mods/plain.json');
    await shows({'Biome 1 placement 1 chance':iris.IrisObjectPlacement.chance});

    await file('dimensions/plain.json');
    for (const tab of ['Water','Caves']) await page.getByRole('button',{name:tab,exact:true}).first().click();
    await shows({'Pool deepFluidMaxY':iris.IrisCavePools.deepFluidMaxY});

    await file('procedural/plain.json');
    await shows({Length:6});
    // Iris has no number for a curve that is left out. It is a straight line.
    assert.equal(await page.locator('input[name="Lean curve"]').inputValue(),'');
    await click('Placement');
    await click('Place #0');
    await page.getByRole('option',{name:'Plain',exact:true}).first().click();
    for (const mode of modes) await page.getByRole('button',{name:mode,exact:true}).waitFor();
    assert.deepEqual(errors,[]);
    console.log(`The settings that a pack leaves out show the defaults of Iris, with ${modes.length} placement modes.`);
  } catch (error) {
    await page.screenshot({path:'build/defaults-failed.png'});
    console.error(errors);
    throw error;
  } finally {
    await browser.close();
  }
}
check().catch(error=>{console.error(error);process.exitCode=1;});
