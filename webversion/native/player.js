/* Main-thread browser adapter. All hosted synthesis and sequencing run in the worklet. */
(function(root){
  'use strict';
  if(root.location.protocol==='file:')return;

  const assetBase=new URL('.',document.currentScript.src);
  const bytes=async path=>{
    const response=await fetch(new URL(path,assetBase));
    if(!response.ok)throw new Error('Redbird-DSP-Datei fehlt: '+path);
    return response.arrayBuffer();
  };

  class RedbirdNativeAudio {
    constructor(getSession,onStep){
      this.getSession=getSession;this.onStep=onStep;this.playing=false;this.transport=0;
    }

    async ready(){
      if(!this.ctx){
        const AC=root.AudioContext||root.webkitAudioContext;
        if(!AC||!root.AudioWorkletNode||!root.WebAssembly){
          throw new Error('Redbird benötigt WebAssembly und AudioWorklet über HTTPS oder localhost.');
        }
        this.ctx=new AC();
      }
      if(!this.ctx.audioWorklet)throw new Error('AudioWorklet ist nur über HTTPS oder localhost verfügbar.');
      // Resume inside the user gesture before fetching the engine files.
      if(this.ctx.state!=='running')await this.ctx.resume();
      if(!this.initialization)this.initialization=this.build().catch(error=>{
        this.dispose();throw error;
      });
      await this.initialization;
    }

    async build(){
      const [wasm,bank]=await Promise.all([
        bytes('redbird.wasm'),bytes('factory.pcm'),
        this.ctx.audioWorklet.addModule(new URL('worklet.mjs',assetBase))
      ]);
      const node=new root.AudioWorkletNode(this.ctx,'redbird-native',{
        numberOfInputs:0,numberOfOutputs:1,outputChannelCount:[2]
      });
      this.node=node;
      this.analyser=this.ctx.createAnalyser();this.analyser.fftSize=256;
      this.meterData=new Float32Array(this.analyser.fftSize);
      node.connect(this.analyser);this.analyser.connect(this.ctx.destination);
      await new Promise((resolve,reject)=>{
        let ready=false;
        const timeout=setTimeout(()=>reject(new Error('Redbird-DSP konnte nicht gestartet werden.')),15000);
        const fail=message=>{
          clearTimeout(timeout);
          if(!ready){reject(new Error(message));return;}
          this.playing=false;this.dispose();
          root.dispatchEvent(new CustomEvent('redbird-audio-error',{detail:message}));
        };
        node.onprocessorerror=()=>fail('Der Redbird-Audioprozessor wurde beendet.');
        node.port.onmessage=({data})=>{
          if(data.type==='ready'){
            ready=true;clearTimeout(timeout);
            if(this.node===node){document.documentElement.dataset.audioEngine='webassembly';resolve();}
          }else if(data.type==='error'){
            fail(data.message);
          }else if(data.transport===this.transport&&this.playing){
            if(data.type==='step')this.latest=data.event;
            if(data.type==='end')root.dispatchEvent(new Event('redbird-audio-end'));
          }
        };
        node.port.postMessage({type:'init',wasm,bank},[wasm,bank]);
      });
    }

    dispose(){
      if(this.node){this.node.disconnect();this.node.port.close();}
      this.analyser?.disconnect();
      this.node=null;this.analyser=null;this.initialization=null;
      delete document.documentElement.dataset.audioEngine;
    }

    update(){this.node?.port.postMessage({type:'session',session:this.getSession()});}
    async start(){
      const transport=++this.transport;
      await this.ready();
      if(transport!==this.transport||this.playing)return;
      this.update();
      this.playing=true;
      this.node.port.postMessage({type:'start',transport});
    }
    async audition(unit,note){
      const transport=this.transport;
      await this.ready();
      if(transport!==this.transport)return;
      this.update();this.node.port.postMessage({type:'audition',unit,note});
    }
    stop(){
      ++this.transport;this.playing=false;this.latest=null;
      this.node?.port.postMessage({type:'stop'});
    }
    frame(){
      if(this.latest&&this.latest.time<=this.ctx.currentTime){
        const event=this.latest;this.latest=null;this.onStep(event);
      }
    }
    meter(){
      if(!this.analyser)return 0;
      this.analyser.getFloatTimeDomainData(this.meterData);
      let sum=0;
      for(const sample of this.meterData)sum+=sample*sample;
      return Math.sqrt(sum/this.meterData.length);
    }
  }

  root.RedbirdAudio=RedbirdNativeAudio;
})(globalThis);
