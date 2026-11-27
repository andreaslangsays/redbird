/* Native browser Web Audio: scheduled synth envelopes, percussion and master FX. */
(function (root) {
  'use strict';
  const M=root.RedbirdModel;
  const hz=note=>440*Math.pow(2,(note-69)/12);
  const cutoff=value=>70*Math.pow(160,value);
  const PCF=[[1,.2,.7,.3,1,.25,.5,.2,.8,.2,.6,.3,1,.5,.3,.2],
    [1,1,.2,.2,.7,.7,.2,.2,1,1,.3,.3,.7,.7,.2,.2],
    [1,.8,.6,.4,.2,.4,.6,.8,1,.8,.6,.4,.2,.4,.6,.8],
    [1,.15,.15,.8,.15,.15,.6,.15,.15,1,.15,.15,.8,.15,.5,.15]];
  const DELAYS=[.25,.5,.75,1,1.5,2];
  const TAU=2*Math.PI;

  // Fourier coefficients let Web Audio band-limit pulse and morphed waves.
  function periodicWave(context, layers) {
    const real=new Float32Array(65),imag=new Float32Array(65);
    for(const {type,mix,width=.5} of layers) {
      for(let h=1;h<real.length;h++) {
        if(type==='sine') {if(h===1)imag[h]+=mix;}
        else if(type==='triangle') {
          if(h%2===1)imag[h]+=mix*8*(h%4===1?1:-1)/(Math.PI*h)**2;
        }
        else if(type==='sawtooth')imag[h]-=mix*2/(Math.PI*h);
        else {
          real[h]+=mix*2*Math.sin(TAU*h*width)/(Math.PI*h);
          imag[h]+=mix*2*(1-Math.cos(TAU*h*width))/(Math.PI*h);
        }
      }
    }
    return context.createPeriodicWave(real,imag);
  }
  class RedbirdAudio {
    constructor(getSession,onStep) {
      this.getSession=getSession;this.onStep=onStep;this.ctx=null;this.playing=false;
      this.pending=[];this.sources=new Set();this.generation=0;this.step=0;this.bar=0;
    }
    async ready() {
      if(!this.ctx) {
        const AC=root.AudioContext||root.webkitAudioContext;
        if(!AC)throw new Error('Dieser Browser unterstützt Web Audio nicht. Bitte einen aktuellen Browser verwenden.');
        this.ctx=new AC();
        this.noise=this.ctx.createBuffer(1,this.ctx.sampleRate*2,this.ctx.sampleRate);
        const d=this.noise.getChannelData(0);for(let i=0;i<d.length;i++)d[i]=Math.random()*2-1;
      }
      if(this.ctx.state==='suspended'||this.ctx.state==='interrupted')await this.ctx.resume();
      if(!this.graph)this.build();
    }
    build() {
      const c=this.ctx;
      this.input=c.createGain();this.input.gain.value=.5;
      this.dist=c.createWaveShaper();this.dist.oversample='2x';
      this.pcf=c.createBiquadFilter();this.pcf.type='lowpass';
      this.dry=c.createGain();this.wet=c.createGain();this.delay=c.createDelay(3);this.feedback=c.createGain();
      this.delayTone=c.createBiquadFilter();this.delayTone.type='lowpass';this.delayTone.frequency.value=4000;
      this.comp=c.createDynamicsCompressor();this.comp.knee.value=12;this.comp.attack.value=.005;this.comp.release.value=.18;
      this.master=c.createGain();this.analyser=c.createAnalyser();this.analyser.fftSize=256;
      this.input.connect(this.dist);this.dist.connect(this.pcf);
      this.pcf.connect(this.dry);this.dry.connect(this.comp);
      this.pcf.connect(this.delay);this.delay.connect(this.delayTone);this.delayTone.connect(this.feedback);this.feedback.connect(this.delay);
      this.delayTone.connect(this.wet);this.wet.connect(this.comp);this.comp.connect(this.master);
      this.master.connect(this.analyser);this.analyser.connect(c.destination);
      this.mix=Array.from({length:4},()=>{
        const gain=c.createGain(),pan=c.createStereoPanner();gain.connect(pan);pan.connect(this.input);return {gain,pan};
      });
      this.basses=this.getSession().tracks.slice(0,2).map((track,i)=>this.buildBass(i,track));
      this.driveKey='';this.graph=true;this.update();
    }
    buildBass(i,track) {
      const c=this.ctx,{kind,shape,spread,motion}=track.synthPatch;
      const filter=c.createBiquadFilter(),amp=c.createGain(),output=c.createGain();
      filter.type='lowpass';amp.gain.value=0;filter.connect(amp);output.connect(this.mix[i].gain);
      const voice={kind,filter,amp,output,nodes:[filter,amp,output],oscillators:[],pitches:[],slide:false};

      const oscillator=(wave,{ratio=1,detune=0,destination=filter,level=1,pan=0,trackPitch=true}={})=>{
        const osc=c.createOscillator(),gain=c.createGain();
        if(typeof wave==='string')osc.type=wave;else osc.setPeriodicWave(wave);
        osc.detune.value=detune;gain.gain.value=level;osc.connect(gain);
        if(pan) {
          const panner=c.createStereoPanner();panner.pan.value=pan;
          gain.connect(panner);panner.connect(destination);voice.nodes.push(panner);
        } else gain.connect(destination);
        voice.nodes.push(osc,gain);voice.oscillators.push(osc);
        if(trackPitch)voice.pitches.push({parameter:osc.frequency,ratio});
        osc.start();
        return {osc,gain};
      };

      switch(kind) {
        case 0:
          voice.osc=oscillator(track.wave).osc;
          break;
        case 1: {
          const wave=periodicWave(c,[{type:'sawtooth',mix:1-shape},{type:'pulse',mix:shape,width:.22}]);
          const detune=spread*24;
          oscillator(wave,{level:.45,detune:-detune});
          oscillator(wave,{level:.45,detune});
          oscillator(wave,{ratio:.5,level:motion*.5,detune:detune*.25});
          break;
        }
        case 2: {
          const wave=periodicWave(c,[{type:'sawtooth',mix:.5},{type:'pulse',mix:.5,width:.1+.8*shape}]);
          oscillator(wave,{level:.85});oscillator('square',{ratio:.5,level:spread*.55});
          if(motion>0) {
            const wet=c.createGain(),lfo=c.createOscillator();
            wet.gain.value=motion*.45;lfo.type='triangle';lfo.frequency.value=.15+motion*1.4;
            wet.connect(output);voice.nodes.push(wet,lfo);voice.oscillators.push(lfo);
            for(const side of [-1,1]) {
              const delay=c.createDelay(.03),depth=c.createGain(),pan=c.createStereoPanner();
              delay.delayTime.value=.009;depth.gain.value=side*.0025;pan.pan.value=side;
              lfo.connect(depth);depth.connect(delay.delayTime);amp.connect(delay);delay.connect(pan);pan.connect(wet);
              voice.nodes.push(delay,depth,pan);
            }
            lfo.start();
          }
          break;
        }
        case 3:
          for(const offset of [0,-.18,.19,-.58,.57,-1,1]) {
            oscillator('sawtooth',{
              detune:offset*spread*(8+38*spread),
              level:offset===0?.18+shape*.27:.18-shape*.09,
              pan:offset*motion
            });
          }
          break;
        case 4: {
          const carrier=oscillator('sine',{level:.9}).osc,ratio=1+Math.min(7,Math.floor(shape*8));
          const modulator=oscillator('sine',{ratio,destination:carrier.frequency,level:0});
          voice.fm={depth:modulator.gain.gain,ratio};
          break;
        }
        case 5: {
          const waves=['sine','triangle','pulse','sawtooth'];
          const position=shape*3,index=Math.min(2,Math.floor(position)),blend=position-index;
          const wave=periodicWave(c,[{type:waves[index],mix:1-blend},{type:waves[index+1],mix:blend}]);
          const main=oscillator(wave,{level:.85}).osc;
          oscillator('sine',{ratio:.5,level:spread*.5});
          if(motion>0) {
            const lfo=oscillator('sine',{destination:main.detune,level:motion*9,trackPitch:false}).osc;
            lfo.frequency.value=.15+motion*1.4;
          }
          break;
        }
      }
      amp.connect(output);
      return voice;
    }
    disposeBass(voice,fade=false) {
      const now=this.ctx.currentTime,end=now+(fade?.012:0);
      if(fade) {
        voice.output.gain.setValueAtTime(1,now);
        voice.output.gain.linearRampToValueAtTime(0,end);
        voice.oscillators[0].onended=()=>voice.nodes.forEach(node=>node.disconnect());
      } else voice.nodes.forEach(node=>node.disconnect());
      voice.oscillators.forEach(osc=>osc.stop(end));
    }
    update() {
      if(!this.graph)return;
      const s=this.getSession(),f=s.fx,c=this.ctx,t=c.currentTime;
      const smooth=(p,v)=>p.setTargetAtTime(v,t,.015);
      const solo=s.tracks.some(x=>x.solo);
      s.tracks.forEach((track,i)=>{
        smooth(this.mix[i].gain.gain,track.mute||(solo&&!track.solo)?0:track.level);
        smooth(this.mix[i].pan.pan,track.pan);
        if(i<2) {
          const voice=this.basses[i];
          if(voice.kind!==track.synthPatch.kind) {
            this.disposeBass(voice,true);
            this.basses[i]=this.buildBass(i,track);
          } else if(voice.kind===0)voice.osc.type=track.wave;
        }
      });
      const key=f.distOn+':'+f.drive;
      if(this.driveKey!==key) {
        if(!f.distOn)this.dist.curve=null;
        else {
          const curve=new Float32Array(2048),drive=1+f.drive*32;
          for(let i=0;i<curve.length;i++){const x=i*2/(curve.length-1)-1;curve[i]=Math.tanh(x*drive)/Math.tanh(drive)*.8;}
          this.dist.curve=curve;
        }
        this.driveKey=key;
      }
      this.pcf.type=f.pcfOn?f.pcfType:'lowpass';
      if(!f.pcfOn) {
        // Remove lookahead events as well as returning the filter to full range.
        this.pcf.frequency.cancelScheduledValues(t);
        smooth(this.pcf.frequency,Math.min(22000,c.sampleRate*.49));
      }
      else if(!this.playing)smooth(this.pcf.frequency,cutoff(f.pcfCutoff));
      smooth(this.pcf.Q,f.pcfOn?f.pcfRes*12:.01);
      smooth(this.delay.delayTime,DELAYS[f.delayTime]*60/s.tempo);
      smooth(this.feedback.gain,f.delayOn?f.feedback:0);
      smooth(this.wet.gain,f.delayOn?f.delayMix:0);smooth(this.dry.gain,1);
      smooth(this.comp.threshold,f.compOn?f.threshold:0);smooth(this.comp.ratio,f.compOn?f.ratio:1);
      smooth(this.master.gain,f.volume*.65);
    }
    async start() {
      const token=++this.generation;
      await this.ready();
      if(token!==this.generation||this.playing)return;
      this.playing=true;this.step=0;this.bar=0;this.next=this.ctx.currentTime+.055;this.pending=[];
      this.basses.forEach(b=>b.slide=false);this.update();this.tick();
      this.timer=setInterval(()=>this.tick(),25);
    }
    tick() {
      if(!this.playing)return;
      if(this.next<this.ctx.currentTime-.2)this.next=this.ctx.currentTime+.02;
      while(this.next<this.ctx.currentTime+.1) {
        const s=this.getSession(),position=M.songPosition(s.song,this.bar);
        const duration=M.stepDuration(s.tempo,s.swing,this.step);
        const trackPatterns=[0,1,2,3].map(i=>s.mode==='song'?M.trackPatternAtBar(s,i,this.bar):s.tracks[i].pattern);
        s.tracks.forEach((track,i)=>{
          const pattern=trackPatterns[i];
          if(pattern===null||pattern===undefined) {
            if(i<2)this.bass(i,{on:false,note:36,accent:false,slide:false},this.next,duration);
            return;
          }
          if(i<2)this.bass(i,track.patterns[pattern][this.step],this.next,duration);
          else track.patterns[pattern].forEach((row,v)=>{const hit=row[this.step];
            if(hit)this.drum(i,v,hit===2||hit===4?1:.68,this.next);
            if(i===3&&hit>=3)this.drum(i,v,.8,this.next+.028);});
        });
        if(s.fx.pcfOn) {
          const f=s.fx,level=PCF[f.pcfPattern%PCF.length][this.step];
          const value=Math.max(.02,Math.min(1,f.pcfCutoff+(level-.5)*f.pcfDepth));
          this.pcf.frequency.setTargetAtTime(cutoff(value),this.next,.012);
        }
        this.pending.push({time:this.next,step:this.step,bar:this.bar,position,trackPatterns});
        this.next+=duration;this.step++;
        if(this.step===16){this.step=0;this.bar++;}
      }
    }
    frame() {
      if(!this.ctx)return;
      let event;
      while(this.pending.length&&this.pending[0].time<=this.ctx.currentTime)event=this.pending.shift();
      if(event)this.onStep(event);
    }
    bass(i,n,time,duration) {
      const track=this.getSession().tracks[i],v=this.basses[i],a=v.amp.gain,patch=track.synthPatch;
      const release=v.kind===0?.007:.006+patch.release**2*.25;
      if(!n.on){a.setTargetAtTime(0,time,v.kind===0?.006:release);v.slide=false;return;}
      const frequency=hz(n.note+track.tune);
      const pitch=(parameter,value)=>{
        if(v.slide)parameter.setTargetAtTime(value,time,.025);
        else parameter.setValueAtTime(value,time);
      };
      for(const {parameter,ratio} of v.pitches)pitch(parameter,frequency*ratio);
      if(v.fm) {
        const modFrequency=frequency*v.fm.ratio;
        const index=Math.min(patch.spread*(1+patch.motion*6),Math.max(0,this.ctx.sampleRate*.4/modFrequency-1));
        pitch(v.fm.depth,modFrequency*index);
      }
      if(!v.slide)a.setValueAtTime(0,time);
      const accent=n.accent?1+track.accent*.8:1;
      const attack=v.kind===0?.004:Math.min(duration*.55,.003+patch.attack**2*.25);
      a.linearRampToValueAtTime(.23*accent,time+attack);
      const sustain=v.kind===0?.1:.18*patch.sustain;
      a.setTargetAtTime(sustain*accent,time+attack+.014,.07+track.decay*.25);
      if(!n.slide)a.setTargetAtTime(0,time+duration*(n.gate??.78),release);
      const base=cutoff(track.cutoff),peak=Math.min(18000,base*(1+track.env*(n.accent?12:7)));
      v.filter.Q.setValueAtTime(.5+track.resonance*17,time);
      v.filter.frequency.setValueAtTime(peak,time);
      // A target envelope can be interrupted by the next peak; a distant ramp
      // endpoint would otherwise flatten decay between closely spaced notes.
      v.filter.frequency.setTargetAtTime(base,time+.003,.025+track.decay*.2);
      v.slide=n.slide;
    }
    drum(unit,voice,velocity,time) {
      const c=this.ctx,track=this.getSession().tracks[unit],v=track.voices[voice];
      if(v.level===0||velocity===0)return;
      const is909=unit===3,tuning=Math.pow(2,v.tune/12),decay=.45+v.decay*1.5;
      const amp=c.createGain();amp.connect(this.mix[unit].gain);
      const strength=velocity*v.level;
      const nodes=[amp],sources=[];
      let end=time+.1;
      const env=(node,length,level,attack=.001)=>{
        node.gain.setValueAtTime(.00001,time);node.gain.linearRampToValueAtTime(Math.max(.00001,level),time+attack);
        node.gain.exponentialRampToValueAtTime(.00001,time+length);end=Math.max(end,time+length+.03);
      };
      const tone=(frequency,length,level,type='sine',drop=0)=>{
        const osc=c.createOscillator(),g=c.createGain();osc.type=type;
        osc.frequency.setValueAtTime(frequency*tuning,time);
        if(drop)osc.frequency.exponentialRampToValueAtTime(drop*tuning,time+.045);
        osc.connect(g);g.connect(amp);env(g,length*decay,level*strength);nodes.push(osc,g);sources.push(osc);
      };
      const noise=(frequency,length,level,type='highpass',q=.7)=>{
        const src=c.createBufferSource(),filter=c.createBiquadFilter(),g=c.createGain();src.buffer=this.noise;
        filter.type=type;filter.frequency.value=frequency*tuning;filter.Q.value=q;
        src.connect(filter);filter.connect(g);g.connect(amp);env(g,length*decay,level*strength);
        nodes.push(src,filter,g);sources.push(src);return g;
      };
      switch(voice) {
        case 0: tone(is909?150:125,is909?.38:.58,.95,'sine',is909?48:42);if(is909)noise(1800,.025,.2);break;
        case 1: tone(185,.12,.27,'triangle',125);noise(is909?1900:1300,.19,.55,'highpass');break;
        case 2: case 3: case 4: tone([0,0,110,155,210][voice],.25,.65,'sine',[0,0,65,100,145][voice]);if(is909)noise(1600,.06,.09);break;
        case 5: tone(820,.035,.32,'triangle');tone(540,.026,.25,'square');break;
        case 6: {
          const g=noise(1300,.22,.65,'bandpass',.8);
          for(let j=0;j<3;j++){g.gain.setValueAtTime(strength*.0001,time+j*.012);g.gain.linearRampToValueAtTime(strength*.65,time+j*.012+.001);g.gain.exponentialRampToValueAtTime(strength*.04,time+j*.012+.009);}
          g.gain.setValueAtTime(strength*.35,time+.04);g.gain.exponentialRampToValueAtTime(.00001,time+.22*decay);break;
        }
        case 7: tone(is909?600:540,.13,.17,'square');tone(is909?890:800,.13,.17,'square');break;
        case 8: noise(5400,.65,.26,'highpass');tone(730,.3,.04,'square');break;
        case 9: noise(is909?6500:7200,.28,.25,'highpass');break;
        case 10: noise(is909?7400:8200,.045,.32,'highpass');break;
      }
      sources.forEach(src=>{this.sources.add(src);src.onended=()=>{this.sources.delete(src);src.disconnect();};src.start(time);src.stop(end);});
      // Disconnect the short-lived graph when its final source ends.
      const last=sources[sources.length-1];
      if(last)last.onended=()=>{this.sources.delete(last);nodes.forEach(n=>n.disconnect());};
    }
    async audition(unit,note) {
      await this.ready();
      if(unit<2)this.bass(unit,{on:true,note,accent:false,slide:false},this.ctx.currentTime+.005,.2);
      else this.drum(unit,note,.8,this.ctx.currentTime+.005);
    }
    stop() {
      ++this.generation;clearInterval(this.timer);this.playing=false;this.pending=[];
      if(!this.graph)return;
      const t=this.ctx.currentTime;
      this.master.gain.cancelScheduledValues(t);this.master.gain.setValueAtTime(0,t);
      this.sources.forEach(s=>{try{s.stop();}catch{}});this.sources.clear();
      this.basses.forEach(b=>this.disposeBass(b));
      for(const key of ['input','dist','pcf','dry','wet','delay','feedback','delayTone','comp','master','analyser'])this[key].disconnect();
      this.mix.forEach(m=>{m.gain.disconnect();m.pan.disconnect();});this.graph=false;
    }
    meter() {
      if(!this.graph)return 0;
      const data=new Float32Array(this.analyser.fftSize);this.analyser.getFloatTimeDomainData(data);
      return Math.sqrt(data.reduce((s,x)=>s+x*x,0)/data.length);
    }
  }
  root.RedbirdAudio=RedbirdAudio;
})(globalThis);
