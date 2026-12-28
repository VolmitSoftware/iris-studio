// Iris servers behind a relay that only exist in a browser test. No port is opened.
const {createHash,generateKeyPairSync,randomBytes,sign}=require('node:crypto');
const {existsSync,readFileSync}=require('node:fs');
const {extname,join,resolve}=require('node:path');
const zlib=require('node:zlib');
const assert=require('node:assert/strict');

const studio=/irisVersion = '(.+)'/.exec(readFileSync('app/lib/iris_release.dart','utf8'))[1];
const root=resolve(process.env.IRIS_WEB_ROOT || 'build/hosting');
const home='https://iris.volmitsoftware.com/', relay='wss://relay.test';
const types={'.html':'text/html','.js':'text/javascript','.webp':'image/webp','.woff2':'font/woff2'};
const pieceBytes=704*1024;

const digest=bytes=>createHash('sha256').update(bytes).digest('hex');
const bytesOf=value=>Buffer.isBuffer(value) ? value : Buffer.from(JSON.stringify(value));
const later=minutes=>new Date(Date.now()+minutes*60_000).toISOString();

function zip(files) {
  const parts=[],index=[];
  let at=0;
  for(const [name,value] of Object.entries(files)) {
    const data=bytesOf(value), path=Buffer.from(name);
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

function unzip(archive) {
  const files={}, end=archive.lastIndexOf('PK\x05\x06','latin1');
  let row=archive.readUInt32LE(end+16);
  for(let left=archive.readUInt16LE(end+10); left>0; left--) {
    const packed=archive.readUInt16LE(row+10), size=archive.readUInt32LE(row+20);
    const [name,extra,comment]=[28,30,32].map(at=>archive.readUInt16LE(row+at)), at=archive.readUInt32LE(row+42);
    const data=at+30+archive.readUInt16LE(at+26)+archive.readUInt16LE(at+28);
    const bytes=archive.subarray(data,data+size);
    files[archive.toString('utf8',row+46,row+46+name)]=packed ? zlib.inflateRawSync(bytes) : bytes;
    row+=46+name+extra+comment;
  }
  return files;
}

const demo={
  'dimensions/demo.json':{name:'Demo',regions:['plains']},
  'regions/plains.json':{name:'Plains',landBiomes:['meadow']},
  'biomes/meadow.json':{name:'Meadow',derivative:'minecraft:plains',
    layers:[{palette:[{block:'demo:crystal',data:{axis:'x'}}]}]},
};

class Refusal extends Error {
  constructor(status,code,extra={}) {
    super(code);
    this.answer={status,body:{error:{code,message:code,...extra}}};
  }
}

// The server answers what [state] says at that moment. [state.packs] has the files of each pack, [state.mods] the
// files of each mod, [state.land] those of each dimension.
class Server {
  constructor(state={}) {
    this.state={name:'Twin Peaks',version:studio,catalog:200,ids:['minecraft:plains','demo:crystal_fields'],
      scopes:['read','monitor','pregen','apply'],pregen:null,packs:{demo},...state};
    this.state.packs=Object.fromEntries(Object.entries(this.state.packs).map(([pack,files])=>
      [pack,Object.fromEntries(Object.entries(files).map(([path,value])=>[path,bytesOf(value)]))]));
    const {publicKey,privateKey}=generateKeyPairSync('ed25519');
    this.serverKey=publicKey.export({format:'jwk'}).x;
    this.privateKey=privateKey;
    this.fingerprint='sha256:'+digest(Buffer.from(this.serverKey,'base64url'));
    this.online=true;
    this.calls=[];
    this.held=[];
    this.secrets=[];
    this.links=new Map();
    this.tokens=new Map();
    this.uploads=new Map();
    this.changes=new Map();
    this.sockets=new Set();
    this.applied=0;
  }

  // The link that `/iris editor pair` prints.
  link({pack,name,minutes=10}={}) {
    const tokenId='tok_'+randomBytes(9).toString('base64url'), secret=randomBytes(32).toString('base64url');
    this.links.set(tokenId,secret);
    this.secrets.push(secret);
    const code={v:1,relayUrl:relay,fingerprint:this.fingerprint,serverKey:this.serverKey,tokenId,secret,
      expiresAt:later(minutes),label:name,serverName:this.state.name,scopes:this.state.scopes,folders:this.state.reach};
    return `${home}#/pair/IRS1.${Buffer.from(JSON.stringify(code)).toString('base64url')}${pack ? '?pack='+pack : ''}`;
  }

  catalogs() { return this.asked('catalog'); }
  asked(route) { return this.calls.filter(call=>call===route).length; }
  release() { for(const send of this.held.splice(0)) send(); }

  revision(pack) {
    const files=this.state.packs[pack];
    return digest(Object.keys(files).sort().map(path=>`${path}\n${digest(files[path])}\n`).join(''));
  }
  get packs() {
    return Object.keys(this.state.packs).sort().map(pack=>({pack,active:false,studio:false,...this.state.about?.[pack]}));
  }
  get monitor() { return {busy:false,studio:false,pregen:this.state.pregen}; }

  tell(event) { for(const socket of this.sockets) for(const id of socket.streams.keys()) socket.send({type:'event',id,event}); }
  // A file changes on the disk of the server. Null deletes it.
  write(pack,files) {
    const from=this.revision(pack), all=this.state.packs[pack];
    for(const [path,value] of Object.entries(files)) {
      if(value===null) delete all[path];
      else all[path]=bytesOf(value);
    }
    this.tell({type:'pack',pack,from,revision:this.revision(pack),files:Object.fromEntries(Object.keys(files)
      .map(path=>[path,all[path] ? [digest(all[path]),all[path].length] : null]))});
  }
  work(pregen) {
    this.state.pregen=pregen;
    this.tell({type:'monitor',...this.monitor});
  }
  // The server stops for a restart, and what it only had in memory is gone.
  stop() {
    this.tell({type:'closing',reason:'server-stopping'});
    this.online=false;
    this.uploads.clear();
    this.changes.clear();
    for(const socket of this.sockets) {
      socket.streams.clear();
      socket.send({type:'status',online:false});
    }
  }
  start() {
    this.online=true;
    for(const socket of this.sockets) socket.send({type:'status',online:true});
  }
  // The relay loses its connections.
  drop() { for(const socket of [...this.sockets]) socket.end(1001,'restarting'); }
  // The pairing ends on the server.
  revoke() {
    this.tokens.clear();
    this.tell({type:'closing',reason:'token-revoked'});
    for(const socket of this.sockets) for(const id of socket.streams.keys()) {
      socket.streams.delete(id);
      socket.send({type:'close',id});
    }
  }

  async answer({method,path,headers={},body}) {
    const url=new URL(path,'https://server.test'), route=url.pathname.slice('/v1/'.length), [head,name,last]=route.split('/').map(decodeURIComponent);
    this.calls.push(route);
    const ok=(value,status=200)=>({status,body:value});
    try {
      if(route==='hello') {
        const answer=ok({protocol:1,protocols:[1],fingerprint:this.fingerprint,iris:this.state.version,platform:'paper',
          minecraft:'26.4.1',serverName:this.state.name});
        const challenge=headers['X-Iris-Challenge'];
        if(challenge) answer.headers={'X-Iris-Server-Key':this.serverKey,
          'X-Iris-Proof':sign(null,Buffer.from('iris-editor-proof/1 '+challenge),this.privateKey).toString('base64url')};
        return answer;
      }
      if(route==='pair') return ok(this.pair(body));
      const token=this.tokens.get((headers.Authorization ?? '').replace('Bearer ',''));
      if(!token) throw new Refusal(401,'token-revoked');
      const needs=scope=>{ if(!this.state.scopes.includes(scope)) throw new Refusal(403,'scope-missing',{scope}); };
      if(route==='token') {
        if(method==='DELETE') this.tokens.delete(token.token);
        return method==='DELETE' ? {status:204} : ok(token);
      }
      if(route==='events') return {status:200,body:null,open:{type:'open',tokenId:token.tokenId,expiresAt:token.expiresAt,
        scopes:this.state.scopes,packs:this.packs,monitor:this.monitor,
        revision:url.searchParams.has('pack') && this.state.packs[url.searchParams.get('pack')] ? this.revision(url.searchParams.get('pack')) : undefined}};
      if(route==='packs') return ok({packs:this.packs});
      if(route==='pregen') {
        needs('pregen');
        if(this.state.pregen?.job!==body.job) throw new Refusal(409,'finished');
        this.work(body.action==='cancel' ? null : {...this.state.pregen,paused:body.action==='pause'});
        return ok({pregen:this.state.pregen});
      }
      if(route==='uploads') {
        needs('apply');
        return ok({held:this.upload(body)});
      }
      if(head==='changes') return ok(this.change(name));
      if(head==='packs') {
        const files=this.state.packs[name];
        if(!files) throw new Refusal(404,'not-found');
        if(!last) return ok(this.manifest(name,url.searchParams.get('after') ?? ''));
        if(last==='files') return ok(this.read(files,body.files));
        if(last==='file') return ok(this.part(zlib.gzipSync(files[url.searchParams.get('path')]),'gzip',url));
        if(last==='apply') {
          needs('apply');
          return ok(this.apply(name,body),202);
        }
      }
      return ok(await this.document(route,head,name,url));
    } catch(error) {
      if(error instanceof Refusal) return error.answer;
      throw error;
    }
  }
  pair({tokenId,secret,client}) {
    if(this.state.refuse) throw new Refusal(...this.state.refuse);
    assert.equal(this.links.get(tokenId),secret,'The link is not from this server');
    this.links.delete(tokenId);
    this.client=client;
    const token=`irs_${tokenId}.${randomBytes(32).toString('base64url')}`;
    const pairing={token,tokenId,scopes:this.state.scopes,folders:this.state.reach,expiresAt:later(7*24*60),lifetimeSeconds:604800,
      fingerprint:this.fingerprint,counter:0,serverName:this.state.name};
    this.tokens.set(token,pairing);
    this.secrets.push(token,token.split('.')[1]);
    return pairing;
  }
  manifest(pack,after) {
    const files=this.state.packs[pack], paths=Object.keys(files).sort().filter(path=>path>after), page=paths.slice(0,4000);
    return {pack,revision:this.revision(pack),files:page.map(path=>[path,digest(files[path]),files[path].length]),
      ...paths.length>page.length && {next:page.at(-1)}};
  }
  read(files,asked) {
    const taken={}, large=[], gone=[];
    let bytes=0;
    for(const path of asked) {
      const file=files[path], size=file ? file.length+100+2*path.length : 0;
      if(!file) gone.push(path);
      else if(size>pieceBytes) large.push(path);
      else if(bytes+size>pieceBytes) break;
      else {
        taken[path]=file;
        bytes+=size;
      }
    }
    return {archive:zip(taken).toString('base64'),large,gone};
  }
  part(bytes,encoding,url) {
    const sha256=digest(bytes), about={sha256,bytes:bytes.length,encoding}, at=Number(url.searchParams.get('at') ?? 0);
    return url.searchParams.get('have')===sha256 ? about : {...about,at,data:bytes.subarray(at,at+pieceBytes).toString('base64')};
  }
  upload(body) {
    if(body.archive) {
      const files=unzip(Buffer.from(body.archive,'base64'));
      for(const [name,bytes] of Object.entries(files)) {
        assert.equal(digest(bytes),name);
        this.uploads.set(name,bytes);
      }
      return Object.keys(files);
    }
    const {sha256,bytes,at,data}=body, held=this.uploads.get('part '+sha256) ?? Buffer.alloc(0);
    if(this.uploads.has(sha256)) return [sha256];
    if(at>held.length) throw new Refusal(400,'invalid-request',{at:held.length});
    const now=at<held.length ? held : Buffer.concat([held,Buffer.from(data,'base64')]);
    this.uploads.set('part '+sha256,now);
    if(now.length<bytes) return [];
    this.uploads.set(sha256,now);
    return [sha256];
  }
  apply(pack,{change,revision,files}) {
    const known=this.changes.get(change);
    if(known) return known.shown;
    const job={shown:{change,pack,state:'waiting'},files};
    this.changes.set(change,job);
    if(this.state.refuseApply) job.error=this.state.refuseApply;
    else if(revision!==this.revision(pack)) job.error={code:'conflict',revision:this.revision(pack)};
    return job.shown;
  }
  // One step further each time it is asked.
  change(id) {
    const job=this.changes.get(id);
    if(!job) throw new Refusal(404,'not-found');
    const steps=['waiting','checking','writing','reloading','done'], {shown,files,error}=job;
    if(shown.state==='checking' && error) job.shown={...shown,state:'refused',error:{message:error.code,...error}};
    else if(steps.includes(shown.state) && shown.state!=='done') {
      const state=steps[steps.indexOf(shown.state)+1];
      if(state==='reloading') {
        this.applied++;
        this.write(shown.pack,Object.fromEntries(Object.entries(files).map(([path,sha])=>[path,sha && this.uploads.get(sha)])));
      }
      job.shown={...shown,state,...state==='done' && {revision:this.revision(shown.pack),backup:shown.pack+'-0f6c1f0e'}};
    }
    return job.shown;
  }
  async document(route,head,name,url) {
    const {state}=this, list=value=>this.part(zlib.gzipSync(JSON.stringify(value)),'gzip',url);
    if(route==='catalog') {
      if(state.hold) await new Promise(done=>this.held.push(done));
      if(state.catalog!==200) throw new Refusal(state.catalog,'busy');
      return list({version:state.version ?? '',minecraft:'26.4.1',digest:state.ids.join(),
        registries:{'worldgen/biome':state.ids,block:{'demo:crystal':{axis:['x','y','z']}}},
        providers:{'special-entity':[],'terrain-transform':{}},incompleteBlocks:state.incomplete ?? []});
    }
    if(head==='mods' && state.mods) {
      if(!name) return list({digest:digest(JSON.stringify(state.mods)),format:129,worldgen:state.worldgen ?? {},
        mods:state.mods.map(({files,...mod})=>({kind:'mod',version:'',size:4096,sha256:digest('jar '+JSON.stringify(files)),...mod}))});
      const mod=state.mods.find(each=>each.id===name);
      if(mod) return this.part(zip(mod.files),'zip',url);
    }
    if(head==='land') {
      if(!state.land) throw new Refusal(500,'internal');
      if(!name) return list({digest:digest(JSON.stringify(state.land)),format:{data:129},
        dimensions:Object.entries(state.land).map(([id,files])=>({id,missing:[],
          biomes:Object.keys(files).flatMap(path=>/^data\/(.+)\/worldgen\/biome\/(.+)\.json$/.exec(path)?.slice(1).join(':') ?? [])}))});
      if(state.land[name]) return this.part(zip(state.land[name]),'zip',url);
    }
    throw new Refusal(404,'not-found');
  }
}

// One page's connection to the relay.
function connect(socket,servers) {
  let server;
  const link={streams:new Map(),send:frame=>socket.send(JSON.stringify(frame)),end(code,reason) {
    server?.sockets.delete(link);
    socket.close({code,reason});
  }};
  socket.onClose(()=>server?.sockets.delete(link));
  socket.onMessage(async text=>{
    const frame=JSON.parse(text), {id}=frame;
    if(frame.type==='subscribe') {
      server=servers.find(each=>each.fingerprint===frame.fingerprint);
      if(server?.relayGone) return link.end(1013,'capacity');
      server?.sockets.add(link);
      return link.send({type:'subscribed',online:server?.online ?? false});
    }
    if(frame.type==='close') return link.streams.delete(id);
    assert.equal(frame.type,'request');
    assert(Buffer.byteLength(text)<=1<<20,'A frame over the limit of the relay');
    if(!server?.online) return link.send({type:'response',id,status:503,body:{error:{code:'server-offline',message:''}}});
    const {open,...answer}=await server.answer(frame);
    if(!server.sockets.has(link)) return;
    link.send({type:'response',id,...answer});
    if(!open) return;
    link.streams.set(id,open);
    link.send({type:'event',id,event:open});
  });
}

// A page of the site, with [servers] behind the relay. Everything else that it asks for is in `outside`.
async function visit(browser,{width=1440,height=width<500 ? 844 : 900,dark=true,servers=[],at='',...options}={}) {
  const context=await browser.newContext({viewport:{width,height},colorScheme:dark ? 'dark' : 'light',...options});
  const problems=[],logs=[],outside=[];
  await context.routeWebSocket(/./,socket=>{
    if(socket.url()===relay+'/app') return connect(socket,servers);
    outside.push(socket.url());
    socket.close();
  });
  await context.route(/^https?:/,route=>{
    const url=new URL(route.request().url());
    if(url.origin+'/'!==home) {
      outside.push(url.href);
      return route.abort();
    }
    const file=join(root,url.pathname==='/' ? 'index.html' : url.pathname);
    return route.fulfill(existsSync(file) ? {contentType:types[extname(file)],body:readFileSync(file)} : {status:404,body:''});
  });
  const page=await context.newPage();
  page.setDefaultTimeout(20_000);
  page.on('pageerror',error=>problems.push(error.stack || error.message));
  page.on('console',message=>logs.push(message.text()));
  const button=name=>page.getByRole('button',{name,exact:true}).last();
  const click=name=>button(name).click();
  const text=name=>page.getByText(name,{exact:true}).last();
  // On a phone the sides are behind the menu.
  const side=async name=>{
    if(!await button(name).isVisible()) await click('Toggle sidebar');
    await click(name);
  };
  const iris=async name=>{
    await side('Iris');
    await click(name);
  };
  const fits=async()=>assert(await page.evaluate(()=>document.body.scrollWidth<=innerWidth),`Wider than ${width}px`);
  await page.goto(home+at);
  await button('Create dimension').waitFor();
  return {servers,server:servers[0],context,page,width,button,click,text,side,visit:iris,fits,problems,logs,outside};
}

// Opens the pack of a server with these answers by its link.
async function open(browser,width,state) {
  const server=new Server(state), pack=Object.keys(server.state.packs)[0];
  const tab=await visit(browser,{width,servers:[server],at:new URL(server.link({pack})).hash});
  await tab.click('Pair');
  await tab.button('Shortcuts').waitFor();
  return tab;
}

// The secret of a link is nowhere but in the request that uses it, and a token only where the browser keeps it.
async function close({servers,context,page,problems,logs,outside}) {
  const {origins}=await context.storageState({indexedDB:true});
  const session=await page.evaluate(()=>Object.entries(sessionStorage));
  const kept=origins.flatMap(({localStorage,indexedDB})=>[...localStorage.map(({name,value})=>[name,value]),['',JSON.stringify(indexedDB)]]);
  const stored=[...kept,...session].filter(([name])=>!name.startsWith('iris.token.')).map(([,value])=>value);
  const history=page.url();
  for(const secret of servers.flatMap(server=>server.secrets)) {
    for(const text of [...stored,...logs,...outside,history]) assert(!text.includes(secret),'A secret of the link left the connection');
  }
  assert.deepEqual(problems,[]);
  await context.close();
}

module.exports={Server,close,connect,home,open,relay,studio,visit,zip};
