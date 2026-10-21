/* Redbird Web session format. No DOM or audio dependencies. */
(function (root) {
  'use strict';
  const VOICES = ['Bass drum', 'Snare', 'Low tom', 'Mid tom', 'High tom', 'Rimshot', 'Clap', 'Cowbell', 'Cymbal', 'Open hat', 'Closed hat'];
  const clone = value => JSON.parse(JSON.stringify(value));
  const blankBass = () => Array.from({length:16}, () => ({on:false,note:36,accent:false,slide:false}));
  const blankDrums = () => Array.from({length:11}, () => Array(16).fill(0));
  function createSession() {
    return {
      version:1, title:'Untitled session', tempo:128, swing:0, mode:'pattern',
      tracks:Array.from({length:4}, (_,i) => ({
        type:i<2?'bass':i===2?'808':'909', pattern:0, level:i<2?.65:.8, pan:0, mute:false, solo:false,
        ...(i<2 ? {wave:'sawtooth',tune:0,cutoff:i===0?.52:.38,resonance:.48,env:.6,decay:.35,accent:.55}
          : {voices:VOICES.map(() => ({level:.8,tune:0,decay:.45}))}),
        patterns:Array.from({length:8},i<2?blankBass:blankDrums)
      })),
      fx:{volume:.72,distOn:false,drive:.22,pcfOn:false,pcfCutoff:.65,pcfRes:.35,pcfDepth:.5,pcfType:'lowpass',pcfPattern:0,
        delayOn:true,delayTime:3,feedback:.32,delayMix:.18,compOn:true,threshold:-18,ratio:4},
      song:[{pattern:0,repeats:4},{pattern:1,repeats:4},{pattern:2,repeats:4},{pattern:3,repeats:4}]
    };
  }
  function demo(which=0) {
    const s=createSession();
    s.title=['Midnight circuit','Warehouse 909','Amber drift'][which];
    s.tempo=[128,138,112][which];s.swing=[.12,.06,.28][which];
    s.tracks[0].cutoff=[.45,.62,.36][which];s.tracks[1].wave='square';
    s.tracks[1].level=.32;s.tracks[1].pan=.18;s.tracks[0].pan=-.12;
    s.fx.distOn=which===1;s.fx.delayMix=which===2?.3:.17;
    const melodies=[[36,36,48,36,39,36,43,46,36,48,36,39,43,36,34,39],
      [33,33,45,33,33,36,40,33,33,45,43,40,36,33,31,36],
      [38,50,45,38,41,45,48,41,38,45,50,53,48,45,41,36]];
    for(let p=0;p<8;p++) {
      for(let t=0;t<2;t++) s.tracks[t].patterns[p]=Array.from({length:16},(_,n)=>({
        on:t===0 ? (n%4!==3 || p%2===1) : [0,3,6,8,10,14].includes(n),
        note:melodies[which][(n+t*4+p*2)%16]+(t?12:0)+(p>=4?5:0),
        accent:n%4===0 || (p%2===1 && n===14), slide:[2,6,10,14].includes(n)
      }));
      const d=s.tracks[2].patterns[p], r=s.tracks[3].patterns[p];
      [0,4,8,12].forEach(n=>(which===1?r:d)[0][n]=n===0?2:1);
      [4,12].forEach(n=>{(which===1?r:d)[1][n]=2;r[6][n]=1;});
      for(let n=0;n<16;n+=2) (which===1?r:d)[10][n]=n%4===0?1:2;
      [2,6,10,14].forEach(n=>(which===1?r:d)[9][n]=1);
      if(p%2===1) {d[2][14]=1;d[4][15]=2;r[1][15]=1;}
      r[5][3]=1;r[5][11]=1;if(which===2){d[7][7]=1;d[7][15]=1;}
    }
    return s;
  }
  function validateSession(input) {
    const fail=()=>{throw new Error('Ungültige Redbird-Web-Datei: Format oder Werte stimmen nicht.');};
    const object=v=>v!==null && typeof v==='object' && !Array.isArray(v);
    const number=(v,min,max,integer=false)=>typeof v==='number' && Number.isFinite(v) && v>=min && v<=max && (!integer || Number.isInteger(v));
    const bool=v=>typeof v==='boolean';
    if(!object(input) || input.version!==1 || typeof input.title!=='string' || input.title.length>100 ||
      !number(input.tempo,60,240) || !number(input.swing,0,.6) || !['pattern','song'].includes(input.mode) ||
      !Array.isArray(input.tracks) || input.tracks.length!==4 || !object(input.fx) || !Array.isArray(input.song) || input.song.length<1 || input.song.length>64) fail();
    input.tracks.forEach((t,i)=>{
      if(!object(t) || t.type!==['bass','bass','808','909'][i] || !number(t.pattern,0,7,true) || !number(t.level,0,1) ||
        !number(t.pan,-1,1) || !bool(t.mute) || !bool(t.solo) || !Array.isArray(t.patterns) || t.patterns.length!==8) fail();
      if(i<2) {
        if(!['sawtooth','square'].includes(t.wave) || !number(t.tune,-12,12,true) ||
          !['cutoff','resonance','env','decay','accent'].every(k=>number(t[k],0,1))) fail();
        t.patterns.forEach(p=>{
          if(!Array.isArray(p)||p.length!==16) fail();
          p.forEach(n=>{if(!object(n)||!bool(n.on)||!bool(n.accent)||!bool(n.slide)||!number(n.note,24,84,true))fail();});
        });
      } else {
        if(!Array.isArray(t.voices)||t.voices.length!==11)fail();
        t.voices.forEach(v=>{if(!object(v)||!number(v.level,0,1)||!number(v.tune,-12,12,true)||!number(v.decay,0,1))fail();});
        t.patterns.forEach(p=>{
          if(!Array.isArray(p)||p.length!==11)fail();
          p.forEach(row=>{if(!Array.isArray(row)||row.length!==16||!row.every(v=>number(v,0,2,true)))fail();});
        });
      }
    });
    const f=input.fx;
    if(!['volume','drive','pcfCutoff','pcfRes','pcfDepth','delayMix'].every(k=>number(f[k],0,1)) ||
      !['distOn','pcfOn','delayOn','compOn'].every(k=>bool(f[k])) || !number(f.feedback,0,.85) ||
      !number(f.delayTime,0,5,true) || !number(f.pcfPattern,0,3,true) || !['lowpass','bandpass'].includes(f.pcfType) ||
      !number(f.threshold,-48,0) || !number(f.ratio,1,20))fail();
    input.song.forEach(x=>{if(!object(x)||!number(x.pattern,0,7,true)||!number(x.repeats,1,8,true))fail();});
    // Copy only known fields. Imported extra keys never become runtime configuration.
    const out=createSession();
    for(const key of ['title','tempo','swing','mode'])out[key]=input[key];
    out.song=input.song.map(x=>({pattern:x.pattern,repeats:x.repeats}));
    out.tracks.forEach((t,i)=>{
      for(const key of Object.keys(t)) {
        if(key==='patterns') t.patterns=input.tracks[i].patterns.map(p=>i<2?p.map(n=>({on:n.on,note:n.note,accent:n.accent,slide:n.slide})):p.map(r=>r.slice()));
        else if(key==='voices')t.voices=input.tracks[i].voices.map(v=>({level:v.level,tune:v.tune,decay:v.decay}));
        else t[key]=input.tracks[i][key];
      }
    });
    for(const key of Object.keys(out.fx))out.fx[key]=f[key];
    return out;
  }
  const stepDuration=(tempo,swing,step)=>15/tempo*(1+(step%2===0?swing:-swing));
  function songPosition(song,bar) {
    const total=song.reduce((sum,x)=>sum+x.repeats,0);
    let pos=((bar%total)+total)%total;
    for(let index=0;index<song.length;index++) {
      if(pos<song[index].repeats)return {index,pattern:song[index].pattern,repeat:pos+1};
      pos-=song[index].repeats;
    }
  }
  const api={VOICES,clone,blankBass,blankDrums,createSession,demo,validateSession,stepDuration,songPosition};
  if(typeof module!=='undefined'&&module.exports)module.exports=api;
  root.RedbirdModel=api;
})(typeof globalThis==='undefined'?window:globalThis);
