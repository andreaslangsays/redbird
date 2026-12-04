const {test,before,after}=require('node:test');
const assert=require('node:assert/strict');
const http=require('node:http');
const fs=require('node:fs/promises');
const path=require('node:path');
const {chromium,webkit}=require('playwright');

const root=path.resolve(__dirname,'..');
// Some static hosts serve unregistered extensions as binary downloads.
const types={'.html':'text/html','.js':'application/javascript','.css':'text/css',
  '.webmanifest':'application/manifest+json','.wasm':'application/wasm','.pcm':'application/octet-stream'};
let server,browser,url;

before(async()=>{
  server=http.createServer(async(request,response)=>{
    const pathname=new URL(request.url,'http://localhost').pathname;
    const filename=path.resolve(root,'.'+(pathname==='/'?'/index.html':pathname));
    if(!filename.startsWith(root+path.sep)){response.writeHead(403).end();return;}
    try{response.setHeader('Content-Type',types[path.extname(filename)]||'application/octet-stream');
      response.end(await fs.readFile(filename));
    }catch{response.writeHead(404).end();}
  });
  await new Promise((resolve,reject)=>server.listen(0,'127.0.0.1',resolve).on('error',reject));
  url='http://127.0.0.1:'+server.address().port;
  const channel=process.env.REDBIRD_BROWSER||'chrome';
  browser=channel==='webkit'?await webkit.launch({headless:true}):await chromium.launch({channel,headless:true});
});

after(async()=>{await browser?.close();await new Promise(resolve=>server?.close(resolve));});

test('HTTP playback uses the native AudioWorklet and continues after an offline reload',async()=>{
  const context=await browser.newContext();
  try{
    const page=await context.newPage(),errors=[];
    page.on('pageerror',error=>errors.push(error.message));
    await page.addInitScript(()=>{
      const Native=window.AudioContext;
      window.AudioContext=class extends Native {
        createAnalyser(){return window.__redbirdMeter=super.createAnalyser();}
      };
    });
    const ready=async()=>{
      await page.click('#play');
      await page.waitForFunction(()=>document.documentElement.dataset.audioEngine==='webassembly' ||
        document.querySelector('#notice.visible'));
      assert.equal(await page.locator('html').getAttribute('data-audio-engine'),'webassembly',
        await page.locator('#notice').textContent());
      await page.waitForFunction(()=>{
        const meter=window.__redbirdMeter,data=new Float32Array(256);
        meter?.getFloatTimeDomainData(data);
        return data.some(sample=>Math.abs(sample)>.0001);
      });
      await page.waitForFunction(()=>document.querySelector('#position').textContent!=='001:01');
    };
    await page.goto(url);
    await ready();
    assert.match(await page.locator('#engine-status').innerText(),/WASM/);
    await page.click('#stop');
    await page.waitForFunction(()=>{
      const data=new Float32Array(256);
      window.__redbirdMeter.getFloatTimeDomainData(data);
      return data.every(sample=>sample===0);
    });
    await page.evaluate(()=>navigator.serviceWorker.ready);
    await context.setOffline(true);
    await page.reload();
    await ready();
    assert.deepEqual(errors,[]);
  } finally {await context.close();}
});
