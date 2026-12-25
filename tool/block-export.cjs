// Saves the blocks of an object, a structure, an editor and a cut of the 3D world, and reads the files again.
const {chromium}=require('playwright');
const {execFileSync}=require('node:child_process');
const {readFileSync}=require('node:fs');
const {resolve}=require('node:path');
const {pathToFileURL}=require('node:url');
const {gunzipSync}=require('node:zlib');
const assert=require('node:assert/strict');
const openDesign=require('./open-design.cjs');
const saveView=require('./save-view.cjs');

const home=pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href;

// A hut with a chest that has loot, and a structure of two huts.
const hut=(()=>{
  const text=value=>[value.length>>8,value.length&255,...Buffer.from(value)];
  const short=value=>[value>>8&255,value&255], int=value=>[...short(value>>16),...short(value)];
  const palette=['minecraft:oak_planks','minecraft:oak_stairs[facing=east,half=bottom,shape=straight,waterlogged=false]','minecraft:chest[facing=north,type=single,waterlogged=false]'];
  const blocks=[];
  for(let x=-3;x<=3;x++) for(let y=-2;y<=2;y++) for(let z=-2;z<=2;z++) {
    if(y===-2 || Math.abs(x)===3 || Math.abs(z)===2) blocks.push([x,y,z,y===2 ? 1 : 0]);
  }
  blocks.push([0,-1,0,2]);
  return Buffer.from([...int(7),...int(5),...int(5),...text('Iris V2 IOB;'),...short(palette.length),...palette.flatMap(text),
    ...int(blocks.length),...blocks.flat().flatMap(short),
    ...int(1),...[0,-1,0].flatMap(short),...short(3),...text('minecraft:chest'),...text('minecraft:chests/village/village_plains_house'),...int(0),...int(0)]);
})();
const zip=execFileSync('python3',['-c',`
import json,sys,zipfile
with zipfile.ZipFile(sys.stdout.buffer,'w') as pack:
    def write(name,value): pack.writestr('hamlet/'+name+'.json',json.dumps(value))
    write('dimensions/hamlet',dict(name='Hamlet',regions=['plains']))
    write('regions/plains',dict(name='Plains',landBiomes=['meadow']))
    write('biomes/meadow',dict(name='Meadow',derivative='minecraft:plains'))
    write('structures/yard',dict(name='Yard',startPool='huts',maxDepth=1))
    write('jigsaw-pools/huts',dict(pieces=[dict(piece='hut')]))
    write('jigsaw-pieces/hut',dict(object='hut'))
    pack.writestr('hamlet/objects/hut.iob',sys.stdin.buffer.read())
`],{input:hut});

function schematic(file) {
  const data=gunzipSync(file);
  let at=0;
  const number=size=>{const value=data.readIntBE(at,size);at+=size;return value;};
  const text=()=>{const size=data.readUInt16BE(at);at+=2+size;return data.toString('utf8',at-size,at);};
  const list=(size,read)=>Array.from({length:size},read);
  const value=type=>{
    switch(type) {
      case 1: return number(1);
      case 2: return number(2);
      case 3: return number(4);
      case 4: at+=8; return data.readBigInt64BE(at-8);
      case 7: {const size=number(4);at+=size;return data.subarray(at-size,at);}
      case 8: return text();
      case 9: {const kind=number(1);return list(number(4),()=>value(kind));}
      case 10: {
        const tags={};
        for(let kind;(kind=number(1));) {const name=text();tags[name]=value(kind);}
        return tags;
      }
      case 11: return list(number(4),()=>number(4));
      default: throw Error('Tag '+type);
    }
  };
  assert.equal(number(1),10);
  assert.equal(text(),'Schematic');
  const root=value(10);
  assert.equal(at,data.length);
  const states=Object.entries(root.Palette).sort((a,b)=>a[1]-b[1]).map(([name])=>name), blocks=[];
  for(let i=0;i<root.BlockData.length;) {
    let id=0,shift=0,byte;
    do {byte=root.BlockData[i++];id|=(byte&127)<<shift;shift+=7;} while(byte&128);
    blocks.push(states[id]);
  }
  assert.equal(root.Version,2);
  assert.equal(blocks.length,root.Width*root.Height*root.Length);
  return {root,blocks,size:[root.Width,root.Height,root.Length],solid:blocks.filter(block=>block!=='minecraft:air').length};
}

async function check(browser,width,workers) {
  const page=await browser.newPage({offline:true,viewport:{width,height:width>1000 ? 900 : 844}});
  const errors=[];
  page.setDefaultTimeout(20000);
  page.on('pageerror',error=>errors.push(error.message));
  if(!workers) await page.addInitScript(()=>{window.Worker=class {constructor() {throw Error('Workers are blocked');}};});
  const button=name=>page.getByRole('button',{name,exact:true});
  const click=name=>button(name).last().click();
  const shot=name=>page.screenshot({path:`build/block-export-${name}-${width}.png`});
  const save=async(kind,name)=>{
    const file=await saveView(page,kind);
    assert.equal(file.suggestedFilename(),name);
    return readFileSync(await file.path());
  };
  // The menu says how large the file will be, and stays on the screen.
  const sizes=async name=>{
    await button('Download').last().click();
    const items=page.getByRole('menuitem');
    assert.deepEqual(await items.evaluateAll(nodes=>nodes.map(node=>node.getAttribute('aria-label'))),['Picture','Schematic','Iris object']);
    const box=await page.getByRole('menu').last().boundingBox();
    assert(box.x>=0 && box.x+box.width<=width && box.y>=0 && box.y+box.height<=page.viewportSize().height,`The menu leaves the screen: ${JSON.stringify(box)}`);
    await shot(name);
    const text=await items.nth(1).innerText();
    await page.keyboard.press('Escape');
    return text.match(/(\d+) × (\d+) × (\d+) blocks/).slice(1).map(Number);
  };
  const views=async name=>{
    if(width<1000 && !await button(name).count()) await click('Toggle sidebar');
    await click('Views');
    await click(name);
  };
  try {
    await page.goto(home);
    const picker=page.waitForEvent('filechooser');
    await click('Open ZIP');
    await (await picker).setFiles({name:'hamlet.zip',mimeType:'application/zip',buffer:zip});

    await views('Objects');
    assert.deepEqual(await sizes('object'),[7,5,5]);
    assert.equal((await save('Picture','hut-0.png')).subarray(1,4).toString(),'PNG');
    assert((await save('Iris object','hut-0.iob')).equals(hut),'The object file is not the one of the pack');
    const object=schematic(await save('Schematic','hut-0.schem'));
    assert.deepEqual(object.size,[7,5,5]);
    assert.equal(object.solid,hut.readInt32BE(hut.indexOf('waterlogged=false]',hut.indexOf('minecraft:chest'))+18));
    assert.deepEqual(object.root.BlockEntities.map(tile=>[tile.Pos,tile.Id,tile.LootTable]),[[[3,1,2],'minecraft:chest','minecraft:chests/village/village_plains_house']]);

    // The same with the keyboard alone, and with the roof cut off.
    await page.getByRole('slider',{name:'Object layer',exact:true}).first().press('ArrowDown');
    await button('Download').last().focus();
    await page.keyboard.press('Enter');
    await page.getByRole('menuitem',{name:'Picture',exact:true}).waitFor();
    await page.keyboard.press('ArrowDown');
    const pressed=page.waitForEvent('download');
    await page.keyboard.press('Enter');
    const cut=schematic(readFileSync(await (await pressed).path()));
    assert.deepEqual(cut.size,[7,4,5]);
    assert(!cut.blocks.some(block=>block.includes('stairs')));

    await views('Structures');
    if(await button('Textured model').count()) await click('Textured model');
    const yard=await sizes('structure');
    const structure=schematic(await save('Schematic','yard-layout-sketch.schem'));
    assert.deepEqual(structure.size,yard);
    assert(structure.root.BlockEntities.length>0,'The chest of the structure has no loot');

    if(width>1000) {
      await openDesign(page,'Building parts','Hut · Object');
      assert.deepEqual(await sizes('design'),[7,5,5]);
      assert((await save('Iris object','hut-0.iob')).equals(hut));
      await click('Views');
    }

    await views('3D world');
    const height=page.getByRole('slider',{name:'Region slice',exact:true}).first();
    await height.waitFor();
    await button('Download').last().waitFor();
    for(const name of ['X range','Z range']) {
      // The bars move once more when the finished region adds its buttons.
      await page.waitForTimeout(250);
      const bar=page.getByRole('slider',{name,exact:true}).first(), box=await bar.boundingBox();
      const [from,to]=name==='X range' ? [[box.x+box.width-15,box.y+box.height/2],[box.x+box.width*.25,box.y+box.height/2]]
        : [[box.x+box.width/2,box.y+12],[box.x+box.width/2,box.y+box.height*.75]];
      await page.mouse.move(...from);
      await page.mouse.down();
      await page.mouse.move(...to,{steps:6});
      await page.mouse.up();
    }
    await page.waitForTimeout(250);
    const land=await sizes('world');
    assert(land[0]<300 && land[2]<300,`Nothing was cut off: ${land}`);
    const world=schematic(await save('Schematic','r.0.0-sketch.schem'));
    assert.deepEqual(world.size,land);
    assert(world.solid>0);
    const ground=await save('Iris object','r.0.0-sketch.iob');
    assert.deepEqual([0,4,8].map(at=>ground.readInt32BE(at)),land);
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true,'The page scrolls sideways');
    assert.deepEqual(errors,[]);
    console.log(`Saved an object, a structure${width>1000 ? ', an editor' : ''} and ${land.join(' x ')} blocks of land at ${width} px ${workers ? 'with' : 'without'} workers.`);
  } catch(error) {
    await shot('failed');
    console.error(errors,(await page.locator('body').innerText()).slice(-900));
    throw error;
  } finally {await page.close();}
}

(async()=>{
  const browser=await chromium.launch({executablePath:process.env.BROWSER});
  try {
    await check(browser,1440,true);
    await check(browser,390,false);
  } finally {await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
