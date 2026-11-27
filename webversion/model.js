/* Redbird Web session format & Desktop (.redbirdsong) bridge. No DOM or audio dependencies. */
(function (root) {
  'use strict';
  const EXTRA_DSP = new Map([
    [0x3000,0],[0x3001,0],[0x3002,0],[0x3003,0],[0x3004,0],
    [0x4003,.5],[0x4007,.5],[0x5008,.5],[0x500b,0],[0x500d,.5],[0x5010,.5]
  ]);
  const EXTRA_SWITCHES = new Set([0x3000,0x3001,0x3002,0x3003,0x3004,0x500b]);
  const WEB_TO_909 = [1,2,3,4,5,6,7,11,10,9,8];
  const VOICES = ['Bass drum', 'Snare', 'Low tom', 'Mid tom', 'High tom', 'Rimshot', 'Clap', 'Cowbell', 'Cymbal', 'Open hat', 'Closed hat'];
  const VOICES_909 = VOICES.map((name,i)=>i===7?'Ride':i===8?'Crash':name);
  const voiceNames = unit=>unit===3?VOICES_909:VOICES;
  const clone = value => JSON.parse(JSON.stringify(value));
  const blankBass = () => Array.from({length:16}, () => ({on:false,note:36,accent:false,slide:false}));
  const blankDrums = () => Array.from({length:11}, () => Array(16).fill(0));

  // Indices match SynthEngineKind.rawValue in Redbird.song documents.
  const SYNTH_ENGINES = ['Acid Bass', 'Mini-3', 'Juno DCO', 'Supersaw', 'FM 2', 'Wavetable'];
  const defaultSynthPatch = () => ({kind:0,attack:.01,release:.2,sustain:.75,shape:.5,spread:.35,motion:.3});
  function readSynthPatch(input, fail) {
    const patch=defaultSynthPatch();
    if(input===undefined)return patch;
    if(input===null||typeof input!=='object'||Array.isArray(input)||
       !Number.isInteger(input.kind)||input.kind<0||input.kind>=SYNTH_ENGINES.length)fail();
    for(const key of Object.keys(patch)) {
      const value=input[key];
      if(key!=='kind'&&(!Number.isFinite(value)||value<0||value>1))fail();
      patch[key]=value;
    }
    return patch;
  }

  function createSession() {
    return {
      version:1, title:'Untitled session', tempo:128, swing:0, mode:'pattern',
      tracks:Array.from({length:4}, (_,i) => ({
        type:i<2?'bass':i===2?'808':'909', pattern:0, level:i<2?.65:.8, pan:0, mute:false, solo:false,
        ...(i<2 ? {synthPatch:defaultSynthPatch(),wave:'sawtooth',tune:0,cutoff:i===0?.52:.38,resonance:.48,env:.6,decay:.35,accent:.55}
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

  function songToArrangement(song, loop=true) {
    let nextId=1, beat=0;
    const tracks=[[],[],[],[]];
    for(const slot of song) {
      const duration=slot.repeats*4;
      for(let u=0;u<4;u++) {
        tracks[u].push({id:nextId++, pattern:slot.pattern, startBeat:beat, durationBeats:duration});
      }
      beat+=duration;
    }
    return {loop:Boolean(loop), tracks};
  }

  function validateArrangement(arr) {
    const object=v=>v!==null && typeof v==='object' && !Array.isArray(v);
    const number=(v,min,max,integer=false)=>typeof v==='number' && Number.isFinite(v) && v>=min && v<=max && (!integer || Number.isInteger(v));
    if(!object(arr) || !Array.isArray(arr.tracks) || arr.tracks.length!==4) return null;
    if(arr.loop!==undefined && typeof arr.loop!=='boolean') return null;
    let nextId=1;
    const seen=new Set();
    const outTracks=[[],[],[],[]];
    for(let u=0;u<4;u++) {
      const track=arr.tracks[u];
      if(!Array.isArray(track) || track.length>256) return null;
      const sorted=track.slice().sort((a,b)=>(a?.startBeat??0)-(b?.startBeat??0));
      let prevEnd=0;
      for(const b of sorted) {
        if(!object(b) || !number(b.pattern,0,7,true) || !number(b.startBeat,0,65532) || !number(b.durationBeats,4,65536)) return null;
        if(b.startBeat<prevEnd || b.startBeat+b.durationBeats>65536) return null;
        let id=typeof b.id==='number' && Number.isInteger(b.id) && b.id>0 && !seen.has(b.id) ? b.id : 0;
        while(!id || seen.has(id)) id=nextId++;
        seen.add(id);
        outTracks[u].push({id, pattern:b.pattern, startBeat:b.startBeat, durationBeats:b.durationBeats});
        prevEnd=b.startBeat+b.durationBeats;
      }
    }
    return {loop:arr.loop!==false, tracks:outTracks};
  }

  function fromDesktopSong(doc) {
    const fail=()=>{throw new Error('Ungültige Redbird-Desktop-Datei (.redbirdsong).');};
    const object=v=>v!==null && typeof v==='object' && !Array.isArray(v);
    if(!object(doc) || !['Redbird.song','Redbird338.song'].includes(doc.format) || typeof doc.title!=='string') fail();
    if(!Array.isArray(doc.patterns303One) || !Array.isArray(doc.patterns303Two) ||
       !Array.isArray(doc.patterns808) || !Array.isArray(doc.patterns909) ||
       doc.patterns303One.length<8 || doc.patterns303Two.length<8 || doc.patterns808.length<8 || doc.patterns909.length<8) fail();
    const s=createSession();
    s.title=doc.title.slice(0,100)||'Desktop Session';
    if(Array.isArray(doc.selections) && doc.selections.length===4) {
      for(let i=0;i<4;i++) s.tracks[i].pattern=Math.max(0,Math.min(7,Number(doc.selections[i])||0));
    }
    const params=new Map();
    if(Array.isArray(doc.parameters)) {
      for(const p of doc.parameters) if(object(p)&&typeof p.address==='number'&&typeof p.value==='number'&&Number.isFinite(p.value)) params.set(p.address,p.value);
    }
    const getP=(addr,def)=>params.has(addr)?params.get(addr):def;
    const clamp=(v,min,max)=>Math.max(min,Math.min(max,v));
    s.tempo=Math.round(clamp(getP(0x6000,128),60,240));
    s.swing=Number(clamp(getP(0x6001,0),0,.6).toFixed(2));

    // Synths
    if(doc.synthPatches!=null&&(!Array.isArray(doc.synthPatches)||doc.synthPatches.length!==2))fail();
    for(let u=0;u<2;u++) {
      const base=u===0?0x1000:0x2000;
      const t=s.tracks[u];
      t.synthPatch=readSynthPatch(doc.synthPatches?.[u],fail);
      t.tune=Math.round(clamp((getP(base+0,.5)-.5)*24,-12,12));
      t.cutoff=Number(clamp(getP(base+1,u===0?.52:.38),0,1).toFixed(2));
      t.resonance=Number(clamp(getP(base+2,.48),0,1).toFixed(2));
      t.env=Number(clamp(getP(base+3,.6),0,1).toFixed(2));
      t.decay=Number(clamp(getP(base+4,.35),0,1).toFixed(2));
      t.accent=Number(clamp(getP(base+5,.55),0,1).toFixed(2));
      t.wave=getP(base+6,0)>.5?'square':'sawtooth';
      t.level=Number(clamp(getP(base+7,.65),0,1).toFixed(2));
      t.pan=Number(clamp(getP(base+8,.5)*2-1,-1,1).toFixed(2));
      t.mute=getP(base+10,1)<.5;
      const srcPatterns=u===0?doc.patterns303One:doc.patterns303Two;
      for(let p=0;p<8;p++) {
        const sp=srcPatterns[p];
        if(object(sp)&&Array.isArray(sp.steps)&&sp.steps.length>=16) {
          t.patterns[p]=Array.from({length:16},(_,n)=>{
            const st=sp.steps[n]||{};
            const oct=st.isUp&&!st.isDown?1:st.isDown&&!st.isUp?-1:(typeof st.octave==='number'?st.octave:0);
            const midi=clamp(36+(Number(st.note)||0)+oct*12,24,84);
            const note={on:!st.isRest, note:midi, accent:Boolean(st.isAccent), slide:Boolean(st.isSlide)};
            if(Number.isFinite(st.gateFraction)&&Math.abs(st.gateFraction-.6)>1e-6) {
              note.gate=clamp(st.gateFraction,.05,1);
            }
            return note;
          });
        }
      }
    }

    // Only import controls that this Web rack exposes. Normalized tone and
    // tune values share the widget's -12…+12 range.
    function fromVoiceControls(track,addresses) {
      for(let i=0;i<addresses.length;i++) {
        const [level,tune,decay]=addresses[i],voice=track.voices[i];
        if(level)voice.level=clamp(getP(level,voice.level),0,1);
        if(tune)voice.tune=Math.round(clamp((getP(tune,.5)-.5)*24,-12,12));
        if(decay)voice.decay=clamp(getP(decay,voice.decay),0,1);
      }
    }
    fromVoiceControls(s.tracks[2],[
      [0x3008,0x3006,0x3007],[0x300b,0x3009,0x300a],[0x300d,0x300c],[0x300f,0x300e],[0x3011,0x3010],
      [0x3012],[0x3013],[0x3014],[0x3017,0x3015,0x3016],[0x3019,null,0x3018],[0x301a]
    ]);
    fromVoiceControls(s.tracks[3],[
      [0x4005,0x4002,0x4004],[0x4009,0x4006,0x4008],[0x400c,0x400a,0x400b],[0x400f,0x400d,0x400e],
      [0x4012,0x4010,0x4011],[0x4013],[0x4014],[0x401b,0x401a],[0x4019,0x4018],
      [0x4017,null,0x4016],[0x4017,null,0x4015]
    ]);
    const readAccent=(track,pattern,row,max)=>{
      track.accentRows??=Array(8).fill(null);
      track.accentRows[pattern]=Array.from({length:16},(_,step)=>clamp(Math.trunc(Number(row?.[step])||0),0,max));
    };

    // 808
    s.tracks[2].level=Number(clamp(getP(0x301b,.8),0,1).toFixed(2));
    s.tracks[2].pan=Number(clamp(getP(0x301c,.5)*2-1,-1,1).toFixed(2));
    s.tracks[2].mute=getP(0x301e,1)<.5;
    if(params.has(0x3005))s.tracks[2].accentLevel=clamp(getP(0x3005,.5),0,1);
    for(let p=0;p<8;p++) {
      const dp=doc.patterns808[p];
      if(object(dp)&&Array.isArray(dp.steps)&&dp.steps.length===12) {
        const ac=dp.steps[0]||[];
        readAccent(s.tracks[2],p,ac,1);
        s.tracks[2].patterns[p]=Array.from({length:11},(_,v)=>Array.from({length:16},(_,n)=>{
          const hit=Boolean(dp.steps[v+1]&&dp.steps[v+1][n]);
          return hit?(ac[n]?2:1):0;
        }));
      }
    }

    // 909 (Native rows: 0:AC, 1:BD, 2:SD, 3:LT, 4:MT, 5:HT, 6:RS, 7:CP, 8:CH, 9:OH, 10:CC, 11:RC)
    s.tracks[3].level=Number(clamp(getP(0x401c,.8),0,1).toFixed(2));
    s.tracks[3].pan=Number(clamp(getP(0x401d,.5)*2-1,-1,1).toFixed(2));
    s.tracks[3].mute=getP(0x401f,1)<.5;
    if(params.has(0x4000))s.tracks[3].accentLevel=clamp(getP(0x4000,.5),0,1);
    if(params.has(0x4001))s.tracks[3].flamTime=clamp(getP(0x4001,.5),0,1);
    for(let p=0;p<8;p++) {
      const dp=doc.patterns909[p];
      if(object(dp)&&Array.isArray(dp.steps)&&dp.steps.length===12) {
        readAccent(s.tracks[3],p,dp.steps[0],3);
        s.tracks[3].patterns[p]=Array.from({length:11},(_,v)=>Array.from({length:16},(_,n)=>{
          const raw=Number(dp.steps[WEB_TO_909[v]]&&dp.steps[WEB_TO_909[v]][n])||0;
          return Number.isInteger(raw)?clamp(raw,0,4):0;
        }));
      }
    }

    // FX
    s.fx.volume=Number(clamp(getP(0x5000,.72),0,1).toFixed(2));
    s.fx.distOn=getP(0x500e,0)>.5;
    s.fx.drive=Number(clamp(getP(0x500f,.22),0,1).toFixed(2));
    s.fx.pcfOn=getP(0x5002,0)>.5;
    s.fx.pcfCutoff=Number(clamp(getP(0x5005,.65),0,1).toFixed(2));
    s.fx.pcfRes=Number(clamp(getP(0x5006,.35),0,1).toFixed(2));
    s.fx.pcfDepth=Number(clamp(getP(0x5007,.5),0,1).toFixed(2));
    s.fx.pcfType=getP(0x5004,0)>.5?'bandpass':'lowpass';
    s.fx.pcfPattern=clamp(Math.round(getP(0x5003,0)),0,54);
    s.fx.delayOn=getP(0x5009,1)>.5;
    const dSteps=Math.round(getP(0x500a,4));
    s.fx.delayTime=dSteps<=1?0:dSteps===2?1:dSteps===3?2:dSteps===4?3:dSteps<=6?4:5;
    s.fx.feedback=Number(clamp(getP(0x500c,.32),0,.85).toFixed(2));
    s.fx.compOn=getP(0x5011,1)>.5||getP(0x5001,1)>.5;
    s.fx.threshold=Math.round(clamp(getP(0x5013,.625)*48-48,-48,0));
    s.fx.ratio=Number(clamp(1+getP(0x5012,.16)*19,1,20).toFixed(1));

    if(object(doc.arrangement)&&Array.isArray(doc.arrangement.tracks)&&doc.arrangement.tracks.length===4) {
      s.mode=doc.arrangement.mode==='song'?'song':'pattern';
      let nextId=1;
      const tracks=[[],[],[],[]];
      for(let u=0;u<4;u++) {
        let prev=0;
        const src=(doc.arrangement.tracks[u]||[]).slice().sort((a,b)=>(a.startBeat||0)-(b.startBeat||0));
        for(const b of src) {
          const start=Math.max(prev,Math.round((Number(b.startBeat)||0)/4)*4);
          const dur=Math.max(4,Math.round((Number(b.durationBeats)||4)/4)*4);
          const pat=clamp(Number(b.pattern)||0,0,7);
          if(start+dur<=65536&&tracks[u].length<256) {
            tracks[u].push({id:nextId++, pattern:pat, startBeat:start, durationBeats:dur});
            prev=start+dur;
          }
        }
      }
      s.arrangement={loop:doc.arrangement.loop!==false, tracks};
      if(tracks[0].length>0) {
        s.song=tracks[0].slice(0,64).map(b=>({pattern:b.pattern, repeats:clamp(Math.round(b.durationBeats/4),1,8)}));
      }
    }
    const extra=Array.from(EXTRA_DSP).filter(([address,value])=>params.has(address)&&getP(address,value)!==value)
      .map(([address,value])=>[address,clamp(getP(address,value),0,1)]);
    if(extra.length)s.nativeSettings=Object.fromEntries(extra);
    return validateSession(s);
  }

  function validateSession(input) {
    const fail=()=>{throw new Error('Ungültige Redbird-Web-Datei: Format oder Werte stimmen nicht.');};
    const object=v=>v!==null && typeof v==='object' && !Array.isArray(v);
    if(object(input) && ['Redbird.song','Redbird338.song'].includes(input.format)) {
      return fromDesktopSong(input);
    }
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
          p.forEach(n=>{if(!object(n)||!bool(n.on)||!bool(n.accent)||!bool(n.slide)||!number(n.note,24,84,true)||(n.gate!==undefined&&!number(n.gate,.05,1)))fail();});
        });
      } else {
        if(!Array.isArray(t.voices)||t.voices.length!==11)fail();
        if(t.accentLevel!==undefined&&!number(t.accentLevel,0,1))fail();
        if(i===3&&t.flamTime!==undefined&&!number(t.flamTime,0,1))fail();
        if(t.accentRows!==undefined) {
          if(!Array.isArray(t.accentRows)||t.accentRows.length!==8||!t.accentRows.every(
            row=>row===null||(Array.isArray(row)&&row.length===16&&row.every(value=>number(value,0,i===3?3:1,true)))
          ))fail();
        }
        t.voices.forEach(v=>{if(!object(v)||!number(v.level,0,1)||!number(v.tune,-12,12,true)||!number(v.decay,0,1))fail();});
        t.patterns.forEach(p=>{
          if(!Array.isArray(p)||p.length!==11)fail();
          p.forEach(row=>{if(!Array.isArray(row)||row.length!==16||!row.every(v=>number(v,0,i===3?4:2,true)))fail();});
        });
      }
    });
    const f=input.fx;
    if(!['volume','drive','pcfCutoff','pcfRes','pcfDepth','delayMix'].every(k=>number(f[k],0,1)) ||
      !['distOn','pcfOn','delayOn','compOn'].every(k=>bool(f[k])) || !number(f.feedback,0,.85) ||
      !number(f.delayTime,0,5,true) || !number(f.pcfPattern,0,54,true) || !['lowpass','bandpass'].includes(f.pcfType) ||
      !number(f.threshold,-48,0) || !number(f.ratio,1,20))fail();
    input.song.forEach(x=>{if(!object(x)||!number(x.pattern,0,7,true)||!number(x.repeats,1,8,true))fail();});
    let validatedArr=null;
    if(input.arrangement!==undefined) {
      validatedArr=validateArrangement(input.arrangement);
      if(!validatedArr) fail();
    }
    // Copy only known fields. Imported extra keys never become runtime configuration.
    if(input.nativeSettings!==undefined) {
      if(!object(input.nativeSettings)||!Object.entries(input.nativeSettings).every(
        ([address,value])=>EXTRA_DSP.has(Number(address))&&String(Number(address))===address&&
          number(value,0,1,EXTRA_SWITCHES.has(Number(address)))
      ))fail();
    }
    const out=createSession();
    for(const key of ['title','tempo','swing','mode'])out[key]=input[key];
    out.song=input.song.map(x=>({pattern:x.pattern,repeats:x.repeats}));
    if(validatedArr) out.arrangement=validatedArr;
    if(input.nativeSettings)out.nativeSettings={...input.nativeSettings};
    out.tracks.forEach((t,i)=>{
      for(const key of Object.keys(t)) {
        if(key==='patterns') t.patterns=input.tracks[i].patterns.map(p=>i<2?p.map(n=>({on:n.on,note:n.note,accent:n.accent,slide:n.slide,...(n.gate===undefined?{}:{gate:n.gate})})):p.map(r=>r.slice()));
        else if(key==='synthPatch')t.synthPatch=readSynthPatch(input.tracks[i].synthPatch,fail);
        else if(key==='voices')t.voices=input.tracks[i].voices.map(v=>({level:v.level,tune:v.tune,decay:v.decay}));
        else t[key]=input.tracks[i][key];
      }
      if(i>=2&&input.tracks[i].accentRows)t.accentRows=input.tracks[i].accentRows.map(row=>row?.slice()??null);
      if(i>=2&&input.tracks[i].accentLevel!==undefined)t.accentLevel=input.tracks[i].accentLevel;
      if(i===3&&input.tracks[i].flamTime!==undefined)t.flamTime=input.tracks[i].flamTime;
    });
    for(const key of Object.keys(out.fx))out.fx[key]=f[key];
    return out;
  }

  function nativeParameters(s) {
    const clamp01=v=>Math.max(0,Math.min(1,Number(v)||0));
    const semi=v=>clamp01((v+12)/24);
    const pan=v=>clamp01((v+1)*.5);
    const anySolo=s.tracks.some(t=>t.solo);
    const mixOn=i=>(!s.tracks[i].mute&&(!anySolo||s.tracks[i].solo))?1:0;
    const f=s.fx, v8=s.tracks[2].voices, v9=s.tracks[3].voices;
    const extra=address=>s.nativeSettings?.[address]??EXTRA_DSP.get(address);
    const delaySteps=[1,2,3,4,6,8][f.delayTime]||4;

    return [
      // Synth 1 (0x1000..0x100d)
      [0x1000,semi(s.tracks[0].tune)],[0x1001,clamp01(s.tracks[0].cutoff)],[0x1002,clamp01(s.tracks[0].resonance)],
      [0x1003,clamp01(s.tracks[0].env)],[0x1004,clamp01(s.tracks[0].decay)],[0x1005,clamp01(s.tracks[0].accent)],
      [0x1006,s.tracks[0].wave==='square'?1:0],[0x1007,clamp01(s.tracks[0].level)],[0x1008,pan(s.tracks[0].pan)],
      [0x1009,f.delayOn?clamp01(f.delayMix):0],[0x100a,mixOn(0)],[0x100b,f.distOn?1:0],[0x100c,f.pcfOn?1:0],[0x100d,0],
      // Synth 2 (0x2000..0x200d)
      [0x2000,semi(s.tracks[1].tune)],[0x2001,clamp01(s.tracks[1].cutoff)],[0x2002,clamp01(s.tracks[1].resonance)],
      [0x2003,clamp01(s.tracks[1].env)],[0x2004,clamp01(s.tracks[1].decay)],[0x2005,clamp01(s.tracks[1].accent)],
      [0x2006,s.tracks[1].wave==='square'?1:0],[0x2007,clamp01(s.tracks[1].level)],[0x2008,pan(s.tracks[1].pan)],
      [0x2009,f.delayOn?clamp01(f.delayMix):0],[0x200a,mixOn(1)],[0x200b,f.distOn?1:0],[0x200c,f.pcfOn?1:0],[0x200d,0],
      // 808 (0x3000..0x3021)
      [0x3000,extra(0x3000)],[0x3001,extra(0x3001)],[0x3002,extra(0x3002)],[0x3003,extra(0x3003)],[0x3004,extra(0x3004)],[0x3005,s.tracks[2].accentLevel??.5],
      [0x3006,semi(v8[0].tune)],[0x3007,clamp01(v8[0].decay)],[0x3008,clamp01(v8[0].level)],
      [0x3009,semi(v8[1].tune)],[0x300a,clamp01(v8[1].decay)],[0x300b,clamp01(v8[1].level)],
      [0x300c,semi(v8[2].tune)],[0x300d,clamp01(v8[2].level)],
      [0x300e,semi(v8[3].tune)],[0x300f,clamp01(v8[3].level)],
      [0x3010,semi(v8[4].tune)],[0x3011,clamp01(v8[4].level)],
      [0x3012,clamp01(v8[5].level)],[0x3013,clamp01(v8[6].level)],[0x3014,clamp01(v8[7].level)],
      [0x3015,semi(v8[8].tune)],[0x3016,clamp01(v8[8].decay)],[0x3017,clamp01(v8[8].level)],
      [0x3018,clamp01(v8[9].decay)],[0x3019,clamp01(v8[9].level)],[0x301a,clamp01(v8[10].level)],
      [0x301b,clamp01(s.tracks[2].level)],[0x301c,pan(s.tracks[2].pan)],[0x301d,f.delayOn?clamp01(f.delayMix*.5):0],
      [0x301e,mixOn(2)],[0x301f,f.distOn?1:0],[0x3020,f.pcfOn?1:0],[0x3021,0],
      // 909 (0x4000..0x4022)
      [0x4000,s.tracks[3].accentLevel??.5],[0x4001,s.tracks[3].flamTime??.5],
      [0x4002,semi(v9[0].tune)],[0x4003,extra(0x4003)],[0x4004,clamp01(v9[0].decay)],[0x4005,clamp01(v9[0].level)],
      [0x4006,semi(v9[1].tune)],[0x4007,extra(0x4007)],[0x4008,clamp01(v9[1].decay)],[0x4009,clamp01(v9[1].level)],
      [0x400a,semi(v9[2].tune)],[0x400b,clamp01(v9[2].decay)],[0x400c,clamp01(v9[2].level)],
      [0x400d,semi(v9[3].tune)],[0x400e,clamp01(v9[3].decay)],[0x400f,clamp01(v9[3].level)],
      [0x4010,semi(v9[4].tune)],[0x4011,clamp01(v9[4].decay)],[0x4012,clamp01(v9[4].level)],
      [0x4013,clamp01(v9[5].level)],[0x4014,clamp01(v9[6].level)],
      [0x4015,clamp01(v9[10].decay)],[0x4016,clamp01(v9[9].decay)],[0x4017,clamp01(Math.max(v9[9].level,v9[10].level))],
      [0x4018,semi(v9[8].tune)],[0x4019,clamp01(v9[8].level)],
      [0x401a,semi(v9[7].tune)],[0x401b,clamp01(v9[7].level)],
      [0x401c,clamp01(s.tracks[3].level)],[0x401d,pan(s.tracks[3].pan)],[0x401e,f.delayOn?clamp01(f.delayMix*.5):0],
      [0x401f,mixOn(3)],[0x4020,f.distOn?1:0],[0x4021,f.pcfOn?1:0],[0x4022,0],
      // FX (0x5000..0x5013)
      [0x5000,clamp01(f.volume)],[0x5001,f.compOn?1:0],[0x5002,f.pcfOn?1:0],[0x5003,f.pcfPattern],
      [0x5004,f.pcfType==='bandpass'?1:0],[0x5005,clamp01(f.pcfCutoff)],[0x5006,clamp01(f.pcfRes)],
      [0x5007,clamp01(f.pcfDepth)],[0x5008,extra(0x5008)],[0x5009,f.delayOn?1:0],[0x500a,delaySteps],[0x500b,extra(0x500b)],
      [0x500c,clamp01(f.feedback)],[0x500d,extra(0x500d)],[0x500e,f.distOn?1:0],[0x500f,clamp01(f.drive)],[0x5010,extra(0x5010)],
      [0x5011,f.compOn?1:0],[0x5012,clamp01((f.ratio-1)/19)],[0x5013,clamp01((f.threshold+48)/48)],
      // Clock (0x6000..0x6001)
      [0x6000,s.tempo],[0x6001,clamp01(s.swing)]
    ];
  }

  function toDesktopSong(session) {
    const s=validateSession(session);
    const empty303Step=idx=>({stepIndex:idx,note:0,gateFraction:.6,octave:0,isDown:false,isUp:false,isAccent:false,isSlide:false,isRest:true});
    const empty303Pattern=()=>({steps:Array.from({length:64},(_,i)=>empty303Step(i)),stepCount:16,isTriplet:false,mode:'pattern'});
    const convert303=track=>{
      const list=Array.from({length:32},empty303Pattern);
      for(let p=0;p<8;p++) {
        const steps=Array.from({length:64},(_,i)=>empty303Step(i));
        for(let n=0;n<16;n++) {
          const src=track.patterns[p][n];
          const clamped=Math.max(24,Math.min(60,src.note));
          const octave=clamped<36?-1:clamped<48?0:1;
          const note=Math.max(0,Math.min(12,clamped-(36+octave*12)));
          steps[n]={stepIndex:n,note,gateFraction:src.gate??.6,octave,isDown:octave<0,isUp:octave>0,isAccent:src.accent,isSlide:src.slide,isRest:!src.on};
        }
        list[p]={steps,stepCount:16,isTriplet:false,mode:'pattern'};
      }
      return list;
    };
    const convert808=track=>{
      const list=Array.from({length:32},()=>({steps:Array.from({length:12},()=>Array(64).fill(false)),stepCount:16,isTriplet:false}));
      for(let p=0;p<8;p++) {
        const steps=Array.from({length:12},()=>Array(64).fill(false));
        for(let n=0;n<16;n++) {
          let ac=false;
          for(let v=0;v<11;v++) {
            const val=track.patterns[p][v][n];
            if(val>0){steps[v+1][n]=true;if(val===2)ac=true;}
          }
          steps[0][n]=Boolean(track.accentRows?.[p]?.[n]??ac);
        }
        list[p]={steps,stepCount:16,isTriplet:false};
      }
      return list;
    };
    const convert909=track=>{
      const list=Array.from({length:32},()=>({steps:Array.from({length:12},()=>Array(64).fill(0)),stepCount:16,isTriplet:false}));
      for(let p=0;p<8;p++) {
        const steps=Array.from({length:12},()=>Array(64).fill(0));
        for(let n=0;n<16;n++) {
          let ac=false;
          for(let v=0;v<11;v++) {
            const val=track.patterns[p][v][n];
            if(val>0){steps[WEB_TO_909[v]][n]=val;if(val===2||val===4)ac=true;}
          }
          steps[0][n]=track.accentRows?.[p]?.[n]??(ac?2:0);
        }
        list[p]={steps,stepCount:16,isTriplet:false};
      }
      return list;
    };

    const arr=s.arrangement?validateArrangement(s.arrangement):songToArrangement(s.song,true);
    return {
      format:'Redbird.song',
      version:6,
      title:s.title,
      synthPatches:s.tracks.slice(0,2).map(t=>t.synthPatch),
      patterns303One:convert303(s.tracks[0]),
      patterns303Two:convert303(s.tracks[1]),
      patterns808:convert808(s.tracks[2]),
      patterns909:convert909(s.tracks[3]),
      selections:s.tracks.map(t=>t.pattern),
      parameters:nativeParameters(s).map(([address,value])=>({address,value})),
      arrangement:{mode:s.mode,loop:arr.loop!==false,tracks:arr.tracks}
    };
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
  function arrangementDurationBeats(arrangement) {
    if(!arrangement||!Array.isArray(arrangement.tracks))return 0;
    let max=0;
    for(const track of arrangement.tracks) for(const b of track) max=Math.max(max,b.startBeat+b.durationBeats);
    return max;
  }
  function trackPatternAtBar(session,trackIndex,bar) {
    if(session.arrangement&&Array.isArray(session.arrangement.tracks)) {
      const totalBeats=arrangementDurationBeats(session.arrangement);
      if(totalBeats<=0)return null;
      const rawBeat=bar*4;
      const beat=session.arrangement.loop!==false?((rawBeat%totalBeats)+totalBeats)%totalBeats:rawBeat;
      if(beat>=totalBeats)return null;
      const block=session.arrangement.tracks[trackIndex]?.find(b=>beat>=b.startBeat&&beat<b.startBeat+b.durationBeats);
      return block?block.pattern:null;
    }
    return songPosition(session.song,bar).pattern;
  }

  const api={VOICES,WEB_TO_909,voiceNames,nativeParameters,SYNTH_ENGINES,clone,blankBass,blankDrums,createSession,demo,validateSession,stepDuration,songPosition,
    songToArrangement,validateArrangement,arrangementDurationBeats,trackPatternAtBar,toDesktopSong,fromDesktopSong};
  if(typeof module!=='undefined'&&module.exports)module.exports=api;
  root.RedbirdModel=api;
})(typeof globalThis==='undefined'?window:globalThis);
