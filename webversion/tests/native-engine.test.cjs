const {test}=require('node:test');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const path=require('node:path');

test('bundled WebAssembly exposes the Redbird renderer and stereo output',()=>{
  const binary=readFileSync(path.join(__dirname,'../native/redbird.wasm'));
  const module=new WebAssembly.Module(binary);
  const exports=WebAssembly.Module.exports(module).map(entry=>entry.name);
  for(const name of ['redbird_engine_trigger_bass','redbird_engine_drum_step','rb_web_create','rb_web_render','rb_web_left','rb_web_right'])
    assert.ok(exports.includes(name),name);
});

const bank=Uint8Array.from(readFileSync(path.join(__dirname,'../native/factory.pcm'))).buffer;
const wasm=readFileSync(path.join(__dirname,'../native/redbird.wasm'));
const model=require('../model.js');
const rms=samples=>Math.sqrt(samples.reduce((sum,x)=>sum+x*x,0)/samples.length);
const audio=async()=>{
  const {NativeEngine}=await import('../native/engine.mjs');
  const {NativeSequencer}=await import('../native/sequencer.mjs');
  return {NativeEngine,NativeSequencer};
};

test('six synth engines and both drum banks produce distinct native signals',async()=>{
  const {NativeEngine,NativeSequencer}=await audio();
  const render=(unit,kind,voice)=>{
    const player=new NativeSequencer(new NativeEngine(wasm,bank,48000),48000,()=>{});
    const session=model.createSession();
    session.fx.delayOn=false;
    session.fx.compOn=false;
    session.tracks[unit].solo=true;
    if(unit<2)session.tracks[unit].synthPatch.kind=kind;
    player.update(session);
    player.audition(unit,voice);
    const left=new Float32Array(8192),right=new Float32Array(left.length);
    player.process(left,right,0);
    assert.ok(left.every(Number.isFinite));
    assert.ok(rms(left)>.0001,'audible voice '+unit+' / '+kind+' / '+voice);
    return left;
  };
  const synths=Array.from({length:6},(_,kind)=>render(0,kind,48));
  for(let a=0;a<synths.length;a++)for(let b=a+1;b<synths.length;b++) {
    assert.ok(synths[a].some((sample,i)=>Math.abs(sample-synths[b][i])>.0001),'different synth engines');
  }
  for(let unit=2;unit<4;unit++)for(let voice=0;voice<11;voice++)render(unit,0,voice);
});

test('WASM transport has stable PCM and playhead across host render partitions',async()=>{
  const {NativeEngine,NativeSequencer}=await audio();
  const render=chunks=>{
    const events=[],player=new NativeSequencer(new NativeEngine(wasm,bank,44100),44100,event=>events.push(event));
    const session=model.demo(0);
    session.tracks[3].patterns[0][1][0]=4;
    player.update(session);player.start();
    const length=44100,left=new Float32Array(length),right=new Float32Array(length);
    for(let offset=0,i=0;offset<length;i++){
      const count=Math.min(chunks[i%chunks.length],length-offset);
      player.process(left.subarray(offset,offset+count),right.subarray(offset,offset+count),offset);
      offset+=count;
    }
    player.stop();
    const silent=new Float32Array(128).fill(1);
    player.process(silent,new Float32Array(128),length);
    assert.ok(silent.every(sample=>sample===0));
    return {left,right,events};
  };
  const regular=render([128]),irregular=render([1,31,127,256,93]);
  assert.ok(rms(regular.left)>.0001);
  assert.ok(regular.left.some((sample,i)=>sample!==regular.right[i]));
  assert.deepEqual(regular,irregular);
});

test('Desktop exchange preserves the original low and high 909 flams',()=>{
  const session=model.createSession();
  session.tracks[3].patterns[0][1][3]=3;
  session.tracks[3].patterns[0][1][7]=4;
  const desktop=model.toDesktopSong(session);
  assert.equal(desktop.patterns909[0].steps[2][3],3);
  assert.equal(desktop.patterns909[0].steps[2][7],4);
  assert.deepEqual(model.fromDesktopSong(desktop).tracks[3].patterns[0][1],session.tracks[3].patterns[0][1]);
});

test('Desktop exchange preserves hidden DSP settings and validates converted selections',()=>{
  const source=model.createSession();
  source.nativeSettings={12288:1,20493:.25};
  source.tracks[0].patterns[0][0]={on:true,note:48,accent:true,slide:false,gate:.36};
  const desktop=model.toDesktopSong(source);
  const restored=model.validateSession(desktop);
  assert.deepEqual(restored.nativeSettings,source.nativeSettings);
  assert.equal(restored.tracks[0].patterns[0][0].gate,.36);
  restored.nativeSettings[12288]=.75;
  assert.throws(()=>model.validateSession(restored),/Ungültige Redbird-Web-Datei/);
  desktop.selections[0]=1.5;
  assert.throws(()=>model.validateSession(desktop),/Ungültige Redbird-Web-Datei/);
});
