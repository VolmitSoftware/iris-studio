// Volumes must look the same with and without a GPU, and never depend on one.
const {chromium}=require('playwright');
const {pathToFileURL}=require('node:url');
const {resolve}=require('node:path');
const assert=require('node:assert/strict');
const {make,openDesign}=require('./tree.cjs');

const home=pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href;

// Out of 100 drawn pixels at least 90 are within 8 levels of 255, and at most
// two are further off than 40. Edges fall on either side of a pixel center.
const close=8, near=90, far=40, off=2;

// Runs before the page. SwiftShader passes for a GPU that needs [delay]
// milliseconds for a frame, and [copy] more to hand it to the page. The page
// itself needs [script] to prepare one. The clock stands still while
// SwiftShader works.
function disguise({timer,messages}) {
  const gpu=window.gpu={delay:0,copy:0,script:0,contexts:[]};
  const now=performance.now.bind(performance), draw=CanvasRenderingContext2D.prototype.drawImage;
  // The GPU is fast again once a view has taken a step.
  const info=console.info.bind(console);
  console.info=(...args)=>{
    gpu.delay=gpu.copy=0;
    info(...args);
  };
  let skipped=0;
  performance.now=()=>now()-skipped;
  CanvasRenderingContext2D.prototype.drawImage=function(image,...rest) {
    if(!gpu.contexts.some(gl=>gl.canvas===image)) return draw.call(this,image,...rest);
    const start=now();
    draw.call(this,image,...rest);
    skipped+=now()-start-gpu.copy;
  };
  const get=HTMLCanvasElement.prototype.getContext, gl=WebGL2RenderingContext.prototype;
  HTMLCanvasElement.prototype.getContext=function(kind,options) {
    if(kind!=='webgl2') return get.call(this,kind,options);
    const context=get.call(this,kind,{...options,failIfMajorPerformanceCaveat:false});
    if(context) gpu.contexts.push(context);
    gpu.known=window.paints.gpu;
    return context;
  };
  // A page without frames of its own does not hear of sizes in other windows.
  const Observer=window.ResizeObserver;
  window.ResizeObserver=class extends Observer {
    constructor(heard) {super((...args)=>{if(!gpu.idle) heard(...args);});}
  };
  const read=gl.getParameter, extension=gl.getExtension, fence=gl.fenceSync, result=gl.getQueryParameter;
  const sent=new WeakMap(), viewport=gl.viewport;
  gl.viewport=function(...args) {
    skipped-=gpu.script;
    viewport.apply(this,args);
  };
  gl.getParameter=function(name) {return name===0x9246 ? 'A GPU' : name===0x8FBB ? false : read.call(this,name);};
  gl.getExtension=function(name) {return name==='EXT_disjoint_timer_query_webgl2' ? timer ? {} : null : extension.call(this,name);};
  gl.fenceSync=function(...args) {
    const sync=fence.apply(this,args);
    sent.set(sync,performance.now());
    return sync;
  };
  // The first look comes just before the frame is done, however rarely a busy
  // machine lets the page look.
  gl.clientWaitSync=function(sync) {
    const left=sent.get(sync)+gpu.delay-performance.now();
    sent.set(sync,-Infinity);
    if(timer || !(left>0)) return this.ALREADY_SIGNALED;
    skipped-=left;
    return this.TIMEOUT_EXPIRED;
  };
  if(timer) {
    gl.beginQuery=gl.endQuery=()=>{};
    gl.getQueryParameter=(query,name)=>name===0x8867 ? true : gpu.delay*1e6;
  }
  if(messages===undefined) return;
  // Without any message the worker is silent. Otherwise it breaks after them.
  let script;
  Object.defineProperty(window,'irisMesh',{set:real=>{script=real;},get:()=>new Function(`
    const post=self.postMessage.bind(self);
    let left=${messages};
    self.postMessage=(...args)=>{
      if(left-->0) post(...args);
      else if(${messages}) setTimeout(()=>{throw new Error('stopped');});
    };
    (${script})();`)});
}

// Counts the frames of both renderers. Small canvases are icons.
function count() {
  const paints=window.paints={gpu:0,software:0}, proto=CanvasRenderingContext2D.prototype;
  const draw=proto.drawImage, put=proto.putImageData;
  proto.drawImage=function(image,...rest) {
    if(window.gpu?.contexts.some(gl=>gl.canvas===image)) paints.gpu++;
    return draw.call(this,image,...rest);
  };
  proto.putImageData=function(image,...rest) {
    if(image.width>300) paints.software++;
    return put.call(this,image,...rest);
  };
}

// Wide steps of stone under grass, as an object file.
function steps() {
  const number=(value,size)=>{
    const out=Buffer.alloc(size);
    out.writeIntBE(value,0,size);
    return out;
  };
  const cells=[], text=value=>Buffer.concat([number(value.length,2),Buffer.from(value)]);
  for(let x=0;x<136;x++) for(let z=0;z<24;z++) for(let y=0;y<=x>>4;y++) {
    cells.push(...[x-68,y-6,z-12,y===x>>4 ? 1 : 0].map(value=>number(value,2)));
  }
  return Buffer.concat([...[136,12,24].map(value=>number(value,4)),text('Iris V2 IOB;'),
    number(2,2),text('minecraft:stone'),text('minecraft:grass_block'),number(cells.length/4,4),...cells,number(0,4)]);
}

// The view of one location is quick to draw, and takes every decision a region does.
async function open(browser,options,place) {
  const context=await browser.newContext({offline:true,viewport:{width:1100,height:760}});
  if(options) await context.addInitScript(disguise,options);
  await context.addInitScript(count);
  const page=await context.newPage(), errors=[], said=[];
  page.setDefaultTimeout(30000);
  page.on('pageerror',error=>errors.push(error.message));
  page.on('console',message=>said.push(message.text()));
  await page.goto(home);
  await page.locator('[role=img][aria-label^="Region"]').first().click();
  await page.waitForFunction(()=>document.querySelector('canvas')?.width>300);
  if(place) {
    await page.getByRole('button',{name:'Location 1',exact:true}).click();
    await page.locator('[role=img][aria-label^="Chunk"] canvas').first().waitFor();
  }
  const box=await page.locator('[role=img][aria-label^="Region"],[role=img][aria-label^="Chunk"]').first().boundingBox();
  const x=box.x+box.width/2, y=box.y+box.height/2;
  const drag=async(button,dx,dy,steps=6)=>{
    await page.mouse.move(x,y);
    await page.mouse.down({button});
    for(let i=1;i<=steps;i++) {
      await page.mouse.move(x+dx*i/steps,y+dy*i/steps);
      await page.waitForTimeout(20);
    }
    await page.mouse.up({button});
  };
  const view={
    page,said,drag,
    paints:()=>page.evaluate(()=>({...window.paints})),
    set:speed=>page.evaluate(speed=>Object.assign(window.gpu,speed),speed),
    press:name=>page.getByRole('button',{name,exact:true}).first().click(),
    project:async name=>{
      await view.press('Blank');
      await view.press('Use Blank');
      await page.getByLabel('Dimension name',{exact:true}).fill(name);
      await view.press('Review');
      await view.press('Create project');
    },
    zoom:async(steps,delta)=>{
      await page.mouse.move(x,y);
      for(let i=0;i<steps;i++) await page.mouse.wheel(0,delta);
    },
    cut:async part=>{
      const b=await page.getByRole('slider',{name:'Sample slice',exact:true}).first().boundingBox();
      await page.mouse.move(b.x+b.width/2,b.y+12);
      await page.mouse.down();
      await page.mouse.move(b.x+b.width/2,b.y+b.height*part,{steps:5});
      await page.mouse.up();
    },
    // The canvas on top: a zoomed view has a second one for its visible part.
    // That one may reach past the view, so [seen] takes what the view shows. Its
    // sheet stays off the GPU, which picks other pixels when it scales.
    pixels:async seen=>{
      const shot=await page.evaluate(seen=>{
        const all=[...document.querySelectorAll('[role=img][aria-label^="Region"] canvas,[role=img][aria-label^="Chunk"] canvas,[aria-label="Walk around"] canvas,[aria-label="Object preview"] canvas')];
        let canvas=all.filter(c=>c.style.display!=='none').pop();
        if(seen) {
          const view=canvas.closest('[role=img],[aria-label="Walk around"],[aria-label="Object preview"]'), box=view.getBoundingClientRect();
          const sheet=new OffscreenCanvas(Math.round(box.width),Math.round(box.height)), pen=sheet.getContext('2d',{willReadFrequently:true});
          pen.imageSmoothingEnabled=false;
          for(const c of all) {
            if(!view.contains(c) || c.style.display==='none') continue;
            const at=c.getBoundingClientRect(), place=[at.left-box.left,at.top-box.top,at.width,at.height];
            pen.clearRect(...place);
            pen.drawImage(c,...place);
          }
          canvas=sheet;
        }
        const data=canvas.getContext('2d').getImageData(0,0,canvas.width,canvas.height).data;
        let text='';
        for(let i=0;i<data.length;i+=32768) text+=String.fromCharCode(...data.subarray(i,i+32768));
        return {width:canvas.width,height:canvas.height,text:btoa(text)};
      },seen);
      return {...shot,data:Buffer.from(shot.text,'base64')};
    },
    close:async()=>{
      assert.deepEqual(errors,[]);
      await context.close();
    },
  };
  return view;
}

function compare(a,b) {
  if(a.width!==b.width || a.height!==b.height) return {size:[a.width,a.height,b.width,b.height].join(),near:0,off:100};
  let drawn=0, good=0, bad=0;
  for(let i=0;i<a.data.length;i+=4) {
    if(!a.data[i+3] && !b.data[i+3]) continue;
    drawn++;
    let worst=0;
    for(let k=0;k<4;k++) worst=Math.max(worst,Math.abs(a.data[i+k]-b.data[i+k]));
    if(worst<=close) good++;
    if(worst>far) bad++;
  }
  return {near:100*good/drawn,off:100*bad/drawn};
}

async function until(test,message) {
  for(const deadline=Date.now()+120000;;) {
    const answer=await test();
    if(answer===true) return;
    if(Date.now()>deadline) throw new Error(message+': '+JSON.stringify(answer));
    await new Promise(done=>setTimeout(done,100));
  }
}

const alike=(a,b,name)=>until(async()=>{
  const now=compare(await a.pixels(true),await b.pixels(true));
  return now.near>=near && now.off<=off || now;
},name+' looks different');
// Another border around what the view shows moves a few edges by a pixel.
const equal=(view,picture,name)=>until(async()=>{
  const now=compare(await view.pixels(true),picture);
  return now.near>=99.9 && now.off<=.1 || now;
},name);
const live=(view,after=0)=>until(async()=>(await view.paints()).gpu>after || 'no frame','The GPU draws nothing');

async function main() {
  const browser=await chromium.launch({executablePath:process.env.BROWSER,
    args:['--use-angle=swiftshader','--enable-unsafe-swiftshader']});
  const watch=Date.now(), log=name=>console.log(name+' '+((Date.now()-watch)/1000).toFixed(1)+' s');
  try {
    const software=await open(browser), gpu=await open(browser,{});
    await live(gpu);
    const both=async(name,act)=>{
      await Promise.all([act(gpu),act(software)]);
      await alike(gpu,software,name);
      log('  '+name);
    };
    await both('The first picture',async()=>{});
    const first=await software.pixels(true);
    const before=await gpu.paints();
    await both('A turned region',v=>v.drag('right',130,25));
    await both('A cut region from below',async v=>{
      await v.cut(.6);
      await v.drag('right',60,-150);
    });
    await gpu.press('Fit view');
    await software.press('Fit view');
    // A turn renews the visible part, so both views draw the same one.
    await both('A zoomed cut',async v=>{
      await v.zoom(5,-80);
      await v.drag('right',40,20);
    });
    await both('Shifted blocks',async v=>{
      await v.zoom(6,-80);
      await v.drag('left',150,90);
      await v.drag('right',-30,10);
    });
    // Two pictures that stay the same would look alike as well.
    const project=async v=>{
      const before=await v.pixels(true);
      await v.press('Perspective');
      await until(async()=>{
        const now=compare(await v.pixels(true),before);
        return !now.size && now.near<near || now;
      },'The projection does not change the picture');
    };
    await both('Shifted blocks in perspective',project);
    await both('A cut region in perspective',async v=>{
      await v.press('Fit view');
      await v.drag('right',-90,20);
    });
    await both('A region from below in perspective',v=>v.drag('right',40,-170));
    await both('A walk',async v=>{
      await project(v);
      await v.press('Surface');
      await v.press('Walk around');
      await v.page.getByRole('slider',{name:'Field of view'}).waitFor();
    });
    const after=await gpu.paints(), other=await software.paints();
    assert(after.gpu>before.gpu+20,'the GPU draws the drags '+JSON.stringify(after));
    assert(after.software<before.software+4,'software draws no drag '+JSON.stringify([before,after]));
    assert.equal(other.gpu,0,'software GL is refused');
    await gpu.page.keyboard.down('w');
    await until(async()=>(await gpu.paints()).gpu>after.gpu+3,'the GPU draws no steps');
    await gpu.page.keyboard.up('w');
    await Promise.all([gpu,software].map(async v=>{
      await v.project('Window');
      await make(v.page,'object');
      await v.press('Import');
      const picker=v.page.waitForEvent('filechooser');
      await v.press('Import objects');
      await (await picker).setFiles({name:'steps.iob',mimeType:'application/octet-stream',buffer:steps()});
      await v.press('Import 1 object');
      await v.page.locator('[aria-label="Object preview"] canvas').first().waitFor();
    }));
    await alike(gpu,software,'An object');
    let known=(await gpu.paints()).software;
    for(const block of ['stone','grass_block']) await both('Highlighted '+block,async v=>{
      const before=await v.pixels(true);
      await v.press('Highlight minecraft:'+block);
      await until(async()=>compare(await v.pixels(true),before).near<near,'Nothing is highlighted');
    });
    await both('An object in perspective',project);
    assert.equal((await gpu.paints()).software,known,'the GPU draws highlights');
    await gpu.press('Perspective');
    await software.close();
    log('looks');

    await openDesign(gpu.page,'Biomes','Starter Plains','Materials');
    const palette='[aria-label="Palette cross-section"]';
    known=(await gpu.paints()).gpu;
    await gpu.page.locator(palette+' canvas').first().waitFor();
    await live(gpu,known);
    const opened=gpu.page.waitForEvent('popup');
    await gpu.press('Pop out Preview');
    const pane=await opened;
    known=(await gpu.paints()).gpu;
    await live(gpu,known);
    assert(await pane.locator(palette+' canvas').first().evaluate(c=>c.width*c.height)<=640*640,'the window starts with a coarse picture');
    await pane.waitForTimeout(500);
    await gpu.set({idle:true});
    await pane.setViewportSize({width:980,height:900});
    await until(()=>pane.locator(palette).evaluate(view=>{
      const top=[...view.querySelectorAll('canvas')].filter(c=>c.style.display!=='none').pop();
      const box=view.getBoundingClientRect(), shown=top.getBoundingClientRect();
      return top.width*top.height>1270*1270 && Math.abs(shown.left+shown.right-box.left-box.right)<3 || [top.width,box.left,box.right,shown.left,shown.right];
    }),'The picture does not follow its window');
    await gpu.close();
    log('window');

    const place=await open(browser,undefined,true);
    // Its frame of 541 pixels and a rough picture come first. The sharp one also has the land beside the frame.
    await until(async()=>{ const shown=await place.pixels(); return shown.width>541 || shown.width; },'Software draws no sharp location');
    const one=await place.pixels(true);
    await place.close();
    for(const timer of [false,true]) {
      const slow=await open(browser,{timer},true);
      await live(slow);
      await slow.set({script:200});
      await slow.drag('right',20,2,12);
      assert(!slow.said.some(text=>/half the detail|without the GPU/.test(text)),'a slow page passes for a slow GPU '+slow.said);
      await slow.set({script:0,delay:200});
      await until(async()=>{
        await slow.drag('right',20,2,12);
        return slow.said.some(text=>text.includes('half the detail')) || slow.said;
      },'A slow GPU keeps the whole mesh');
      let last=await slow.paints();
      await slow.drag('right',30,0,12);
      assert((await slow.paints()).gpu>last.gpu,'half the detail still comes from the GPU');
      assert(!slow.said.some(text=>text.includes('without the GPU')));
      // Without a timer SwiftShader never passes for a fast GPU.
      if(timer) await until(async()=>{
        await slow.drag('right',20,2,24);
        return slow.said.some(text=>text.includes('all of the detail')) || slow.said;
      },'A GPU that is fast again keeps the half mesh');
      await until(async()=>{
        await slow.set(timer ? {delay:200} : {copy:200});
        await slow.drag('right',20,2,8);
        return slow.said.some(text=>text.includes('without the GPU')) || slow.said;
      },'A GPU that is too slow keeps drawing');
      assert.equal(slow.said.filter(text=>text.includes('half the detail')).length,timer ? 2 : 1);
      last=await slow.paints();
      await slow.set({delay:0,copy:0});
      await slow.press('Fit view');
      await equal(slow,one,'No software picture follows');
      await slow.drag('right',30,0);
      await slow.press('Fit view');
      await equal(slow,one,'No software picture follows a drag');
      assert.equal((await slow.paints()).gpu,last.gpu,'the view has given up the GPU');
      await slow.press('Location 2');
      await live(slow,last.gpu);
      await slow.close();
    }
    log('speed');

    const lost=await open(browser,{},true);
    const lose=()=>lost.page.evaluate(()=>window.gpu.contexts.at(-1).getExtension('WEBGL_lose_context').loseContext());
    await live(lost);
    await lose();
    await equal(lost,one,'A lost picture is not replaced');
    await until(()=>lost.page.evaluate(()=>gpu.contexts.length===2 && paints.gpu>gpu.known),'No second context draws');
    await lose();
    await equal(lost,one,'A picture lost twice is not replaced');
    await lost.page.waitForTimeout(1300);
    assert.equal(await lost.page.evaluate(()=>window.gpu.contexts.length),2);
    await lost.close();
    log('loss');

    // Silent from the start, or stopped between the lit and the dark faces.
    for(const messages of [0,80]) {
      const broken=await open(browser,{messages});
      await equal(broken,first,'No picture without the mesh worker');
      await broken.drag('right',30,0);
      await broken.press('Fit view');
      await equal(broken,first,'No picture after the mesh worker');
      await broken.close();
      log('worker with '+messages+' messages');
    }
  } finally {
    await browser.close();
  }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
