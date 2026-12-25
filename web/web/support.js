// Script tags load app data because they also work from disk.
(() => {
  const attempt = (path, seconds) => new Promise((resolve, reject) => {
    const script = document.createElement('script');
    let data;
    const finish = (done, value) => {
      clearTimeout(timer);
      script.remove();
      done(value);
    };
    const timer = setTimeout(() => finish(reject, new Error('No answer for ' + path)), seconds * 1000);
    script.receive = value => { data = value; };
    script.onload = () => finish(resolve, data);
    script.onerror = () => finish(reject, new Error('Missing ' + path));
    script.src = path;
    document.head.append(script);
  });
  const locate = name => {
    const folder = name.slice(0, name.indexOf('/') + 1);
    return folder ? irisFiles[folder] + name.slice(folder.length) : irisFiles[name];
  };
  window.irisPath = locate;
  window.irisScript = async (name, seconds) => {
    const path = locate(name) + '.js';
    try {
      return await attempt(path, seconds);
    } catch (error) {
      console.warn(String(error));
      // A browser may keep the 404 of a file that a deploy was still copying.
      return attempt(path + '?retry=' + Date.now(), seconds);
    }
  };
  window.irisData = async (name, seconds) => {
    const binary = atob(await irisScript(name, seconds));
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < bytes.length; i++) bytes[i] = binary.charCodeAt(i);
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
    return new Uint8Array(await new Response(stream).arrayBuffer());
  };
})();

// Move the live Jaspr subtree into its own document. The parent retains
// its mount point so dock/close can restore it before reconciliation.
window.irisOpenPane = (name,width,height,closed) => {
  const popup = window.open('about:blank','_blank','popup,width='+width+',height='+height);
  if (!popup) return null;
  const doc = popup.document;
  doc.title = name + ' — Iris Studio';
  const base = doc.createElement('base');
  base.href = document.baseURI;
  doc.head.append(base);
  for (const css of document.querySelectorAll('style,link[rel=stylesheet]')) {
    doc.head.append(css.cloneNode(true));
  }
  doc.body.className = 'arcane-ui';
  let parent, child, ended = false;
  const restore = () => {
    if (child && parent && child.parentNode === doc.body) parent.append(child);
  };
  const close = () => {
    restore();
    if (!popup.closed) popup.close();
  };
  window.addEventListener('pagehide',close);
  popup.onpagehide = () => {
    restore();
    window.removeEventListener('pagehide',close);
    if (!ended) closed();
    ended = true;
  };
  return (node) => {
    if (!node) { ended = true; close(); return; }
    if (ended || popup.closed) return;
    const theme = node.closest('.arcane-ui');
    if (theme) doc.body.style.cssText = theme.style.cssText;
    doc.body.style.margin = '0';
    if (parent === node && child) return;
    restore();
    parent = node;
    child = node.firstElementChild;
    if (child) doc.body.append(child);
  };
};
