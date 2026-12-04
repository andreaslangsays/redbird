import '../model.js';

const model=globalThis.RedbirdModel;

export class NativeSequencer {
  constructor(engine,rate,onStep,onEnd=()=>{}) {
    this.engine=engine;this.rate=rate;this.onStep=onStep;this.onEnd=onEnd;
    this.frame=0;this.playing=false;this.audible=false;this.nextStep=Infinity;
    this.gates=[Infinity,Infinity];this.slides=[false,false];
    this.rows=[new Uint8Array(12),new Uint8Array(12)];
    this.flamRow=new Uint8Array(12);this.flam=Infinity;
  }

  update(session) {
    const engine=this.engine;
    if(session.tempo!==this.session?.tempo&&Number.isFinite(this.flam)) {
      this.flam=this.frame+(this.flam-this.frame)*this.session.tempo/session.tempo;
    }
    this.session=session;
    for(const [address,value] of model.nativeParameters(session))engine.set(address,value);
    for(let unit=0;unit<2;unit++){
      const base=unit===0?0x7100:0x7200;
      const patch=session.tracks[unit].synthPatch;
      engine.set(base,patch.kind);
      for(const [i,key] of ['attack','release','sustain','shape','spread','motion'].entries()) {
        engine.set(base+1+i,patch[key]);
      }
    }
  }

  start() {
    this.stop();
    this.step=0;this.bar=0;this.nextStep=this.frame;this.playing=true;this.audible=true;
  }

  stop() {
    this.playing=false;this.audible=false;this.nextStep=Infinity;this.flam=Infinity;
    this.gates.fill(Infinity);this.slides.fill(false);this.engine.reset();
  }

  audition(unit,note) {
    this.audible=true;
    if(unit<2) {
      this.slides[unit]=false;this.engine.bass(unit,note,false,false);
      this.gates[unit]=this.frame+Math.round(this.rate*.22);
    } else {
      this.engine.drum(unit,unit===3?model.WEB_TO_909[note]:note+1);
    }
  }

  patternAt(unit,beat) {
    const s=this.session;
    if(s.mode==='pattern')return {pattern:s.tracks[unit].pattern,step:this.step};
    if(!s.arrangement)return {pattern:model.songPosition(s.song,this.bar).pattern,step:this.step};
    const duration=model.arrangementDurationBeats(s.arrangement);
    const position=s.arrangement.loop!==false&&duration>0?beat%duration:beat;
    const block=s.arrangement.tracks[unit].find(({startBeat,durationBeats})=>position>=startBeat&&position<startBeat+durationBeats);
    return block?{pattern:block.pattern,step:Math.floor((position-block.startBeat)*4+1e-6)%16}:null;
  }

  playStep(outputFrame) {
    const s=this.session;
    const beat=this.bar*4+this.step*.25;
    if(s.mode==='song'&&s.arrangement?.loop===false&&beat>=model.arrangementDurationBeats(s.arrangement)){
      this.stop();this.onEnd();return;
    }
    const duration=model.stepDuration(s.tempo,s.swing*.33,this.step)*this.rate;
    const trackPatterns=[null,null,null,null];
    for(let unit=0;unit<4;unit++){
      const slot=this.patternAt(unit,beat);
      const pattern=slot?s.tracks[unit].patterns[slot.pattern]:null;
      trackPatterns[unit]=slot?.pattern??null;
      if(unit<2){
        const note=pattern?.[slot.step];
        if(note?.on){
          this.engine.bass(unit,note.note,note.accent,this.slides[unit]);
          this.gates[unit]=note.slide?Infinity:this.nextStep+duration*(note.gate??.6);
        }else{
          this.engine.rest(unit,note?.note??36,note?.slide??false);
          this.gates[unit]=Infinity;
        }
        this.slides[unit]=Boolean(note?.on&&note.slide);
      }else if(pattern){
        this.drumStep(unit,pattern,slot.step,s.tracks[unit].accentRows?.[slot.pattern]?.[slot.step]);
      }else if(unit===3){
        this.flam=Infinity;
      }
    }
    this.onStep({time:outputFrame/this.rate,step:this.step,bar:this.bar,position:model.songPosition(s.song,this.bar),trackPatterns});
    this.nextStep+=duration;
    if(++this.step===16){this.step=0;this.bar++;}
  }

  drumStep(unit,pattern,step,globalAccent) {
    const row=this.rows[unit-2];
    row.fill(0);
    let hasFlam=false;
    for(let voice=0;voice<11;voice++){
      const hit=pattern[voice][step];
      row[unit===3?model.WEB_TO_909[voice]:voice+1]=hit;
      if(hit===2||hit===4)row[0]=unit===3?2:1;
      hasFlam||=hit>=3;
    }
    if(globalAccent!==undefined)row[0]=globalAccent;
    this.engine.drums(unit,row,false);
    if(unit===3){
      this.flam=Infinity;
      if(hasFlam){
        this.flamRow.set(row);
        const tempo=this.session.tempo;
        const code=Math.round(this.engine.get(0x4001)*127);
        const ticks=Math.floor(code*tempo*1000/700000)+2;
        this.flam=this.nextStep+ticks*this.rate*60/(tempo*192);
      }
    }
  }

  process(left,right,outputFrame) {
    const due=deadline=>deadline<=this.frame+1e-6;
    let offset=0;
    while(offset<left.length){
      for(let unit=0;unit<2;unit++){
        if(due(this.gates[unit])){
          this.engine.rest(unit,0,false);this.gates[unit]=Infinity;this.slides[unit]=false;
        }
      }
      if(due(this.flam)){this.engine.drums(3,this.flamRow,true);this.flam=Infinity;}
      if(this.playing&&due(this.nextStep))this.playStep(outputFrame+offset);
      const next=Math.min(this.nextStep,this.flam,...this.gates);
      const count=Math.min(128,left.length-offset,Math.max(1,Math.ceil(next-this.frame-1e-6)));
      if(this.audible)this.engine.render(left,right,offset,count);
      else{left.fill(0,offset,offset+count);right.fill(0,offset,offset+count);}
      offset+=count;this.frame+=count;
    }
  }
}
