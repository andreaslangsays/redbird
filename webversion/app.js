(function () {
  'use strict';
  const M=RedbirdModel,$=id=>document.getElementById(id);
  const KEY='redbird-web-session-v1',SHORT=['BD','SD','LT','MT','HT','RS','CP','CB','CY','OH','CH'];
  const drumShort=unit=>unit===3?['BD','SD','LT','MT','HT','RS','CP','RC','CC','OH','CH']:SHORT;
  const previewMode=location.protocol==='file:';
  const drumTuneLabels=[
    ['TONE','TUNE','TUNE','TUNE','TUNE',null,null,null,'TONE',null,null],
    ['TUNE','TUNE','TUNE','TUNE','TUNE',null,null,'TUNE','TUNE',null,null]
  ];
  const drumDecayLabels=[
    ['DECAY','SNAPPY',null,null,null,null,null,null,'DECAY','DECAY',null],
    ['DECAY','SNAPPY','DECAY','DECAY','DECAY',null,null,null,null,'DECAY','DECAY']
  ];
  const PCF_LABELS=previewMode?['PULSE','GATE','SWEEP','SYNCOPATE']:
    Array.from({length:55},(_,i)=>String(i+1).padStart(2,'0'));
  const HIT_NAMES=['aus','normal','Accent','Flam','Flam mit Accent'];
  const isAccent=value=>value===2||value===4;
  const NOTES=['C','C♯','D','D♯','E','F','F♯','G','G♯','A','A♯','B'];
  const TRACK_NAMES=['Synth 1','Synth 2','TR-808','TR-909'];
  const SYNTH_TOPOLOGIES=['MONOPHONIC BASS LINE','3 VCOs','DCO + SUB / CHORUS','7 DETUNED SAWS','2-OPERATOR FM','WAVE MORPH + SUB'];
  const noteName=n=>NOTES[n%12]+(Math.floor(n/12)-1);
  const escape=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  let session=M.demo(0),selected=0,base=36,selectedVoice=[0,0],clipboard=null,lastEvent=null,saveTimer,noticeTimer;
  let dirty=false,persistFailed=false,selectedBlockId=null,laneSourcePatterns=[0,0,0,0];
  const editorPositions=[null,null,null,null];
  try {const saved=localStorage.getItem(KEY);if(saved)session=M.validateSession(JSON.parse(saved));}catch {persistFailed=true;}
  const engine=new RedbirdAudio(()=>session,onStep);
  $('engine-status').textContent=previewMode?'WEB AUDIO · VORSCHAU':'REDBIRD DSP · WASM';
  window.addEventListener('redbird-audio-end',stop);
  window.addEventListener('redbird-audio-error',event=>{stop();notice(event.detail);});
  const get=path=>path.split('.').reduce((o,k)=>o[k],session);
  function set(path,value) {const keys=path.split('.'),key=keys.pop();keys.reduce((o,k)=>o[k],session)[key]=value;}
  const displayValue=(value,kind)=>kind==='semi'?(value>0?'+':'')+value+' st':kind==='db'?Math.round(value)+' dB':kind==='ratio'?value.toFixed(1)+':1':kind==='pan'?(Math.abs(value)<.02?'C':Math.round(Math.abs(value)*100)+(value<0?' L':' R')):Math.round(value*100)+'%';
  function knob(label,path,min=0,max=1,step=.01,kind='percent',defaultValue=.5,small=false) {
    const value=get(path),angle=-135+270*(value-min)/(max-min),display=displayValue(value,kind);
    return `<div class="knob-control${small?' small':''}"><label>${label}</label><button class="knob" role="slider" aria-label="${label}" aria-valuemin="${min}" aria-valuemax="${max}" aria-valuenow="${value}" aria-valuetext="${display}" data-knob="${path}" data-min="${min}" data-max="${max}" data-step="${step}" data-kind="${kind}" data-default="${defaultValue}" style="--angle:${angle}deg" title="${label}: ${display}"></button><output>${display}</output></div>`;
  }
  function button(action,text,data='',active=false,title='') {
    return `<button data-action="${action}" ${data} class="${active?'active':''}" ${title?`title="${escape(title)}"`:''}>${text}</button>`;
  }
  function patternIndex(i) {
    if(session.mode==='song'&&engine.playing&&lastEvent) {
      const tp=lastEvent.trackPatterns?lastEvent.trackPatterns[i]:lastEvent.position.pattern;
      if(tp!==null&&tp!==undefined)return tp;
    }
    return session.tracks[i].pattern;
  }
  function pattern(i) {return session.tracks[i].patterns[patternIndex(i)];}
  function mixSwitches(i) {
    const t=session.tracks[i];
    return `<div class="mix-switches"><button class="mute${t.mute?' active':''}" data-action="mute" data-track="${i}" aria-pressed="${t.mute}">MUTE</button><button class="${t.solo?'active':''}" data-action="solo" data-track="${i}" aria-pressed="${t.solo}">SOLO</button></div>`;
  }
  function miniSteps(i) {
    const p=pattern(i),voice=i<2?null:selectedVoice[i-2];
    const caption=i<2?'':`<div class="step-caption"><span>${drumShort(i)[voice]} · ${M.voiceNames(i)[voice]}</span><span>TAP: ON → ACC → OFF</span></div>`;
    return caption+`<div class="mini-steps">${Array.from({length:16},(_,n)=>{
      const number=String(n+1).padStart(2,'0');
      if(i<2) {
        const label=`Synth ${i+1} Step ${n+1}: ${p[n].on?'Note'+(p[n].accent?', Accent':''):'Pause'}`;
        return `<span class="mini-step step-indicator${p[n].on?' lit':''}${p[n].on&&p[n].accent?' accent':''}" role="img" aria-label="${label}" title="${label}"><span class="step-led"></span><span>${number}</span></span>`;
      }
      const value=p[voice][n],label=`${session.tracks[i].type} ${M.voiceNames(i)[voice]} Step ${n+1}: ${HIT_NAMES[value]}`;
      return `<button class="mini-step${value?' lit':''}${isAccent(value)?' accent':''}" data-action="drum-step" data-track="${i}" data-step="${n}" aria-pressed="${value>0}" aria-label="${label}" title="${label} · Tippen: an / Accent / aus">${value>=3?'F':number}</button>`;
    }).join('')}</div>`;
  }
  function patternKeys(i) {
    return `<div class="pattern-keys">${Array.from({length:8},(_,p)=>button('pattern',p+1,`data-track="${i}" data-pattern="${p}"`,p===patternIndex(i),'Pattern '+(p+1))).join('')}</div>`;
  }
  function updateDrumAccent(unit,step) {
    const row=session.tracks[unit].accentRows?.[patternIndex(unit)];
    if(unit===2&&row)row[step]=pattern(unit).some(voice=>voice[step]===2)?1:0;
  }

  function renderSynth(i) {
    const t=session.tracks[i],path='tracks.'+i+'.';
    const kind=t.synthPatch.kind;
    const engines=M.SYNTH_ENGINES.map((name,index)=>`<option value="${index}" ${index===kind?'selected':''}>${name}</option>`).join('');
    const waveform=kind===0?`<div class="wave-select">${button('wave','SAW ↗',`data-track="${i}" data-wave="sawtooth"`,t.wave==='sawtooth')}${button('wave','SQR ⊓',`data-track="${i}" data-wave="square"`,t.wave==='square')}</div>`:'';
    $('synth-'+i).innerHTML=`<div class="pattern-rail"><h2 class="unit-title">SYNTH ${i+1}</h2><p class="unit-subtitle">${SYNTH_TOPOLOGIES[kind]}</p><div class="pattern-label"><span>PATTERN</span><span>16 STEPS</span></div>${patternKeys(i)}<div class="rail-actions">${button('copy','COPY',`data-track="${i}"`)}${button('paste','PASTE',`data-track="${i}"`)}${button('random','RANDOM',`data-track="${i}"`)}${button('clear','CLEAR',`data-track="${i}"`)}</div></div><div class="instrument-main"><div class="instrument-topline synth-topline"><label class="engine-select"><span>ENGINE</span><select data-engine-track="${i}" aria-label="Synth ${i+1} Engine">${engines}</select></label>${mixSwitches(i)}</div><div class="controls">${waveform}${knob('TUNE',path+'tune',-12,12,1,'semi',0)}${knob('CUTOFF',path+'cutoff')}${knob('RESONANCE',path+'resonance')}${knob('ENV MOD',path+'env')}${knob('DECAY',path+'decay')}${knob('ACCENT',path+'accent')}${knob('LEVEL',path+'level',0,1,.01,'percent',.65)}${knob('PAN',path+'pan',-1,1,.01,'pan',0)}</div>${miniSteps(i)}<div class="instrument-bottom"><span aria-label="${t.mute?'Stumm':'Aktiv'}"><i class="led ${t.mute?'':'on'}"></i>${kind===0?(t.wave==='square'?' SQUARE':' SAWTOOTH'):''}</span><span>ACCENT / SLIDE SEQUENCER</span>${button('edit','PIANO ROLL ↗',`data-track="${i}"`,selected===i)}</div></div>`;
  }
  function renderDrum(i) {
    const t=session.tracks[i],v=selectedVoice[i-2];
    $('drum-'+i).classList.toggle('dr909',i===3);
    $('drum-'+i).innerHTML=`<div class="instrument-topline"><div class="instrument-name"><h2>Rhythm ${t.type}</h2><span class="tag">RHYTHM COMPOSER</span></div>${mixSwitches(i)}</div><div class="drum-voice-strip">${drumShort(i).map((name,j)=>button('voice',name,`data-track="${i}" data-voice="${j}"`,v===j,M.voiceNames(i)[j]+' vorhören')).join('')}</div><div class="drum-controls"><div class="drum-description">11 ANALOG VOICES<br>ACCENT / STEP WRITE</div>${knob('LEVEL','tracks.'+i+'.level',0,1,.01,'percent',.8,true)}${knob('PAN','tracks.'+i+'.pan',-1,1,.01,'pan',0,true)}${button('edit','EDIT ↗',`data-track="${i}"`,selected===i)}</div>${miniSteps(i)}<div class="instrument-bottom"><span>PTN <b style="color:var(--amber)">${String(patternIndex(i)+1).padStart(2,'0')}</b></span><span>16 STEP / ${i===2?'808':'909'} SYNTHESIS</span><div>${Array.from({length:8},(_,p)=>`<button data-action="pattern" data-track="${i}" data-pattern="${p}" class="${patternIndex(i)===p?'active':''}" style="padding:2px 4px;font-size:7px" title="Pattern ${p+1}">${p+1}</button>`).join('')}</div></div>`;
  }
  function renderInstruments() {for(let i=0;i<2;i++)renderSynth(i);for(let i=2;i<4;i++)renderDrum(i);}
  function renderEditor(recenter=false) {
    const previous=$('editor').querySelector('.grid-scroll');
    if(previous)editorPositions[Number(previous.dataset.track)]={top:previous.scrollTop,left:previous.scrollLeft};
    const i=selected,t=session.tracks[i],p=pattern(i),isBass=i<2;
    const tabs=['SYNTH 1','SYNTH 2','DRUM 808','DRUM 909'].map((name,n)=>button('edit',name,`data-track="${n}"`,selected===n)).join('');
    let toolbar=`<strong>${isBass?'BASS LINE '+(i+1):'RHYTHM '+t.type} / PATTERN ${patternIndex(i)+1}</strong>`;
    if(isBass) {
      toolbar+=`<label for="octave">OCTAVE</label><select id="octave">${[24,36,48,60,72].map(n=>`<option value="${n}" ${base===n?'selected':''}>${noteName(n)}–${noteName(n+12)}</option>`).join('')}</select>${button('transpose','−',`data-track="${i}" data-amount="-1"`,false,'Alle Noten −1 Halbton')}${button('transpose','+',`data-track="${i}" data-amount="1"`,false,'Alle Noten +1 Halbton')}`;
    } else {
      const voice=selectedVoice[i-2],path=`tracks.${i}.voices.${voice}.`;
      toolbar+=`<label for="voice-select">VOICE</label><select id="voice-select">${drumShort(i).map((x,n)=>`<option value="${n}" ${n===voice?'selected':''}>${x} · ${M.voiceNames(i)[n]}</option>`).join('')}</select>`;
      const sharedHatLevel=!previewMode&&i===3&&voice>=9;
      const tune=previewMode?'TUNE':drumTuneLabels[i-2][voice];
      const decay=previewMode?'DECAY':drumDecayLabels[i-2][voice];
      toolbar+=knob(sharedHatLevel?'HAT LEVEL':'LEVEL',path+'level',0,1,.01,'percent',.8,true);
      if(tune)toolbar+=knob(tune,path+'tune',-12,12,1,'semi',0,true);
      if(decay)toolbar+=knob(decay,path+'decay',0,1,.01,'percent',.45,true);
    }
    toolbar+=button('copy','COPY',`data-track="${i}"`)+button('paste','PASTE',`data-track="${i}"`)+button('random','RANDOM',`data-track="${i}"`)+button('clear','CLEAR',`data-track="${i}"`);
    let grid='<div class="sequence-grid" role="group" aria-label="'+(isBass?'Piano-Roll':'Drum-Sequencer')+'"><span class="grid-label number-label">'+(isBass?'NOTE':'VOICE')+'</span>'+Array.from({length:16},(_,n)=>`<span class="grid-label number-label" data-column="${n}">${String(n+1).padStart(2,'0')}</span>`).join('');
    if(isBass) {
      for(let note=84;note>=24;note--) {
        const black=[1,3,6,8,10].includes(note%12);
        grid+=`<button class="grid-label${black?' key-black':''}${note%12===0?' key-c':''}" data-action="audition" data-track="${i}" data-note="${note}" title="${noteName(note)} vorhören">${noteName(note)}</button>`;
        for(let n=0;n<16;n++)grid+=`<button class="grid-cell${black?' black-row':''}${n%4===0?' beat-start':''}${p[n].on&&p[n].note===note?' note-on':''}" data-cell="bass" data-step="${n}" data-note="${note}" data-column="${n}" aria-label="Step ${n+1}, ${noteName(note)}" aria-pressed="${p[n].on&&p[n].note===note}"></button>`;
      }
      for(const [flag,label] of [['accent','ACC'],['slide','SLIDE']]) {
        grid+=`<span class="grid-label flag-label flag-${flag}">${label}</span>`;
        for(let n=0;n<16;n++)grid+=`<button class="grid-cell flag-cell flag-${flag}${p[n][flag]?' flag-on':''}" data-cell="${flag}" data-step="${n}" data-column="${n}" aria-label="Step ${n+1} ${label}" aria-pressed="${p[n][flag]}">${p[n][flag]?'●':'·'}</button>`;
      }
    } else {
      for(let v=0;v<11;v++) {
        grid+=`<button class="grid-label drum-label" data-action="voice" data-track="${i}" data-voice="${v}" title="${M.voiceNames(i)[v]} vorhören">${drumShort(i)[v]} ${v===selectedVoice[i-2]?'·':''}</button>`;
        for(let n=0;n<16;n++)grid+=`<button class="grid-cell drum-cell${n%4===0?' beat-start':''}${p[v][n]?' drum-on':''}${isAccent(p[v][n])?' drum-accent':''}" data-cell="drum" data-step="${n}" data-voice="${v}" data-column="${n}" aria-label="${M.voiceNames(i)[v]}, Step ${n+1}, ${HIT_NAMES[p[v][n]]}" aria-pressed="${p[v][n]>0}"></button>`;
      }
    }
    grid+='</div>';

    $('editor').innerHTML=`<div class="section-title"><h2>${isBass?'PIANO ROLL':'DRUM SEQUENCER'}</h2><div class="editor-tabs">${tabs}</div></div><div class="editor-toolbar">${toolbar}</div><div class="grid-scroll${isBass?' piano-scroll':''}" data-track="${i}" tabindex="0" aria-label="${isBass?'Notenbereich C1 bis C6, horizontal und vertikal scrollbar':'Drum-Raster, horizontal scrollbar'}">${grid}</div><p class="touch-hint">↔ WISCHEN · SCROLLEN &nbsp; / &nbsp; TIPPEN · STEP BEARBEITEN</p><p class="editor-hint">${isBass?'SCROLLEN · C1–C6 &nbsp; / &nbsp; KLICK · NOTE SETZEN / ENTFERNEN &nbsp; / &nbsp; ACC · BETONUNG &nbsp; / &nbsp; SLIDE · PORTAMENTO':'KLICK / ZIEHEN · STEPS MALEN &nbsp; / &nbsp; SHIFT-KLICK · ACCENT &nbsp; / &nbsp; RECHTSKLICK · ACCENT WECHSELN'}</p>`;
    if(isBass) {
      const viewport=$('editor').querySelector('.piano-scroll'),saved=editorPositions[i];
      if(saved&&!recenter) {viewport.scrollTop=saved.top;viewport.scrollLeft=saved.left;}
      else {
        const target=viewport.querySelector(`[data-cell="bass"][data-step="0"][data-note="${base+12}"]`);
        viewport.scrollTop=target.getBoundingClientRect().top-viewport.getBoundingClientRect().top-21;
      }
    } else if(editorPositions[i]) {
      $('editor').querySelector('.grid-scroll').scrollLeft=editorPositions[i].left;
    }
    highlight();
  }
  function fxBlock(title,key,body) {return `<section class="fx-block"><div class="fx-block-header"><h3>${title}</h3><button class="fx-toggle ${session.fx[key]?'active':''}" data-action="fx" data-key="${key}" aria-pressed="${session.fx[key]}">${session.fx[key]?'ON':'OFF'}</button></div>${body}</section>`;}
  function renderFX() {
    const f=session.fx;
    $('effects').innerHTML=`<div class="fx-master"><h2>MASTER</h2><p class="fx-subtitle">STEREO OUTPUT</p><div class="master-meter-section"><div class="vu-meter" aria-label="Ausgangspegel"><div class="vu-track"><div class="vu-fill"></div></div><div class="vu-track"><div class="vu-fill"></div></div></div><label class="fader-control"><input type="range" min="0" max="1" step=".01" value="${f.volume}" data-bind="fx.volume" aria-label="Master-Lautstärke"><output>${Math.round(f.volume*100)}%</output></label></div><span class="fx-subtitle">−∞ &nbsp;&nbsp; −12 &nbsp;&nbsp; 0 dB</span></div>`+
      fxBlock('DISTORTION','distOn',`<div class="fx-controls">${knob('DRIVE','fx.drive',0,1,.01,'percent',.22)}</div>`)+
      fxBlock('PCF FILTER','pcfOn',`<div class="fx-controls">${knob('CUTOFF','fx.pcfCutoff',0,1,.01,'percent',.65)}${knob('RES','fx.pcfRes',0,1,.01,'percent',.35)}</div><div class="fx-controls" style="margin-top:10px">${knob('DEPTH','fx.pcfDepth',0,1,.01,'percent',.5)}</div><label class="fx-select">MODE<select data-bind="fx.pcfType"><option value="lowpass" ${f.pcfType==='lowpass'?'selected':''}>LOW PASS</option><option value="bandpass" ${f.pcfType==='bandpass'?'selected':''}>BAND PASS</option></select></label><label class="fx-select">PATTERN<select data-bind="fx.pcfPattern" data-number>${PCF_LABELS.map((x,i)=>`<option value="${i}" ${f.pcfPattern===i?'selected':''}>${x}</option>`).join('')}</select></label>`)+
      fxBlock('STEREO DELAY','delayOn',`<div class="fx-controls">${knob('FEEDBACK','fx.feedback',0,.85,.01,'percent',.32)}${knob('MIX','fx.delayMix',0,1,.01,'percent',.18)}</div><label class="fx-select">SYNC<select data-bind="fx.delayTime" data-number>${['1/16','1/8','1/8 D','1/4','1/4 D','1/2'].map((x,i)=>`<option value="${i}" ${f.delayTime===i?'selected':''}>${x}</option>`).join('')}</select></label>`)+
      fxBlock('COMPRESSOR','compOn',`<div class="fx-controls">${knob('THRESHOLD','fx.threshold',-48,0,1,'db',-18)}${knob('RATIO','fx.ratio',1,20,.5,'ratio',4)}</div>`)+
      '<div class="fx-bottom"><b>REDBIRD SIGNAL CHAIN</b>DIST → PCF → DELAY → COMP</div>';
  }

  function currentArrangement() {
    return session.arrangement || M.songToArrangement(session.song, true);
  }
  function materializeArrangement() {
    if(!session.arrangement) session.arrangement = M.songToArrangement(session.song, true);
    return session.arrangement;
  }
  function findTimelineBlock(id) {
    if(!id) return null;
    const arr = currentArrangement();
    for(let u=0;u<4;u++) {
      const b = arr.tracks[u].find(x => x.id === id);
      if(b) return {unit: u, block: b};
    }
    return null;
  }
  function allocateBlockId(arr) {
    let max = 0;
    for(const t of arr.tracks) for(const b of t) if(b.id > max) max = b.id;
    return max + 1;
  }
  function canPlaceBlock(track, block, ignoreId = 0) {
    if(block.startBeat < 0 || block.durationBeats < 4 || block.startBeat + block.durationBeats > 65536) return false;
    return !track.some(other => other.id !== ignoreId && block.startBeat < other.startBeat + other.durationBeats && block.startBeat + block.durationBeats > other.startBeat);
  }

  function renderSong() {
    $('pattern-mode').classList.toggle('active',session.mode==='pattern');$('song-mode').classList.toggle('active',session.mode==='song');
    $('song-chain').innerHTML=session.song.map((x,i)=>`<div class="song-slot" data-slot="${i}"><span>${String(i+1).padStart(2,'0')} / PATTERN · REPEAT</span><select data-song="pattern" data-index="${i}" aria-label="Slot ${i+1} Pattern">${Array.from({length:8},(_,n)=>`<option value="${n}" ${x.pattern===n?'selected':''}>P${n+1}</option>`).join('')}</select><select data-song="repeats" data-index="${i}" aria-label="Slot ${i+1} Wiederholungen">${Array.from({length:8},(_,n)=>`<option value="${n+1}" ${x.repeats===n+1?'selected':''}>× ${n+1}</option>`).join('')}</select><button data-action="remove-song" data-index="${i}" aria-label="Slot ${i+1} entfernen" ${session.song.length===1?'disabled':''}>×</button></div>`).join('');
    renderTimeline();
    highlight();
  }

  function renderTimeline() {
    const container=$('song-timeline');
    if(!container)return;
    const arr=currentArrangement();
    const selInfo=findTimelineBlock(selectedBlockId);
    if(!selInfo)selectedBlockId=null;
    const maxBeats=Math.max(16, M.arrangementDurationBeats(arr)+8);
    const totalBars=Math.min(64, Math.ceil(maxBeats/4));

    const rulerCells=Array.from({length:totalBars},(_,bar)=>`<span class="tl-ruler-cell" data-bar="${bar}">${bar+1}</span>`).join('');
    const lanesHtml=Array.from({length:4},(_,u)=>{
      const track=arr.tracks[u]||[];
      const srcPat=laneSourcePatterns[u]??session.tracks[u].pattern;
      const cells=Array.from({length:totalBars},(_,bar)=>{
        const beat=bar*4;
        const starting=track.find(b=>b.startBeat===beat);
        const covered=track.find(b=>beat>b.startBeat&&beat<b.startBeat+b.durationBeats);
        if(covered)return '';
        if(starting) {
          const bars=Math.max(1,Math.round(starting.durationBeats/4));
          const isSel=selectedBlockId===starting.id;
          return `<div class="tl-block pat-${starting.pattern}${isSel?' selected':''}" style="grid-column:${bar+1} / span ${bars}" data-action="tl-select" data-id="${starting.id}" role="button" tabindex="0" aria-label="${TRACK_NAMES[u]} Pattern P${starting.pattern+1}, Takt ${bar+1}, Länge ${bars} Takte"><span class="tl-block-label">P${starting.pattern+1} <small>×${bars}</small></span><button class="tl-block-remove" data-action="tl-delete" data-id="${starting.id}" title="Block entfernen" aria-label="${TRACK_NAMES[u]} Block P${starting.pattern+1} bei Takt ${bar+1} entfernen">×</button></div>`;
        }
        return `<button class="tl-empty-cell" style="grid-column:${bar+1}" data-action="tl-insert-at" data-unit="${u}" data-beat="${beat}" title="${TRACK_NAMES[u]}: P${srcPat+1} bei Takt ${bar+1} einsetzen" aria-label="${TRACK_NAMES[u]} Takt ${bar+1} leer – antippen zum Einsetzen von P${srcPat+1}"></button>`;
      }).join('');

      return `<div class="tl-row" data-unit="${u}">
        <div class="tl-track-header">
          <div class="tl-track-top">
            <strong>${TRACK_NAMES[u]}</strong>
            <div class="tl-track-btns">
              <button data-action="tl-append" data-unit="${u}" title="${TRACK_NAMES[u]} Block anhängen" aria-label="${TRACK_NAMES[u]} Block hinzufügen">+</button>
              <button data-action="tl-pop" data-unit="${u}" title="Letzten Block auf ${TRACK_NAMES[u]} entfernen" aria-label="${TRACK_NAMES[u]} letzten Block entfernen" ${track.length===0?'disabled':''}>−</button>
              <button data-action="tl-clear-unit" data-unit="${u}" title="Spur ${TRACK_NAMES[u]} leeren" aria-label="${TRACK_NAMES[u]} Spur leeren" ${track.length===0?'disabled':''}>🗑</button>
            </div>
          </div>
          <select class="tl-source-select" data-tl-source="${u}" aria-label="${TRACK_NAMES[u]} Quellpattern">
            ${Array.from({length:8},(_,p)=>`<option value="${p}" ${srcPat===p?'selected':''}>Quell: P${p+1}</option>`).join('')}
          </select>
        </div>
        <div class="tl-lane-cells" style="--bars:${totalBars}">${cells}</div>
      </div>`;
    }).join('');

    let inspectorHtml='';
    if(selInfo) {
      const {unit,block}=selInfo;
      const bars=Math.max(1,Math.round(block.durationBeats/4));
      inspectorHtml=`<div class="tl-inspector">
        <span class="tl-insp-title">${TRACK_NAMES[unit]} · Takt ${Math.round(block.startBeat/4)+1} (${bars} ${bars===1?'Takt':'Takte'})</span>
        <label>Pattern <select data-tl-edit-pattern="${block.id}" aria-label="Ausgewählter Block Pattern">${Array.from({length:8},(_,p)=>`<option value="${p}" ${block.pattern===p?'selected':''}>P${p+1}</option>`).join('')}</select></label>
        <button data-action="tl-move" data-id="${block.id}" data-delta="-4" title="1 Takt nach links">◀ Takt</button>
        <button data-action="tl-move" data-id="${block.id}" data-delta="4" title="1 Takt nach rechts">Takt ▶</button>
        <button data-action="tl-rep" data-id="${block.id}" data-delta="-1" ${bars<=1?'disabled':''}>Wiederholung −1</button>
        <button data-action="tl-rep" data-id="${block.id}" data-delta="1">Wiederholung +1</button>
        <button data-action="tl-dup" data-id="${block.id}">Duplizieren</button>
        <button class="tl-danger" data-action="tl-delete" data-id="${block.id}" aria-label="Ausgewählten Block entfernen">🗑 Entfernen</button>
      </div>`;
    } else {
      inspectorHtml=`<div class="tl-inspector tl-inspector-hint">4-Spur-Zeitstrahl: Freien Takt antippen zum Einsetzen · Block antippen zum Bearbeiten · <strong>×</strong> oder <strong>🗑 Entfernen</strong> löscht ein Pattern direkt vom Zeitstrahl.</div>`;
    }

    container.innerHTML=`<div class="tl-scroll"><div class="tl-grid" style="--bars:${totalBars}"><div class="tl-header-row"><span class="tl-corner">SPUR / QUELLE</span><div class="tl-ruler" style="--bars:${totalBars}">${rulerCells}</div></div>${lanesHtml}</div></div>${inspectorHtml}`;
  }

  function render() {
    $('session-title').value=session.title;$('tempo').value=session.tempo;$('swing').value=session.swing;$('swing-value').textContent=Math.round(session.swing*100)+'%';
    renderInstruments();renderEditor();renderFX();renderSong();
  }
  function notice(message) {clearTimeout(noticeTimer);$('notice').textContent=message;$('notice').classList.add('visible');noticeTimer=setTimeout(()=>$('notice').classList.remove('visible'),4500);}
  function persist() {
    clearTimeout(saveTimer);
    try {localStorage.setItem(KEY,JSON.stringify(session));$('save-status').textContent='Lokal gespeichert · '+new Date().toLocaleTimeString('de-DE',{hour:'2-digit',minute:'2-digit'});persistFailed=false;}
    catch {$('save-status').textContent='Lokales Speichern nicht verfügbar · Datei sichern';if(!persistFailed)notice('Lokales Speichern nicht verfügbar. Bitte die Session als Datei speichern.');persistFailed=true;}
  }
  function changed() {dirty=true;engine.update();$('save-status').textContent='Änderungen werden gesichert …';clearTimeout(saveTimer);saveTimer=setTimeout(persist,350);}
  function stop() {engine.stop();lastEvent=null;$('play').setAttribute('aria-pressed','false');$('run-led').classList.remove('on');$('transport-status').textContent='STOPPED';$('position').textContent='001:01';renderInstruments();renderEditor();highlight();}
  let starting=false;
  async function play() {
    if(starting)return;
    if(engine.playing){stop();return;}
    starting=true;
    try {await engine.start();if(engine.playing){$('play').setAttribute('aria-pressed','true');$('run-led').classList.add('on');$('transport-status').textContent='RUNNING';}}
    catch(error){stop();notice(error.message);}finally{starting=false;}
  }
  function onStep(event) {
    const oldPatterns=lastEvent?.trackPatterns?.join(',') ?? String(lastEvent?.position.pattern);
    lastEvent=event;
    const newPatterns=event.trackPatterns?.join(',') ?? String(event.position.pattern);
    $('position').textContent=String(event.bar+1).padStart(3,'0')+':'+String(event.step+1).padStart(2,'0');
    if(session.mode==='song'&&oldPatterns!==newPatterns){renderInstruments();renderEditor();}
    highlight();
  }
  function highlight() {
    document.querySelectorAll('.playhead').forEach(el=>el.classList.remove('playhead'));
    document.querySelectorAll('.song-slot.current').forEach(el=>el.classList.remove('current'));
    document.querySelectorAll('.tl-ruler-cell.current').forEach(el=>el.classList.remove('current'));
    if(!lastEvent||!engine.playing)return;
    const n=lastEvent.step;
    document.querySelectorAll('.mini-steps').forEach(el=>el.children[n]?.classList.add('playhead'));
    document.querySelectorAll(`[data-column="${n}"]`).forEach(el=>el.classList.add('playhead'));
    if(session.mode==='song') {
      document.querySelector(`[data-slot="${lastEvent.position.index}"]`)?.classList.add('current');
      const arr=currentArrangement(),totalBeats=M.arrangementDurationBeats(arr);
      if(totalBeats>0) {
        const activeBar=Math.floor((((lastEvent.bar*4)%totalBeats)+totalBeats)%totalBeats/4);
        document.querySelector(`.tl-ruler-cell[data-bar="${activeBar}"]`)?.classList.add('current');
      }
    }
  }
  async function audition(i,n) {try{await engine.audition(i,n);}catch(e){notice(e.message);}}
  function edit(i,scroll=false) {selected=i;if(i<2){const notes=pattern(i).filter(n=>n.on).map(n=>n.note);if(notes.length)base=Math.max(24,Math.min(72,Math.floor(Math.min(...notes)/12)*12));}renderInstruments();renderEditor();if(scroll)$('editor').scrollIntoView({behavior:'smooth',block:'nearest'});}
  function replaceSession(next) {stop();session=next;dirty=false;selected=0;selectedBlockId=null;base=36;editorPositions.fill(null);$('editor').replaceChildren();render();persist();}
  function confirmReplace() {return !dirty||confirm('Aktuelle Session ersetzen? Sie ist lokal gesichert. Für eine separate Kopie zuerst „Speichern“ verwenden.');}
  function safeFilename(title,ext) {
    return (title.replace(/[^a-zA-Z0-9äöüÄÖÜß _-]/g,'').trim()||'Redbird')+ext;
  }
  function downloadJSON(payload,filename,message) {
    persist();
    const blob=new Blob([JSON.stringify(payload,null,2)],{type:'application/json'}),url=URL.createObjectURL(blob),a=document.createElement('a');
    a.href=url;a.download=filename;a.click();setTimeout(()=>URL.revokeObjectURL(url),1000);dirty=false;notice(message);
  }
  function exportFile() {
    downloadJSON(session,safeFilename(session.title,'.redbirdweb'),'Session als .redbirdweb exportiert.');
  }
  function exportDesktopFile() {
    const desktopDoc=M.toDesktopSong(session);
    downloadJSON(desktopDoc,safeFilename(session.title,'.redbirdsong'),'Desktop-Song (.redbirdsong) für macOS Redbird-App exportiert.');
  }
  async function importFile(file) {
    if(!file)return;
    try {
      if(file.size>2*1024*1024)throw new Error('Die Datei ist zu groß (maximal 2 MB).');
      const parsed=JSON.parse(await file.text());
      const next=M.validateSession(parsed);
      if(confirmReplace()){replaceSession(next);notice('Session geladen: '+session.title);}
    }catch(error){notice(error instanceof SyntaxError?'Die Datei enthält kein gültiges JSON. Originale .rbs-Dateien werden nicht unterstützt.':error.message);}
    $('file-input').value='';
  }

  document.addEventListener('click',e=>{
    const b=e.target.closest('[data-action]');if(!b)return;
    const action=b.dataset.action,i=Number(b.dataset.track),t=session.tracks[i];

    // 4-Track Song Timeline actions
    if(action==='tl-select') {
      selectedBlockId=Number(b.dataset.id);renderTimeline();return;
    }
    if(action==='tl-delete') {
      e.stopPropagation();
      const id=Number(b.dataset.id),arr=materializeArrangement();
      for(let u=0;u<4;u++) arr.tracks[u]=arr.tracks[u].filter(x=>x.id!==id);
      if(selectedBlockId===id) selectedBlockId=null;
      renderTimeline();changed();return;
    }
    if(action==='tl-insert-at') {
      const u=Number(b.dataset.unit),beat=Number(b.dataset.beat),arr=materializeArrangement();
      const pat=laneSourcePatterns[u]??session.tracks[u].pattern;
      const newBlock={id:allocateBlockId(arr),pattern:pat,startBeat:beat,durationBeats:4};
      if(canPlaceBlock(arr.tracks[u],newBlock)) {
        arr.tracks[u].push(newBlock);arr.tracks[u].sort((a,c)=>a.startBeat-c.startBeat);
        selectedBlockId=newBlock.id;renderTimeline();changed();
      } else notice('Kein Platz an dieser Taktposition.');
      return;
    }
    if(action==='tl-append') {
      const u=Number(b.dataset.unit),arr=materializeArrangement(),track=arr.tracks[u];
      const pat=laneSourcePatterns[u]??session.tracks[u].pattern;
      const startBeat=track.length?track[track.length-1].startBeat+track[track.length-1].durationBeats:0;
      if(startBeat+4<=65536&&track.length<256) {
        const newBlock={id:allocateBlockId(arr),pattern:pat,startBeat,durationBeats:4};
        track.push(newBlock);selectedBlockId=newBlock.id;renderTimeline();changed();
      }
      return;
    }
    if(action==='tl-pop') {
      const u=Number(b.dataset.unit),arr=materializeArrangement(),track=arr.tracks[u];
      if(track.length) {
        const removed=track.pop();
        if(selectedBlockId===removed.id)selectedBlockId=null;
        renderTimeline();changed();
      }
      return;
    }
    if(action==='tl-clear-unit') {
      const u=Number(b.dataset.unit),arr=materializeArrangement();
      arr.tracks[u]=[];renderTimeline();changed();return;
    }
    if(action==='tl-rep') {
      const id=Number(b.dataset.id),delta=Number(b.dataset.delta),arr=materializeArrangement();
      const info=findTimelineBlock(id);if(!info)return;
      const nextDur=Math.max(4,info.block.durationBeats+delta*4);
      const candidate={...info.block,durationBeats:nextDur};
      if(canPlaceBlock(arr.tracks[info.unit],candidate,id)) {
        info.block.durationBeats=nextDur;renderTimeline();changed();
      } else notice('Verlängerung überlappt mit nachfolgendem Block.');
      return;
    }
    if(action==='tl-move') {
      const id=Number(b.dataset.id),delta=Number(b.dataset.delta),arr=materializeArrangement();
      const info=findTimelineBlock(id);if(!info)return;
      const nextStart=Math.max(0,info.block.startBeat+delta);
      const candidate={...info.block,startBeat:nextStart};
      if(canPlaceBlock(arr.tracks[info.unit],candidate,id)) {
        info.block.startBeat=nextStart;arr.tracks[info.unit].sort((a,c)=>a.startBeat-c.startBeat);
        renderTimeline();changed();
      } else notice('Zielposition ist bereits belegt.');
      return;
    }
    if(action==='tl-dup') {
      const id=Number(b.dataset.id),arr=materializeArrangement();
      const info=findTimelineBlock(id);if(!info)return;
      const candidate={id:allocateBlockId(arr),pattern:info.block.pattern,startBeat:info.block.startBeat+info.block.durationBeats,durationBeats:info.block.durationBeats};
      if(canPlaceBlock(arr.tracks[info.unit],candidate)) {
        arr.tracks[info.unit].push(candidate);arr.tracks[info.unit].sort((a,c)=>a.startBeat-c.startBeat);
        selectedBlockId=candidate.id;renderTimeline();changed();
      } else notice('Direkt hinter dem Block ist kein Platz zum Duplizieren.');
      return;
    }

    if(action==='edit'){edit(i,true);return;}
    if(action==='drum-step') {
      const voice=selectedVoice[i-2],step=Number(b.dataset.step),row=pattern(i)[voice];
      row[step]=row[step]>=2?0:row[step]+1;
      updateDrumAccent(i,step);
      // Update in place: keyboard focus and mobile page position stay stable.
      b.classList.toggle('lit',row[step]>0);b.classList.toggle('accent',isAccent(row[step]));b.textContent=String(step+1).padStart(2,'0');
      const label=`${t.type} ${M.voiceNames(i)[voice]} Step ${step+1}: ${HIT_NAMES[row[step]]}`;
      b.setAttribute('aria-pressed',row[step]>0);b.setAttribute('aria-label',label);b.title=label+' · Tippen: an / Accent / aus';
      if(selected===i)renderEditor();
      changed();return;
    }
    if(action==='audition'){audition(i,Number(b.dataset.note));return;}
    if(action==='voice'){selectedVoice[i-2]=Number(b.dataset.voice);selected=i;renderDrum(i);renderEditor();audition(i,Number(b.dataset.voice));return;}
    if(action==='pattern'){t.pattern=Number(b.dataset.pattern);laneSourcePatterns[i]=t.pattern;renderInstruments();renderEditor();renderTimeline();changed();return;}
    if(action==='mute'||action==='solo'){t[action]=!t[action];renderInstruments();changed();return;}
    if(action==='wave'){t.wave=b.dataset.wave;renderSynth(i);changed();return;}
    if(action==='copy'){clipboard={type:i<2?'bass':'drum',data:M.clone(pattern(i)),accentRow:t.accentRows?.[patternIndex(i)]?.slice()};notice('Pattern '+(patternIndex(i)+1)+' kopiert.');return;}
    if(action==='paste') {
      if(!clipboard||clipboard.type!==(i<2?'bass':'drum')){notice('Zuerst ein Pattern desselben Instrumenttyps kopieren.');return;}
      if(i>=2&&(t.accentRows||clipboard.accentRow)){
        t.accentRows??=Array(8).fill(null);
        t.accentRows[patternIndex(i)]=clipboard.accentRow?.map(value=>i===2?Math.min(1,value):value)??null;
      }
      t.patterns[patternIndex(i)]=i===2?clipboard.data.map(row=>row.map(value=>value>=3?(isAccent(value)?2:1):value)):M.clone(clipboard.data);
    }
    if(action==='clear'){
      t.patterns[patternIndex(i)]=i<2?M.blankBass():M.blankDrums();
      if(t.accentRows)t.accentRows[patternIndex(i)]=null;
    }
    if(action==='random') {
      if(t.accentRows)t.accentRows[patternIndex(i)]=null;
      if(i<2)t.patterns[patternIndex(i)]=Array.from({length:16},()=>({on:Math.random()<.75,note:36+[0,0,3,7,10,12][Math.floor(Math.random()*6)],accent:Math.random()<.25,slide:Math.random()<.25}));
      else t.patterns[patternIndex(i)]=Array.from({length:11},(_,v)=>Array.from({length:16},(_,n)=>v===0&&n%4===0?2:Math.random()<(v===10?.35:.07)?1:0));
    }
    if(action==='transpose')pattern(i).forEach(n=>n.note=Math.min(84,Math.max(24,n.note+Number(b.dataset.amount))));
    if(['clear','paste','random','transpose'].includes(action)){renderInstruments();renderEditor();changed();return;}
    if(action==='fx'){session.fx[b.dataset.key]=!session.fx[b.dataset.key];renderFX();changed();return;}
    if(action==='remove-song'&&session.song.length>1){
      session.song.splice(Number(b.dataset.index),1);
      if(session.arrangement)delete session.arrangement;
      renderSong();changed();
    }
  });
  function applyKnob(el,value) {
    const min=Number(el.dataset.min),max=Number(el.dataset.max),step=Number(el.dataset.step);
    value=Math.max(min,Math.min(max,Math.round(value/step)*step));value=Number(value.toFixed(4));
    set(el.dataset.knob,value);
    if(!previewMode&&/^tracks\.3\.voices\.(9|10)\.level$/.test(el.dataset.knob)){
      session.tracks[3].voices[9].level=value;
      session.tracks[3].voices[10].level=value;
    }
    el.style.setProperty('--angle',(-135+270*(value-min)/(max-min))+'deg');
    const text=displayValue(value,el.dataset.kind);el.setAttribute('aria-valuenow',value);el.setAttribute('aria-valuetext',text);el.title=el.getAttribute('aria-label')+': '+text;el.nextElementSibling.textContent=text;changed();
  }
  let dragKnob=null,paint=null,touchTap=null;
  document.addEventListener('pointerdown',e=>{
    const knobEl=e.target.closest('[data-knob]');
    if(knobEl&&e.button===0){e.preventDefault();knobEl.focus();dragKnob={el:knobEl,y:e.clientY,value:get(knobEl.dataset.knob),id:e.pointerId};knobEl.setPointerCapture(e.pointerId);return;}
    const cell=e.target.closest('[data-cell]');
    // Touch belongs to native scrolling until a stationary tap is complete.
    // Editing on pointerdown would change a note before Android starts panning.
    if(cell&&e.pointerType==='touch') {
      if(touchTap)touchTap.moved=true;
      else touchTap={cell,id:e.pointerId,x:e.clientX,y:e.clientY,moved:!e.isPrimary};
      return;
    }
    if(cell&&e.button===0){e.preventDefault();cell.focus();paint={kind:cell.dataset.cell,value:null,visited:new Set()};paintCell(cell,e.shiftKey,e.altKey);}
  });
  document.addEventListener('pointermove',e=>{
    if(touchTap&&e.pointerId===touchTap.id&&Math.hypot(e.clientX-touchTap.x,e.clientY-touchTap.y)>8)touchTap.moved=true;
    if(dragKnob){const {el,y,value}=dragKnob;applyKnob(el,value+(y-e.clientY)*(Number(el.dataset.max)-Number(el.dataset.min))/140);return;}
    if(paint&&e.buttons===1){const cell=document.elementFromPoint(e.clientX,e.clientY)?.closest('[data-cell]');if(cell)paintCell(cell,e.shiftKey,e.altKey);}
  });
  document.addEventListener('pointerup',e=>{
    if(touchTap&&e.pointerId===touchTap.id) {
      const tap=touchTap;touchTap=null;
      if(!tap.moved&&tap.cell.isConnected) {
        e.preventDefault();paint={kind:tap.cell.dataset.cell,value:null,visited:new Set()};paintCell(tap.cell,e.shiftKey,e.altKey);
      }
    }
    finishGesture();
  });
  document.addEventListener('pointercancel',finishGesture);
  window.addEventListener('blur',finishGesture);
  function finishGesture() {
    dragKnob=null;touchTap=null;
    if(paint){paint=null;renderInstruments();renderEditor();}
  }
  function paintCell(cell,accent=false,flam=false) {
    if(cell.dataset.cell!==paint.kind)return;
    const n=Number(cell.dataset.step),note=Number(cell.dataset.note),voice=Number(cell.dataset.voice),p=pattern(selected),kind=cell.dataset.cell;
    const key=kind==='bass'?n+':'+note:kind==='drum'?voice+':'+n:n;
    if(paint.visited.has(key))return;paint.visited.add(key);
    if(kind==='bass') {
      if(paint.value===null)paint.value=!(p[n].on&&p[n].note===note);
      p[n].note=note;p[n].on=paint.value;
      document.querySelectorAll(`.grid-cell[data-cell="bass"][data-step="${n}"]`).forEach(el=>{const on=p[n].on&&Number(el.dataset.note)===note;el.classList.toggle('note-on',on);el.setAttribute('aria-pressed',on);});
      if(paint.value&&!engine.playing)audition(selected,note);
    } else if(kind==='drum') {
      if(paint.value===null){
        const target=flam&&selected===3?(accent?4:3):(accent?2:1);
        paint.value=target===1?(p[voice][n]?0:1):(p[voice][n]===target?0:target);
      }
      p[voice][n]=paint.value;updateDrumAccent(selected,n);cell.classList.toggle('drum-on',paint.value>0);cell.classList.toggle('drum-accent',isAccent(paint.value));cell.setAttribute('aria-pressed',paint.value>0);
    } else {
      if(paint.value===null)paint.value=!p[n][kind];p[n][kind]=paint.value;cell.classList.toggle('flag-on',paint.value);cell.textContent=paint.value?'●':'·';cell.setAttribute('aria-pressed',paint.value);
    }
    changed();
  }
  document.addEventListener('click',e=>{
    const cell=e.target.closest('[data-cell]');if(cell&&e.detail===0){paint={kind:cell.dataset.cell,value:null,visited:new Set()};paintCell(cell,e.shiftKey,e.altKey);finishGesture();}
  });
  document.addEventListener('contextmenu',e=>{
    const cell=e.target.closest('[data-cell="drum"]');if(!cell)return;e.preventDefault();
    const row=pattern(selected)[Number(cell.dataset.voice)],n=Number(cell.dataset.step);row[n]=row[n]===2?1:2;updateDrumAccent(selected,n);renderInstruments();renderEditor();changed();
  });
  document.addEventListener('dblclick',e=>{const el=e.target.closest('[data-knob]');if(el)applyKnob(el,Number(el.dataset.default));});
  document.addEventListener('keydown',e=>{
    // Only handle keyboard shortcuts when Classic Mode is actually visible
    const classicRoot=document.querySelector('main.studio');
    if(classicRoot&&(classicRoot.style.display==='none'||classicRoot.hidden||classicRoot.offsetParent===null))return;
    const k=e.target.closest('[data-knob]');
    if(k){
      const delta=['ArrowUp','ArrowRight'].includes(e.key)?1:['ArrowDown','ArrowLeft'].includes(e.key)?-1:0;
      if(delta){e.preventDefault();applyKnob(k,get(k.dataset.knob)+delta*Number(k.dataset.step)*(e.shiftKey?10:1));return;}
      if(e.key==='Home'||e.key==='End'){e.preventDefault();applyKnob(k,Number(k.dataset[e.key==='Home'?'min':'max']));return;}
    }
    if((e.key==='Backspace'||e.key==='Delete')&&selectedBlockId&&!e.target.closest('input,select,textarea,dialog')) {
      e.preventDefault();
      const arr=materializeArrangement();
      for(let u=0;u<4;u++) arr.tracks[u]=arr.tracks[u].filter(x=>x.id!==selectedBlockId);
      selectedBlockId=null;renderTimeline();changed();return;
    }
    if(e.key===' '&&!e.repeat&&!e.target.closest('input,select,textarea,button,dialog')){e.preventDefault();play();}
    if((e.ctrlKey||e.metaKey)&&e.key.toLowerCase()==='s'){e.preventDefault();exportFile();}
  });
  document.addEventListener('input',e=>{
    const el=e.target;
    if(el.dataset.bind){set(el.dataset.bind,el.hasAttribute('data-number')||el.type==='range'?Number(el.value):el.value);if(el.nextElementSibling?.tagName==='OUTPUT')el.nextElementSibling.textContent=Math.round(Number(el.value)*100)+'%';changed();}
    if(el.id==='swing'){session.swing=Number(el.value);$('swing-value').textContent=Math.round(session.swing*100)+'%';changed();}
    if(el.id==='session-title'){session.title=el.value;changed();}
  });
  document.addEventListener('change',e=>{
    const el=e.target;
    if(el.id==='tempo'){const value=Number(el.value);session.tempo=Number.isFinite(value)?Math.max(60,Math.min(240,value)):128;el.value=session.tempo;changed();}
    if(el.dataset.engineTrack!==undefined){
      const i=Number(el.dataset.engineTrack),kind=Number(el.value);
      session.tracks[i].synthPatch.kind=kind;
      renderSynth(i);changed();
      document.querySelector(`[data-engine-track="${i}"]`).focus({preventScroll:true});
      return;
    }
    if(el.id==='octave'){base=Number(el.value);renderEditor(true);}
    if(el.id==='voice-select'){selectedVoice[selected-2]=Number(el.value);renderDrum(selected);renderEditor();}
    if(el.dataset.song){
      session.song[Number(el.dataset.index)][el.dataset.song]=Number(el.value);
      if(session.arrangement)delete session.arrangement;
      renderSong();changed();
    }
    if(el.dataset.tlSource!==undefined){
      laneSourcePatterns[Number(el.dataset.tlSource)]=Number(el.value);
    }
    if(el.dataset.tlEditPattern!==undefined){
      const id=Number(el.dataset.tlEditPattern),arr=materializeArrangement();
      const info=findTimelineBlock(id);
      if(info){info.block.pattern=Number(el.value);renderTimeline();changed();}
    }
  });
  $('play').addEventListener('click',play);$('stop').addEventListener('click',stop);
  $('rewind').addEventListener('click',async()=>{const wasPlaying=engine.playing;stop();if(wasPlaying)await play();});
  $('new').addEventListener('click',()=>{if(confirmReplace())replaceSession(M.createSession());});
  $('save').addEventListener('click',exportFile);
  $('export-desktop')?.addEventListener('click',exportDesktopFile);
  $('open').addEventListener('click',()=>$('file-input').click());
  $('file-input').addEventListener('change',e=>importFile(e.target.files[0]));
  $('load-demo').addEventListener('click',()=>{if(confirmReplace())replaceSession(M.demo(Number($('demo').value)));});
  $('pattern-mode').addEventListener('click',()=>setMode('pattern'));$('song-mode').addEventListener('click',()=>setMode('song'));
  function setMode(mode){const running=engine.playing;stop();session.mode=mode;render();changed();if(running)play();}
  $('add-song').addEventListener('click',()=>{
    if(session.song.length>=64){notice('Maximal 64 Taktgruppen.');return;}
    session.song.push({pattern:session.song.at(-1).pattern,repeats:1});
    if(session.arrangement)delete session.arrangement;
    renderSong();changed();
  });
  $('sync-timeline')?.addEventListener('click',()=>{
    session.arrangement={loop:true,tracks:Array.from({length:4},(_,u)=>[{id:u+1,pattern:session.tracks[u].pattern,startBeat:0,durationBeats:4}])};
    selectedBlockId=1;renderTimeline();changed();
  });
  $('clear-timeline')?.addEventListener('click',()=>{
    session.arrangement={loop:true,tracks:[[],[],[],[]]};
    selectedBlockId=null;renderTimeline();changed();
  });

  const helpDialog=$('help-dialog');
  for(const id of ['help','footer-help'])$(id).addEventListener('click',()=>helpDialog.showModal());
  $('close-help').addEventListener('click',()=>helpDialog.close());
  // Safari/iPadOS fallback for <dialog closedby="any"> light-dismiss
  if(helpDialog && !('closedBy' in HTMLDialogElement.prototype)) {
    helpDialog.addEventListener('click',event=>{
      if(event.target!==helpDialog)return;
      const rect=helpDialog.getBoundingClientRect();
      const inside=rect.top<=event.clientY&&event.clientY<=rect.top+rect.height&&rect.left<=event.clientX&&event.clientX<=rect.left+rect.width;
      if(!inside)helpDialog.close();
    });
  }

  if('serviceWorker' in navigator && (location.protocol==='http:'||location.protocol==='https:')) {
    navigator.serviceWorker.register('./sw.js').catch(()=>{});
  }

  window.addEventListener('pagehide',()=>{persist();engine.stop();});
  document.addEventListener('visibilitychange',()=>{if(document.hidden)persist();});
  function frame(){engine.frame();const level=engine.meter(),height=Math.min(100,Math.max(0,(20*Math.log10(level||.00001)+48)/48*100));document.querySelectorAll('.vu-fill').forEach(el=>el.style.height=height+'%');requestAnimationFrame(frame);}
  render();requestAnimationFrame(frame);
  if(persistFailed){$('save-status').textContent='Lokale Sicherung nicht verfügbar oder ungültig · Datei sichern';notice('Keine gültige lokale Sicherung verfügbar. Demo geladen.');}
})();
