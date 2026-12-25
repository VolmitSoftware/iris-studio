// Exercises the shipped file runtime with networking disabled.
const {chromium}=require('playwright');
const {execFileSync}=require('node:child_process');
const {resolve}=require('node:path');
const {pathToFileURL}=require('node:url');
const assert=require('node:assert/strict');
const openDesign=require('./open-design.cjs');
const {picture,readPicture,changed}=require('./pixels.cjs');

const buffer=execFileSync('python3',['-c',`
import json,sys,zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as pack:
    def write(name,value): pack.writestr('crossroads/'+name+'.json',json.dumps(value))
    write('dimensions/crossroads',dict(name='Crossroads',regions=['fields'],structures=[dict(structures=['farm'],spacing=12,separation=4)]))
    write('regions/fields',dict(name='Fields',landBiomes=['hills']))
    write('biomes/hills',dict(name='Rolling hills',derivative='minecraft:plains',layers=[dict(palette=[dict(block='minecraft:grass_block')]),dict(palette=[dict(block='minecraft:dirt')],minHeight=3,maxHeight=4)]))
    write('structures/farm',dict(layout=dict(site=dict(center=[dict(place=['procedural/barn'])]))))
    write('procedural/barn',dict(variants=4,params=[dict(name='long',value=dict(min=9,max=17))],materials=[dict(role='wall',block='minecraft:oak_planks'),dict(role='roof',block='minecraft:spruce_planks')],
        parts=[dict(building=dict(width=7,depth=dict(param='long')))]))
`]);

async function check(){
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  const page=await browser.newPage({offline:true,viewport:{width:1500,height:960}});
  const errors=[];
  const watch=p=>{ p.setDefaultTimeout(7000); p.on('pageerror',e=>errors.push(e.message)); };
  watch(page);
  const button=(name,p=page)=>p.getByRole('button',{name,exact:true}).first();
  const click=(name,p)=>button(name,p).click();
  const canvas=(name,p=page)=>p.locator('[aria-label="'+name+'"] canvas').first();
  const pixels=(name,p)=>canvas(name,p).evaluate(c=>c.toDataURL());
  const shot=(name,p=page)=>p.screenshot({path:'build/authoring-'+name+'.png'});
  // A model turns on for a few frames, so wait for a new picture that has come to rest.
  const redrawn=async (name,old,p=page)=>{
    for(let last=old,left=100;left;left--) {
      const now=await pixels(name,p);
      if(now!==old && now===last) return now;
      last=now;
      await p.waitForTimeout(60);
    }
    throw Error(name+' did not change');
  };
  const pop=async ()=>{
    const opened=page.waitForEvent('popup');
    await click('Pop out Preview');
    const win=await opened;
    watch(win);
    await button('Dock Preview',win).waitFor();
    return win;
  };
  async function rotate(name,p=page){
    const c=canvas(name,p);
    await c.waitFor();
    await c.scrollIntoViewIfNeeded();
    const original=await pixels(name,p);
    const area=await c.boundingBox();
    const x=area.x+area.width/2,y=area.y+area.height/2;
    await p.mouse.move(x,y);
    await p.mouse.down({button:'right'});
    await p.mouse.move(x+39,y-21,{steps:8});
    await p.mouse.up({button:'right'});
    await redrawn(name,original,p);
    for(const axis of ['X','Z']) {
      await p.getByRole('slider',{name:axis+' range',exact:true}).first().waitFor();
    }
  }
  try{
    await page.goto(pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/preview','index.html')).href);
    const file=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await file).setFiles({name:'crossroads.zip',mimeType:'application/zip',buffer});
    await openDesign(page,'Biomes','Rolling hills','Materials');
    const palette='Palette cross-section';
    await rotate(palette);
    const before=await pixels(palette);
    const win=await pop();
    assert.equal((await pixels(palette,win))===before,true,'Palette lost its view after detaching');
    await click('Material templates');
    await click('Replace with Forest floor');
    const after=await redrawn(palette,before,win);
    await shot('palette',win);
    await openDesign(page,'Building parts','Barn');
    const name='Procedural preview';
    await rotate(name);
    const first=await pixels(name);
    await click('Variant 1');
    await redrawn(name,first);
    await shot('recipe');
    const recipe=await pop();
    const sample='Preview of Building part Barn';
    const snapshot=await pixels(sample,recipe);
    await click('Next sample',recipe);
    await redrawn(sample,snapshot,recipe);
    assert.equal((await pixels(palette,win))===after,true,'The other window changed');
    await shot('recipe-window',recipe);
    await openDesign(page,'Structures','Farm');
    await click('Placement');
    const field=page.getByRole('img',{name:'Structure distribution',exact:true}).first();
    await field.waitFor();
    await field.scrollIntoViewIfNeeded();
    const box=await field.boundingBox();
    const x=box.x+box.width*.3, y=box.y+box.height*.3;
    await page.mouse.move(x,y);
    await page.mouse.down();
    await page.mouse.move(x+box.width*.3,y+box.height*.35,{steps:5});
    await page.mouse.up();
    await page.getByText(/Selection.*candidate/).first().waitFor();
    await shot('placements');
    await page.mouse.click(x,y,{button:'right'});
    await page.getByText(/Selection.*candidate/).first().waitFor({state:'hidden'});
    const samples=picture(page,'Structure distribution field').first();
    const wide=await readPicture(samples);
    await page.mouse.wheel(0,-190);
    await changed(samples,wide);
    await button('View in 3D').waitFor();
    await click('Dock Preview',recipe);
    await click('Dock Preview',win);
    assert.deepEqual(errors,[]);
    console.log('Verified independent model views, free orbit, material edits, recipe samples and the placement map.');
  } catch(error){
    await shot('error');
    console.error(errors,(await page.locator('body').innerText()).slice(-1300));
    throw error;
  } finally {await browser.close();}
}
check().catch(error=>{console.error(error);process.exitCode=1;});
