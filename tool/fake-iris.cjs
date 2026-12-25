// An Iris server that only exists in a browser test. No port is opened.
const {createHash}=require('node:crypto');
const {readFileSync}=require('node:fs');
const {resolve}=require('node:path');
const {pathToFileURL}=require('node:url');
const zlib=require('node:zlib');
const assert=require('node:assert/strict');

const site=pathToFileURL(resolve(process.env.IRIS_WEB_ROOT || 'build/hosting','index.html')).href;
const studio=/irisVersion = '(.+)'/.exec(readFileSync('app/lib/iris_release.dart','utf8'))[1];
const address='http://127.0.0.1:41739';
const key=Buffer.alloc(32,7), secret=Buffer.alloc(32,9).toString('base64url');
const tokenId='tok_browsercheck', token=`irs_${tokenId}.${Buffer.alloc(32,11).toString('base64url')}`;
const fingerprint='sha256:'+createHash('sha256').update(key).digest('hex');
const later=()=>new Date(Date.now()+10*60_000).toISOString();

function zip(files) {
  const parts=[],index=[];
  let at=0;
  for(const [name,value] of Object.entries(files)) {
    const data=Buffer.from(JSON.stringify(value)), path=Buffer.from(name);
    const fields=Buffer.alloc(26);
    fields.writeUInt16LE(20,0);
    fields.writeUInt16LE(0x21,8);
    fields.writeUInt32LE(zlib.crc32(data),10);
    fields.writeUInt32LE(data.length,14);
    fields.writeUInt32LE(data.length,18);
    fields.writeUInt16LE(path.length,22);
    const row=Buffer.alloc(20);
    row.writeUInt16LE(20,0);
    index.push(Buffer.from('PK\x01\x02'),row.subarray(0,2),fields,row.subarray(4,14),Buffer.alloc(4),path);
    index[index.length-2].writeUInt32LE(at,0);
    parts.push(Buffer.from('PK\x03\x04'),fields,path,data);
    at+=30+path.length+data.length;
  }
  const central=Buffer.concat(index), end=Buffer.alloc(22);
  end.write('PK\x05\x06','latin1');
  end.writeUInt16LE(Object.keys(files).length,8);
  end.writeUInt16LE(Object.keys(files).length,10);
  end.writeUInt32LE(central.length,12);
  end.writeUInt32LE(at,16);
  return Buffer.concat([...parts,central,end]);
}

const files={
  'demo/dimensions/demo.json':{name:'Demo',regions:['plains']},
  'demo/regions/plains.json':{name:'Plains',landBiomes:['meadow']},
  'demo/biomes/meadow.json':{name:'Meadow',derivative:'minecraft:plains',
    layers:[{palette:[{block:'demo:crystal',data:{axis:'x'}}]}]},
};

const digest=bytes=>createHash('sha256').update(bytes).digest('hex');

// The server answers what [state] says at that moment. [state.mods] has the files of each mod, [state.land] those of
// each dimension.
class Server {
  constructor(state) {
    this.state={version:studio,catalog:200,ids:['minecraft:plains','demo:crystal_fields'],...state};
    this.calls=[];
    this.held=[];
  }
  code() {
    const code={v:1,directUrl:address,scopes:['read','apply'],folders:['demo'],serverKey:key.toString('base64url'),
      secret,tokenId,fingerprint,expiresAt:later()};
    return 'IRS1.'+Buffer.from(JSON.stringify(code)).toString('base64url');
  }
  catalogs() { return this.asked('catalog'); }
  asked(path) { return this.calls.filter(call=>call.path===path).length; }
  release() { for(const send of this.held.splice(0)) send(); }
  async answer(route) {
    const request=route.request(), url=new URL(request.url());
    const path=url.pathname.replace('/iris/v1/','');
    this.calls.push({path,url:url.href,bearer:request.headers().authorization});
    const send=(status,body)=>route.fulfill({status,contentType:'application/json',
      headers:{'access-control-allow-origin':'*'},body:JSON.stringify(body)});
    if(path==='pair') {
      assert.deepEqual(JSON.parse(request.postData()),{tokenId,secret});
      return send(200,{token,expiresAt:later(),pack:'demo',fingerprint,apply:true,version:this.state.version});
    }
    if(request.headers().authorization!==`Bearer ${token}`) return send(401,{error:'unauthorized'});
    if(path==='project') {
      const archive=zip({...files,...this.state.files});
      return send(200,{archive:archive.toString('base64'),pack:'demo',
        revision:createHash('sha256').update(archive).digest('hex')});
    }
    if(path==='catalog') {
      if(this.state.hold) await new Promise(done=>this.held.push(done));
      if(this.state.catalog!==200) return send(this.state.catalog,{error:'unavailable'});
      return send(200,{version:this.state.version ?? '',minecraft:'26.4.1',digest:this.state.ids.join(),
        registries:{'worldgen/biome':this.state.ids,block:{'demo:crystal':{axis:['x','y','z']}}},
        providers:{'special-entity':[],'terrain-transform':{}},incompleteBlocks:this.state.incomplete ?? []});
    }
    if(path==='mods') {
      if(this.state.mods===undefined) return send(503,{error:'unavailable'});
      return send(200,{digest:digest(JSON.stringify(this.state.mods)),format:129,worldgen:this.state.worldgen ?? {},
        mods:this.state.mods.map(({files,...mod})=>({kind:'mod',version:'',size:4096,sha256:digest('jar '+JSON.stringify(files)),...mod}))});
    }
    if(path.split('/')[0]==='land') {
      const land=this.state.land, id=decodeURIComponent(path.slice(5));
      if(land===undefined) return send(503,{error:'unavailable'});
      if(!id) return send(200,{digest:digest(JSON.stringify(land)),format:{data:129},dimensions:Object.entries(land).map(([id,files])=>({id,missing:[],
        biomes:Object.keys(files).flatMap(path=>/^data\/(.+)\/worldgen\/biome\/(.+)\.json$/.exec(path)?.slice(1).join(':') ?? [])}))});
      const archive=zip(land[id]);
      return send(200,{id,sha256:digest(archive),archive:archive.toString('base64')});
    }
    const mod=this.state.mods?.find(each=>path==='mods/'+each.id);
    if(mod) {
      const archive=zip(mod.files);
      return send(200,{id:mod.id,sha256:digest(archive),archive:archive.toString('base64')});
    }
    return send(404,{error:'unknown route'});
  }
}

async function open(browser,width,state) {
  const server=new Server(state);
  const context=await browser.newContext({viewport:{width,height:width<500 ? 844 : 900}});
  const page=await context.newPage();
  page.setDefaultTimeout(20_000);
  const problems=[],logs=[],outside=[];
  page.on('pageerror',error=>problems.push(error.stack || error.message));
  page.on('console',message=>logs.push(message.text()));
  await context.route('**/*',route=>{
    const url=route.request().url();
    if(url.startsWith('file:')) return route.continue();
    if(url.startsWith(address+'/iris/v1/')) return server.answer(route);
    outside.push(url);
    return route.abort();
  });
  const button=name=>page.getByRole('button',{name,exact:true}).last();
  const click=name=>button(name).click();
  // On a phone the sides are behind the menu.
  const side=async name=>{
    if(!await button(name).isVisible()) await click('Toggle sidebar');
    await click(name);
  };
  const visit=async name=>{
    await side('Iris');
    await click(name);
  };
  const fits=async()=>assert(await page.evaluate(()=>document.body.scrollWidth<=innerWidth),`Wider than ${width}px`);
  await page.goto(site);
  await button('Connect to server').waitFor();
  assert.equal(await page.getByText(`Iris Studio ${studio}`).count(),1);
  await fits();
  await click('Connect to server');
  await page.locator('input[type="password"]').fill(server.code());
  await fits();
  await click('Open server draft');
  await button('Shortcuts').waitFor();
  return {server,context,page,button,click,side,visit,fits,problems,logs,outside};
}

// Neither the code nor the bearer may leave the two places that need them.
async function close({server,context,problems,logs,outside}) {
  const secrets=[secret,token,token.split('.')[1],tokenId];
  const stored=JSON.stringify(await context.storageState({indexedDB:true}));
  for(const text of [stored,...logs,...outside,...server.calls.map(call=>call.url)]) {
    assert(secrets.every(value=>!text.includes(value)),'A secret of the link left the connection');
  }
  assert.deepEqual(problems,[]);
  await context.close();
}

module.exports={open,close,studio,site,zip};
