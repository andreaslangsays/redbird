/* Development-only integration checks. No browser package is shipped with the app. */
const {test,before,after}=require('node:test');
const assert=require('node:assert/strict');
const path=require('node:path');
const {pathToFileURL}=require('node:url');
const fs=require('node:fs/promises');
const {chromium}=require('playwright');
let browser;
const url=pathToFileURL(path.join(__dirname,'../index.html')).href;
before(async()=>{browser=await chromium.launch({channel:process.env.REDBIRD_BROWSER||'chrome',headless:true});});
after(async()=>{await browser?.close();});
async function page() {
 const p=await browser.newPage({viewport:{width:1440,height:1100},acceptDownloads:true});
 p.errors=[];p.on('pageerror',e=>p.errors.push(e.message));p.on('dialog',d=>d.accept());
 await p.addInitScript(()=>{
  window.__audioContexts=[];window.__analysers=[];
  const Native=window.AudioContext;
  window.AudioContext=class extends Native {
   constructor(...args){super(...args);window.__audioContexts.push(this);}
   createAnalyser(){const a=super.createAnalyser();window.__analysers.push(a);return a;}
  };
 });
 await p.goto(url);return p;
}
const state=p=>p.evaluate(()=>JSON.parse(localStorage.getItem('redbird-web-session-v1')));
const saveState=async p=>{await p.waitForTimeout(430);return state(p);};
async function rms(p) {return p.evaluate(()=>{const a=window.__analysers.at(-1);if(!a)return 0;const d=new Float32Array(a.fftSize);a.getFloatTimeDomainData(d);return Math.sqrt(d.reduce((s,x)=>s+x*x,0)/d.length);});}

test('file:// opens; bass edits, knobs, copy/paste and persistence work',async()=>{
 const p=await page();
 assert.equal(await p.title(),'Redbird — Web Microcomposer');
 assert.equal(await p.locator('[data-knob]').count(),28);
 // Toggle a rest into C2 and set both flags.
 await p.locator('[data-cell="bass"][data-step="3"][data-note="36"]').click();
 await p.locator('[data-cell="accent"][data-step="3"]').click();
 await p.locator('[data-cell="slide"][data-step="3"]').click();
 const k=p.locator('[data-knob="tracks.0.cutoff"]');await k.focus();await p.keyboard.press('ArrowUp');
 let s=await saveState(p);assert.equal(s.tracks[0].patterns[0][3].on,true);assert.equal(s.tracks[0].patterns[0][3].accent,true);assert.equal(s.tracks[0].patterns[0][3].slide,true);assert.equal(s.tracks[0].cutoff,.46);
 await p.locator('#synth-0 [data-action="copy"]').click();await p.locator('#synth-0 [data-pattern="7"]').click();await p.locator('#synth-0 [data-action="paste"]').click();
 s=await saveState(p);assert.deepEqual(s.tracks[0].patterns[7],s.tracks[0].patterns[0]);
 await p.reload();assert.equal(await p.locator('#synth-0 [data-pattern="7"]').getAttribute('class'),'active');
 await p.locator('#synth-0 [data-action="clear"]').click();s=await saveState(p);assert.ok(s.tracks[0].patterns[7].every(n=>!n.on));assert.ok(s.tracks[0].patterns[0].some(n=>n.on));
 assert.deepEqual(p.errors,[]);await p.close();
});

test('drum painting, accent, individual voice controls and mute/solo persist',async()=>{
 const p=await page();await p.locator('.editor-tabs [data-track="2"]').click();
 const cell=p.locator('[data-cell="drum"][data-voice="0"][data-step="1"]');
 await cell.click({modifiers:['Shift']});let s=await saveState(p);assert.equal(s.tracks[2].patterns[0][0][1],2);
 await p.locator('[data-cell="drum"][data-voice="0"][data-step="1"]').click({button:'right'});s=await saveState(p);assert.equal(s.tracks[2].patterns[0][0][1],1);
 const start=await p.locator('[data-cell="drum"][data-voice="5"][data-step="4"]').boundingBox();
 const end=await p.locator('[data-cell="drum"][data-voice="5"][data-step="7"]').boundingBox();
 await p.mouse.move(start.x+start.width/2,start.y+start.height/2);await p.mouse.down();await p.mouse.move(end.x+end.width/2,end.y+end.height/2,{steps:20});await p.mouse.up();
 await p.selectOption('#voice-select','5');await p.locator('[data-knob="tracks.2.voices.5.tune"]').focus();await p.keyboard.press('ArrowUp');
 await p.locator('#drum-2 [data-action="solo"]').click();await p.locator('#synth-0 [data-action="mute"]').click();
 s=await saveState(p);assert.deepEqual(s.tracks[2].patterns[0][5].slice(4,8),[1,1,1,1]);assert.equal(s.tracks[2].voices[5].tune,1);assert.equal(s.tracks[2].solo,true);assert.equal(s.tracks[0].mute,true);
 assert.deepEqual(p.errors,[]);await p.close();
});

test('real audio produces signal; transport stops, rewinds and restarts without errors',async()=>{
 const p=await page();await p.click('#play');await p.waitForTimeout(650);
 assert.equal(await p.locator('#transport-status').innerText(),'RUNNING');assert.notEqual(await p.locator('#position').innerText(),'001:01');assert.ok(await rms(p)>.0001,'real audio must be non-silent');
 await p.click('#stop');await p.waitForTimeout(100);assert.equal(await p.locator('#position').innerText(),'001:01');assert.equal(await p.locator('.playhead').count(),0);assert.ok(await rms(p)<.00001,'stop must silence output');
 await p.click('#play');await p.click('#rewind');await p.waitForTimeout(300);assert.equal(await p.locator('#transport-status').innerText(),'RUNNING');assert.ok(await rms(p)>.0001);
 for(let n=0;n<4;n++){await p.click('#stop');await p.click('#play');}
 await p.click('#stop');assert.deepEqual(p.errors,[]);await p.close();
});

test('song mode advances pattern slots and loops; changing mode keeps transport coherent',async()=>{
 const p=await page();await p.fill('#tempo','240');await p.locator('#tempo').press('Tab');
 for(let n=3;n>1;n--)await p.locator(`[data-action="remove-song"][data-index="${n}"]`).click();
 await p.locator('[data-song="repeats"][data-index="0"]').selectOption('1');await p.locator('[data-song="repeats"][data-index="1"]').selectOption('1');
 await p.click('#song-mode');await p.click('#play');await p.waitForTimeout(1200);
 assert.equal(await p.locator('[data-slot="1"]').getAttribute('class'),'song-slot current');
 assert.equal(await p.locator('#synth-0 [data-pattern="1"]').getAttribute('class'),'active');
 await p.waitForTimeout(1000);assert.equal(await p.locator('[data-slot="0"]').getAttribute('class'),'song-slot current');
 await p.click('#pattern-mode');await p.waitForTimeout(200);assert.equal(await p.locator('#transport-status').innerText(),'RUNNING');await p.click('#stop');
 assert.deepEqual(p.errors,[]);await p.close();
});

test('download/import roundtrip; invalid import preserves current session',async()=>{
 const p=await page();await p.fill('#session-title','Browser roundtrip');
 const pending=p.waitForEvent('download');await p.click('#save');const download=await pending;
 const raw=await fs.readFile(await download.path());const exported=JSON.parse(raw);assert.equal(exported.title,'Browser roundtrip');
 await p.click('#new');assert.equal(await p.locator('#session-title').inputValue(),'Untitled session');
 await p.setInputFiles('#file-input',{name:'test.redbirdweb',mimeType:'application/json',buffer:raw});await p.waitForTimeout(150);assert.equal(await p.locator('#session-title').inputValue(),'Browser roundtrip');
 await p.setInputFiles('#file-input',{name:'bad.json',mimeType:'application/json',buffer:Buffer.from('{"version":1}')});await p.waitForTimeout(150);assert.equal(await p.locator('#session-title').inputValue(),'Browser roundtrip');assert.match(await p.locator('#notice').innerText(),/Ungültige/);
 assert.deepEqual(p.errors,[]);await p.close();
});

test('narrow layouts keep document inside viewport; help and keyboard controls work',async()=>{
 const p=await page();
 for(const width of [320,390,768,1024,1440]){await p.setViewportSize({width,height:900});assert.ok(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),`document overflow at ${width}px`);}
 await p.click('#help');assert.ok(await p.locator('#help-dialog').isVisible());await p.keyboard.press('Escape');assert.equal(await p.locator('#help-dialog').isVisible(),false);
 await p.locator('h1').click();await p.keyboard.press('Space');await p.waitForTimeout(200);assert.equal(await p.locator('#transport-status').innerText(),'RUNNING');await p.keyboard.press('Space');assert.equal(await p.locator('#transport-status').innerText(),'STOPPED');
 assert.deepEqual(p.errors,[]);await p.close();
});

test('all 22 drum voices and both bass waveforms render finite, audible offline audio',async()=>{
 const p=await page();
 const results=await p.evaluate(async()=>{
  const measurements=[];
  for(let unit=0;unit<4;unit++) for(let voice=0;voice<(unit<2?2:11);voice++) {
   const s=RedbirdModel.createSession();s.fx.delayOn=false;s.fx.compOn=false;s.tracks[unit].wave=voice?'square':'sawtooth';
   const c=new OfflineAudioContext(2,44100,44100),a=new RedbirdAudio(()=>s,()=>{});a.ctx=c;
   a.noise=c.createBuffer(1,44100*2,44100);const noise=a.noise.getChannelData(0);for(let i=0;i<noise.length;i++)noise[i]=Math.random()*2-1;
   a.build();
   if(unit<2)a.bass(unit,{on:true,note:36,slide:false,accent:true},.03,.25);else a.drum(unit,voice,1,.03);
   const out=await c.startRendering(),d=out.getChannelData(0);let sum=0,peak=0,finite=true;
   for(const x of d){sum+=x*x;peak=Math.max(peak,Math.abs(x));finite=finite&&Number.isFinite(x);}
   measurements.push({unit,voice,rms:Math.sqrt(sum/d.length),peak,finite});
  }
  return measurements;
 });
 for(const r of results){assert.ok(r.finite,JSON.stringify(r));assert.ok(r.rms>.00005,JSON.stringify(r));assert.ok(r.peak<1,JSON.stringify(r));}
 assert.equal(results.length,26);assert.deepEqual(p.errors,[]);await p.close();
});

test('filter envelope decays between fast notes even with long decay setting',async()=>{
 const p=await page();
 const result=await p.evaluate(async()=>{
  const s=RedbirdModel.createSession();s.fx.delayOn=false;s.tracks[0].cutoff=.2;s.tracks[0].env=1;s.tracks[0].decay=1;
  const c=new OfflineAudioContext(2,44100,44100),a=new RedbirdAudio(()=>s,()=>{});a.ctx=c;a.build();
  a.bass(0,{on:true,note:36,accent:false,slide:false},.03,.06);
  a.bass(0,{on:true,note:36,accent:false,slide:false},.09,.06);
  let measured;
  const check=c.suspend(.08).then(async()=>{measured=a.basses[0].filter.frequency.value;await c.resume();});
  await c.startRendering();await check;
  return {measured,peak:70*Math.pow(160,.2)*8};
 });
 assert.ok(result.measured<result.peak*.95,'envelope must decay before next note: '+JSON.stringify(result));
 await p.close();
});

test('zero-level clap is silent and disabling PCF cancels queued modulation',async()=>{
 const p=await page();
 const result=await p.evaluate(async()=>{
  const s=RedbirdModel.createSession();s.fx.delayOn=false;s.fx.compOn=false;s.tracks[2].voices[6].level=0;
  const c=new OfflineAudioContext(2,44100,44100),a=new RedbirdAudio(()=>s,()=>{});a.ctx=c;
  a.noise=c.createBuffer(1,88200,44100);const n=a.noise.getChannelData(0);for(let i=0;i<n.length;i++)n[i]=Math.random()*2-1;
  a.build();a.drum(2,6,1,.03);
  // A lookahead filter event must not survive the user's OFF action.
  a.pcf.frequency.setTargetAtTime(116,.08,.012);s.fx.pcfOn=false;a.update();
  let cutoff;
  const check=c.suspend(.2).then(async()=>{cutoff=a.pcf.frequency.value;await c.resume();});
  const out=await c.startRendering();await check;const d=out.getChannelData(0);
  return {peak:Math.max(...d.map(Math.abs)),cutoff};
 });
 assert.ok(result.peak<.00001,'zero voice level must silence clap: '+JSON.stringify(result));
 assert.ok(result.cutoff>20000,'PCF OFF must bypass all pending modulation: '+JSON.stringify(result));
 await p.close();
});

test('synth piano roll scrolls through C1–C6, keeps flags visible and preserves position after edits',async()=>{
 const p=await page();
 const roll=p.locator('.piano-scroll');
 assert.equal(await roll.count(),1,'synth editor needs a vertical scroll viewport');
 assert.ok(await roll.evaluate(el=>el.scrollHeight>el.clientHeight*2));
 const initial=await roll.evaluate(el=>el.scrollTop);
 await roll.hover();await p.mouse.wheel(0,-120);await p.waitForTimeout(150);
 assert.ok(await roll.evaluate(el=>el.scrollTop)<initial,'mouse wheel must scroll the notes');
 await roll.evaluate(el=>el.scrollTop=0);
 await p.locator('[data-cell="bass"][data-step="3"][data-note="84"]').click();
 let s=await saveState(p);assert.equal(s.tracks[0].patterns[0][3].note,84);
 assert.equal(await roll.evaluate(el=>el.scrollTop),0,'editing must not reset scrolling');
 await roll.evaluate(el=>el.scrollTop=el.scrollHeight);
 const bottom=await roll.evaluate(el=>el.scrollTop);
 await p.locator('[data-cell="bass"][data-step="3"][data-note="24"]').click();
 s=await saveState(p);assert.equal(s.tracks[0].patterns[0][3].note,24);
 assert.equal(await roll.evaluate(el=>el.scrollTop),bottom);
 for(const flag of ['accent','slide']) {
   const viewport=await roll.boundingBox(),cell=await p.locator(`[data-cell="${flag}"][data-step="3"]`).boundingBox();
   assert.ok(cell.y>=viewport.y&&cell.y+cell.height<=viewport.y+viewport.height);
 }
 await p.selectOption('#octave','48');
 assert.ok(await roll.evaluate(el=>el.scrollTop>0&&el.scrollTop<el.scrollHeight-el.clientHeight));
 const savedPosition=await roll.evaluate(el=>el.scrollTop);
 await p.locator('.editor-tabs [data-track="1"]').click();
 await p.locator('.editor-tabs [data-track="0"]').click();
 assert.equal(await roll.evaluate(el=>el.scrollTop),savedPosition);
 assert.deepEqual(p.errors,[]);await p.close();
});

test('Android Chrome touch swipes scroll both editors without editing, while taps still edit',async()=>{
 const p=await browser.newPage({viewport:{width:393,height:851},isMobile:true,hasTouch:true,
   userAgent:'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36'});
 const errors=[];p.on('pageerror',e=>errors.push(e.message));await p.goto(url);
 await p.fill('#session-title','Android gestures');await saveState(p);
 const cdp=await p.context().newCDPSession(p);
 async function swipe(x,y,dx,dy) {
  await cdp.send('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[{x,y}]});
  for(let n=1;n<=10;n++){await cdp.send('Input.dispatchTouchEvent',{type:'touchMove',touchPoints:[{x:x+dx*n/10,y:y+dy*n/10}]});await p.waitForTimeout(20);}
  await cdp.send('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]});await p.waitForTimeout(450);
 }
 for(const track of [0,2]) {
  await p.locator(`.editor-tabs [data-track="${track}"]`).tap();
  const roll=p.locator('#editor .grid-scroll');await roll.scrollIntoViewIfNeeded();
  await roll.evaluate(el=>el.scrollLeft=0);
  const before=await state(p),box=await roll.boundingBox();
  await swipe(box.x+box.width-30,box.y+85,-210,0);
  assert.ok(await roll.evaluate(el=>el.scrollLeft)>100,'Android swipe must scroll horizontally');
  assert.deepEqual(await state(p),before,'swiping must not edit notes or drum steps');
  const left=await roll.evaluate(el=>el.scrollLeft);
  if(track===0) {
   const top=await roll.evaluate(el=>el.scrollTop);
   const box=await roll.boundingBox();await swipe(box.x+box.width/2,box.y+170,0,-85);
   assert.ok(await roll.evaluate(el=>el.scrollTop)>top,'vertical touch scrolling must still work');
   assert.deepEqual(await state(p),before);
  }
  // Tap the center of a visible cell. A fixed coordinate can hit the 1 px
  // grid gap after native scrolling has settled at a fractional offset.
  const target=await roll.evaluate(el=>{
    const viewport=el.getBoundingClientRect();
    return Array.from(el.querySelectorAll('[data-cell]')).map(cell=>{
      const r=cell.getBoundingClientRect(),x=r.x+r.width/2,y=r.y+r.height/2;
      return {cell,x,y,distance:Math.hypot(x-(viewport.x+viewport.width/2),y-(viewport.y+85))};
    }).filter(({cell,x,y})=>x>viewport.left+5&&x<viewport.right-5&&y>viewport.top+25&&y<Math.min(viewport.bottom-45,innerHeight-10)&&document.elementFromPoint(x,y)===cell)
      .sort((a,b)=>a.distance-b.distance).map(({x,y})=>({x,y}))[0]||null;
  });
  assert.ok(target,'tap must land on a grid cell');
  await p.touchscreen.tap(target.x,target.y);const after=await saveState(p);
  assert.notDeepEqual(after.tracks[track].patterns,before.tracks[track].patterns,'tap must edit');
  assert.ok(Math.abs(await roll.evaluate(el=>el.scrollLeft)-left)<2,'tap must preserve horizontal scroll');
 }
 assert.deepEqual(errors,[]);await p.close();
});

test('synth panels show LEDs, drum panel steps edit only the selected voice and synchronize the grid',async()=>{
 const p=await page();
 assert.equal(await p.locator('#synth-0 .mini-steps button, #synth-1 .mini-steps button').count(),0,'synth preview must not look interactive');
 assert.equal(await p.locator('#synth-0 .step-led, #synth-1 .step-led').count(),32);
 for(const track of [2,3]) {
  await p.locator(`#drum-${track} [data-action="voice"][data-voice="5"]`).click();
  await p.fill('#session-title','Panel editing');const before=await saveState(p);
  const step=p.locator(`#drum-${track} .mini-steps [data-step="1"]`);
  assert.equal(await step.getAttribute('aria-pressed'),'false');
  await step.click();let s=await saveState(p);
  assert.equal(s.tracks[track].patterns[0][5][1],1);
  assert.equal(await p.locator('[data-cell="drum"][data-voice="5"][data-step="1"]').getAttribute('aria-pressed'),'true');
  await step.click();s=await saveState(p);assert.equal(s.tracks[track].patterns[0][5][1],2);
  await step.click();s=await saveState(p);assert.equal(s.tracks[track].patterns[0][5][1],0);
  for(let v=0;v<11;v++)if(v!==5)assert.deepEqual(s.tracks[track].patterns[0][v],before.tracks[track].patterns[0][v]);
  // Drum 808 kicks must not light the selected, empty rimshot step.
  if(track===2)assert.equal(await p.locator(`#drum-${track} .mini-steps [data-step="0"]`).getAttribute('aria-pressed'),'false');
 }
 assert.deepEqual(p.errors,[]);await p.close();
});

test('4-track visual timeline supports adding, repeating, moving and deleting blocks; desktop .redbirdsong export/import works',async()=>{
 const p=await page();
 assert.equal(await p.locator('#song-timeline .tl-row').count(),4);
 const firstBlock=p.locator('#song-timeline .tl-row[data-unit="0"] .tl-block').first();
 await firstBlock.click();
 await p.locator('.tl-inspector [data-action="tl-rep"][data-delta="-1"]').click();
 let s=await saveState(p);
 assert.equal(s.arrangement.tracks[0][0].durationBeats,12);
 await p.locator('.tl-inspector [data-action="tl-delete"]').click();
 s=await saveState(p);
 assert.equal(s.arrangement.tracks[0][0].startBeat,16);
 const t1CountBefore=s.arrangement.tracks[1].length;
 await p.locator('#song-timeline .tl-row[data-unit="1"] .tl-block-remove').first().click();
 s=await saveState(p);
 assert.equal(s.arrangement.tracks[1].length,t1CountBefore-1);
 await p.fill('#session-title','iPad Desktop Bridge');
 const pending=p.waitForEvent('download');
 await p.click('#export-desktop');
 const download=await pending;
 assert.match(download.suggestedFilename(),/\.redbirdsong$/);
 const raw=await fs.readFile(await download.path());
 const doc=JSON.parse(raw);
 assert.equal(doc.format,'Redbird.song');
 assert.equal(doc.version,6);
 await p.click('#new');
 await p.setInputFiles('#file-input',{name:'bridge.redbirdsong',mimeType:'application/json',buffer:raw});
 await p.waitForTimeout(150);
 s=await state(p);
 assert.equal(s.arrangement.tracks[1].length,t1CountBefore-1);
 assert.deepEqual(p.errors,[]);await p.close();
});

test('engine selectors are independent and persist across reloads and live switching',async()=>{
 const p=await page();
 const first=p.locator('[data-engine-track="0"]'),second=p.locator('[data-engine-track="1"]');
 assert.equal(await first.count(),1);
 assert.equal(await first.locator('option').count(),6);
 await first.selectOption('4');await second.selectOption('5');
 let s=await saveState(p);
 assert.deepEqual(s.tracks.slice(0,2).map(t=>t.synthPatch.kind),[4,5]);
 await p.reload();
 assert.equal(await first.inputValue(),'4');assert.equal(await second.inputValue(),'5');
 await p.locator('#synth-0 [data-action="solo"]').click();
 await p.click('#play');
 await first.selectOption('3');
 await p.waitForTimeout(450);
 assert.equal(await p.locator('#transport-status').innerText(),'RUNNING');
 assert.ok(await rms(p)>.0001);
 await p.click('#stop');
 assert.deepEqual(p.errors,[]);
 await p.close();
});

test('all six engines render finite, audible and distinct offline signals',async()=>{
 const p=await page();
 const results=await p.evaluate(async()=>{
  const fingerprints=[];
  for(let kind=0;kind<6;kind++){
   const s=RedbirdModel.createSession();
   s.tracks[0].synthPatch={kind,attack:.01,release:.2,sustain:.75,shape:.5,spread:.35,motion:.3};
   s.fx.delayOn=false;s.fx.compOn=false;
   const c=new OfflineAudioContext(2,22050,44100),a=new RedbirdAudio(()=>s,()=>{});
   a.ctx=c;a.build();
   a.bass(0,{on:true,note:48,slide:true,accent:true},.03,.12);
   a.bass(0,{on:true,note:55,slide:false,accent:false},.15,.12);
   const out=await c.startRendering(), samples=out.getChannelData(0);
   fingerprints.push({
    finite:samples.every(Number.isFinite),
    rms:Math.sqrt(samples.reduce((sum,x)=>sum+x*x,0)/samples.length),
    shape:[...samples.slice(6000,6256)].map(x=>x.toFixed(5)).join(',')
   });
  }
  return fingerprints;
 });
 for(const result of results)assert.ok(result.finite&&result.rms>.0001&&result.rms<.5);
 assert.equal(new Set(results.map(result=>result.shape)).size,6);
 assert.deepEqual(p.errors,[]);
 await p.close();
});
