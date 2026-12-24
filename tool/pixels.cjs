// A picture that keeps changing is a canvas and any other one is an image.
// Both carry the same name, and both are compared by the pixels they show.
const named = name => ':is(canvas[aria-label="'+name+'"],img[alt="'+name+'"])';
const picture = (page,name) => page.locator(named(name));

const readPicture = locator => locator.evaluate(async node=>{
  if(node.localName==='img') await node.decode();
  const copy=document.createElement('canvas');
  copy.width=node.naturalWidth || node.width;
  copy.height=node.naturalHeight || node.height;
  copy.getContext('2d').drawImage(node,0,0);
  const box=node.getBoundingClientRect(), pixels=copy.toDataURL(), width=copy.width;
  copy.width=copy.height=0;
  return {pixels,width,place:[box.left,box.top,box.width,box.height].map(Math.round).join()};
});

async function until(locator,test,message) {
  const deadline=Date.now()+15000;
  for(;;) {
    // The view may replace the element while it is read.
    const now=await readPicture(locator).catch(()=>null);
    if(now && test(now)) return now;
    if(Date.now()>deadline) throw new Error(message);
    await locator.page().waitForTimeout(60);
  }
}

// Zooming scales the old picture first. New samples appear in the old place.
const changed = (locator,old) => until(locator,
  now=>now.pixels!==old.pixels && now.place===old.place,'The picture did not change');
const restored = (locator,old,message='The picture did not return') => until(locator,
  now=>now.pixels===old.pixels,message);

// A new view is measured after its first frame, so it can still move or grow.
const steady = locator => {
  let last=null;
  return until(locator,now=>{
    const same=last?.pixels===now.pixels && last.place===now.place;
    last=now;
    return same;
  },'The picture did not come to rest');
};

module.exports={picture,readPicture,until,changed,restored,steady};
