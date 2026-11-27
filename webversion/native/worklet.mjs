import {NativeEngine} from './engine.mjs';
import {NativeSequencer} from './sequencer.mjs';

class RedbirdProcessor extends AudioWorkletProcessor {
  constructor() {
    super();
    this.transport=0;
    this.port.onmessage=({data})=>{
      try {
        if(data.type==='init'){
          const engine=new NativeEngine(data.wasm,data.bank,sampleRate);
          this.player=new NativeSequencer(engine,sampleRate,
            event=>this.port.postMessage({type:'step',event,transport:this.transport}),
            ()=>this.port.postMessage({type:'end',transport:this.transport}));
          this.port.postMessage({type:'ready'});
        }else if(this.player){
          switch(data.type){
            case 'session':this.player.update(data.session);break;
            case 'start':this.transport=data.transport;this.player.start();break;
            case 'stop':this.player.stop();break;
            case 'audition':this.player.audition(data.unit,data.note);break;
          }
        }
      }catch(error){this.fail(error);}
    };
  }

  fail(error) {
    this.player=null;
    this.port.postMessage({type:'error',message:error.message});
  }

  process(_inputs,outputs) {
    const [left,right]=outputs[0];
    if(this.player&&left&&right){
      try{this.player.process(left,right,currentFrame);}
      catch(error){left.fill(0);right.fill(0);this.fail(error);}
    }
    return true;
  }
}

registerProcessor('redbird-native',RedbirdProcessor);
