// Start a structure from saved objects, set the doors and markers of one of them, and see what Iris refused.
const {chromium} = require('playwright');
const {execFileSync} = require('node:child_process');
const {resolve} = require('node:path');
const {pathToFileURL} = require('node:url');
const assert = require('node:assert/strict');

const buffer = execFileSync('python3',['-c',`
import json,sys,zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as pack:
    def write(name,value): pack.writestr('hills/'+name+'.json',json.dumps(value))
    write('dimensions/hills',dict(name='Hills',regions=['plains']))
    write('regions/plains',dict(name='Plains',landBiomes=['meadow']))
    write('biomes/meadow',dict(name='Meadow',derivative='minecraft:plains'))
    write('markers/guard',dict(spawners=[]))
    write('markers/smith',dict(spawners=[]))
`]);

/** Two rooms in a row, one of them half a floor lower, and what did not fit between them. */
const plan = {
  replay:{outcome:'COMPLETE · 2 pieces',refusals:[
    {placed:1,key:'my-vaults/hall',reason:'Overlaps another piece',door:{x:0,y:1,z:-2,side:'NORTH',kind:'door',width:3,height:2},
      bounds:{minX:-3,minY:0,minZ:-14,maxX:3,maxY:5,maxZ:-3}},
    {placed:1,key:'my-vaults/vault',reason:'Outside its zone'},
  ],steps:[0,-6].map(z=>({key:'my-vaults/cell',bounds:{minX:-2,minY:z/3,minZ:z-2,maxX:2,maxY:z/3+3,maxZ:z+2}}))},
  transforms:[0,-6].map(z=>({x:0,y:z/3,z,north:'NORTH_NEGATIVE_Z',object:'my-vaults/cell',drawn:false,model:0})),
  models:[{palette:['minecraft:stone_bricks'],voxels:[...Array(25).keys()].flatMap(i=>[i%5-2,0,Math.floor(i/5)-2,0])}],
  floors:[0,-2],ground:{palette:[],voxels:[]},land:{palette:[],voxels:[]},
};

async function check(width) {
  const browser = await chromium.launch({executablePath:process.env.BROWSER});
  const page = await browser.newPage({viewport:{width,height:width < 500 ? 844 : 1000}});
  page.setDefaultTimeout(8000);
  const errors = [], trace = [];
  page.on('pageerror',error=>errors.push(error.message));
  // A paired desktop that only exists here. No port is opened.
  await page.route('**/*',async route=>{
    const request = route.request();
    if (/^(file|blob):/.test(request.url())) return route.continue();
    if (!request.url().endsWith('/iris/v1/preview')) return route.abort();
    const headers = {'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'*'};
    if (request.method() !== 'POST') return route.fulfill({status:204,headers});
    const body = request.postDataJSON();
    if (body.project) return route.fulfill({headers,json:{maps:true,tools:true,regions:false,token:'A'.repeat(43),
      expires:new Date(Date.now()+3600_000).toISOString()}});
    return route.fulfill({headers,json:body.stop ? {} : {request:body,result:plan}}).catch(()=>{});
  });
  const button = name => page.getByRole('button',{name,exact:true}).or(page.getByRole('option',{name,exact:true}));
  const click = async name => {
    trace.push(name);
    await button(name).last().click();
  };
  const enter = async (name,value) => {
    trace.push(`${name} = ${value}`);
    const field = page.locator(`input[name="${name}"]`).last();
    await field.fill(value);
    await field.press('Enter');
  };
  const find = async path => {
    await click('Search everywhere');
    await enter('Search pack, settings and actions',path);
  };
  const shot = async name => {
    await page.waitForTimeout(600);
    assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),`${name} is wider than ${width} px`);
    await page.screenshot({path:`build/doors-${name}-${width}.png`});
  };
  const doors = () => page.getByRole('button',{name:/^Door \d+$/}).count();
  try {
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href);
    const chooser = page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await chooser).setFiles({name:'hills.zip',mimeType:'application/zip',buffer});

    // A template brings its objects with their doors, and they are sketched as they join.
    await find('dimensions/hills.json');
    if (width < 500) await click('Toggle sidebar');
    await click('Pack');
    if (await button('Back to Pack').count()) await click('Back to Pack');
    await click('New');
    await click('Structure');
    await click('Choose start');
    for (const name of ['Assembly','Cloister','Keep over crypts']) await button(name).last().waitFor();
    await shot('templates');
    await click('Sunken vaults');
    await page.getByLabel('Name',{exact:true}).last().fill('My vaults');
    await click('Create');
    await page.getByText('My vaults',{exact:true}).first().waitFor();
    await page.locator('img[alt="Assembly"]').waitFor();
    await shot('sketch');

    await find('objects/my-vaults/hall.iob');
    await click('Design');
    await button('Door 2').first().waitFor();
    const before = await doors();
    assert(before > 1,'The hall came without its doors');
    await shot('object');
    // A click on a wall sets a door there.
    await click('Add door');
    const picture = await page.locator('canvas').last().boundingBox();
    await page.mouse.click(picture.x+picture.width*.62,picture.y+picture.height*.62);
    await button(`Door ${before+1}`).last().waitFor();
    const door = `Door ${before+1} `;
    await enter(door+'width','2');
    await enter(door+'height','3');
    await enter(door+'kind','gate');
    await enter(door+'x','40');
    await page.getByText(/^Lies outside the object/).waitFor();
    await shot('problem');
    await click('Undo');
    await page.getByText(/^Lies outside the object/).waitFor({state:'detached'});
    // A side does without the picture.
    await click('Move');
    await button('Cancel').waitFor();
    await page.keyboard.press('Escape');
    await button('Cancel').waitFor({state:'detached'});
    await click('Move');
    await button('West').first().click();
    assert.equal(await page.locator(`input[name="${door}x"]`).inputValue(),'0');
    // Where it leads to: its own kind, nothing, or kinds by name.
    await click('Nothing');
    await page.getByText('gate  ›  Nothing',{exact:true}).waitFor();
    await click('Add kind');
    await page.getByRole('combobox').or(page.locator('input[name="Search leads to"]')).last().fill('cellar');
    await click('Use cellar');
    await page.getByText('gate  ›  cellar',{exact:true}).waitFor();
    await shot('kinds');
    await click('Remove cellar');
    await page.getByText('gate  ›  cellar',{exact:true}).waitFor({state:'detached'});
    // A door in the roof may turn what stands on it.
    assert.equal(await page.getByText('Turns freely',{exact:true}).count(),0);
    await button('Up').first().click();
    await page.getByText('Turns freely',{exact:true}).waitFor();
    await shot('roof');
    await click('Delete door');
    assert.equal(await doors(),before);

    // The first marker asks which one it is, and the next is the same.
    const markers = () => page.getByRole('button',{name:/^Marker \d+$/}).count();
    const spot = async (across,down) => {
      await page.locator('canvas').last().scrollIntoViewIfNeeded();
      const box = await page.locator('canvas').last().boundingBox();
      await page.mouse.click(box.x+box.width*across,box.y+box.height*down);
    };
    await click('Add marker');
    await spot(.4,.6);
    await click('Guard');
    await button('Marker 1').last().waitFor();
    await click('Add marker');
    await spot(.62,.5);
    await button('Marker 2').last().waitFor();
    await enter('Marker 2 y','40');
    await page.getByText(/^Lies outside the object/).waitFor();
    await click('Undo');
    await click('Choose marker 2');
    await click('Smith');
    await page.getByText('2  ·  Smith',{exact:true}).waitFor();
    await shot('markers');
    await click('Move');
    await spot(.45,.5);
    await button('Cancel').waitFor({state:'detached'});
    await click('Delete marker');
    assert.equal(await markers(),1);
    await click('Marker 1');
    await click('Delete marker');
    assert.equal(await markers(),0);

    // The doors are a part of the object, so no list has their file.
    await click('Search everywhere');
    const search = page.locator('input[name="Search pack, settings and actions"]').last();
    await search.fill('hall');
    // The object and its place in the layout.
    await page.getByText(/^2 matches/).waitFor();
    await page.keyboard.press('Escape');
    // The last door takes the file with it, and one step back brings both again.
    for (let left=before;left>0;left--) {
      await click('Door 1');
      await click('Delete door');
    }
    assert.equal(await doors(),0);
    await click('Undo');
    await button('Door 1').last().waitFor();
    await click('Undo');
    await button('Door 2').last().waitFor();

    await click('Show in Views');
    await button('Edit in Pack').waitFor();
    await click('Door 1');
    assert.equal(await button('Add door').count(),0,'The view changes doors');
    assert.equal(await button('Delete door').count(),0,'The view changes doors');
    await shot('view');

    if (width < 500) await click('Toggle sidebar');
    await click('Iris');
    await click('Connection');
    await page.getByLabel('Preview code',{exact:true}).last().fill('IRP1.41739.'+'A'.repeat(43));
    await click('Connect preview');
    await find('structures/my-vaults.json');
    await click('Design');
    await button('Assemble').waitFor();
    await page.getByText('Refused',{exact:true}).waitFor();
    await shot('refused');
    await click('Start');
    await page.getByText('Refused here',{exact:true}).waitFor();
    await page.locator('canvas').last().scrollIntoViewIfNeeded();
    const look = () => page.locator('canvas').last().evaluate(node=>node.toDataURL());
    await page.waitForTimeout(1200);
    const plain = await look();
    await click('Hall  ·  Overlaps another piece');
    await page.waitForTimeout(1200);
    assert.notEqual(await look(),plain,'The refused hall has no outline');
    await shot('outline');
    await click('Footprint');
    await shot('plan');
    await button('Level 2').waitFor();
    await click('Side');
    await button('Level 2').waitFor({state:'detached'});
    await shot('side');
    await click('Next');
    await page.getByText('Refused',{exact:true}).waitFor();
    assert.equal(await page.getByText('Refused here',{exact:true}).count(),0);
    assert.deepEqual(errors,[]);
  } catch (error) {
    await page.screenshot({path:`build/doors-failed-${width}.png`});
    console.error(trace.slice(-6),errors);
    throw error;
  } finally {
    await browser.close();
  }
}
(async () => {
  for (const width of [1500,390]) await check(width);
  console.log('Doors and markers are set on an object, and a plan shows what was refused, at 1500 and 390 px.');
})().catch(error=>{console.error(error);process.exitCode=1;});
