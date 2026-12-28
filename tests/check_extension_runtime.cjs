const assert = require('node:assert/strict');
const [port, id] = process.argv.slice(2);
const base = 'http://127.0.0.1:' + port;
const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
async function main() {
  const url = 'chrome-extension://' + id + '/shell.html';
  const target = await fetch(base + '/json/new?' + encodeURIComponent(url), {method:'PUT'}).then(r => r.json());
  const socket = new WebSocket(target.webSocketDebuggerUrl);
  let next = 0;
  const pending = new Map();
  socket.addEventListener('message', e => {
    const data = JSON.parse(e.data);
    if (!pending.has(data.id)) return;
    const {resolve, reject} = pending.get(data.id);
    pending.delete(data.id);
    if (data.error) reject(Error(JSON.stringify(data.error)));
    else resolve(data.result);
  });
  await new Promise((resolve,reject) => {
    socket.addEventListener('open', resolve, {once:true});
    socket.addEventListener('error', reject, {once:true});
  });
  const call = (method, params={}) => new Promise((resolve,reject) => {
    const id = ++next;
    pending.set(id, {resolve,reject});
    socket.send(JSON.stringify({id,method,params}));
  });
  const evaluate = async expression => {
    const result = await call('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});
    if (result.exceptionDetails) throw Error(JSON.stringify(result.exceptionDetails));
    return result.result.value;
  };
  try {
    let ready = false;
    for (let i=0;i<60;i++) {
      ready = await evaluate("document.readyState === 'complete' && typeof chrome !== 'undefined' && !!chrome.runtime?.id && !!document.querySelector('iframe[title=Music]')?.contentDocument?.getElementById('extractCurrent')");
      if (ready) break;
      await delay(250);
    }
    assert(ready, 'Installed extension failed to load');
    assert.equal(await evaluate('chrome.runtime.id'),id);
    const version = await evaluate("chrome.runtime.getManifest().version_name || chrome.runtime.getManifest().version");
    for (const feature of ['Music', 'Video', 'Link']) {
      const badge = await evaluate(`document.querySelector('iframe[title="${feature}"]').contentDocument.querySelector('[data-app-version]').textContent`);
      assert.equal(badge, 'v' + version, feature + ' version differs');
      const visible = await evaluate(`!document.querySelector('iframe[title="${feature}"]').contentDocument.querySelector('[data-app-version]').hidden`);
      assert(visible, feature + ' version hidden');
    }
    console.log('PASS: all three panels display the installed manifest version ' + version);
    const perms = await evaluate('chrome.runtime.getManifest().permissions');
    assert.deepEqual(perms.slice().sort(),['activeTab','nativeMessaging','scripting','tabs']);
    const info = await evaluate("chrome.tabs.query({active:true,currentWindow:true}).then(tabs=>tabs.map(t=>({url:t.url,title:t.title})))");
    assert(info.length && typeof info[0].url==='string','tabs permission failed');
    const responses = await evaluate(String.raw`(async()=>{
      const results = [];
      for(const [title,feature] of [['Music','music'],['Video','video']]) {
        const frame = document.querySelector('iframe[title="'+title+'"]').contentWindow;
        results.push(await new Promise(resolve => frame.chrome.runtime.sendNativeMessage(
          'com.media_toolkit.'+feature,{url:[]},response=>resolve({feature,error:frame.chrome.runtime.lastError?.message||'',response})
        )));
      }
      return results;
    })()`);
    for(const item of responses) {
      assert.equal(item.error,'',JSON.stringify(item));
      assert.equal(item.response?.status,'error',JSON.stringify(item));
    }
    const switched = await evaluate("document.querySelector('[data-tab=Video]').click(); !document.querySelector('iframe[title=Video]').hidden && document.querySelector('iframe[title=Music]').hidden");
    assert(switched,'tab switching failed');
    console.log('PASS: real extension ID, reduced permissions, tabs and both native host responses');
  } finally { socket.close(); }
}
main().catch(e=>{console.error(e);process.exitCode=1;});
