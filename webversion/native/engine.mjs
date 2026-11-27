// Load the native C++ renderer and its statically linked OpenRB Rust DSP.
// This output-only WASI host exposes no filesystem or environment variables.
function instantiate(module) {
  let memory;
  const write32 = (ptr,value)=>new DataView(memory.buffer).setUint32(ptr,value,true);
  const wasi = {
    environ_get:()=>0,
    environ_sizes_get:(count,bytes)=>{write32(count,0);write32(bytes,0);return 0;},
    clock_time_get:(clock,_precision,ptr)=>{
      const ms=clock===0?Date.now():globalThis.performance?.now()??0;
      new DataView(memory.buffer).setBigUint64(ptr,BigInt(Math.floor(ms*1e6)),true);
      return 0;
    },
    fd_close:()=>8, fd_prestat_get:()=>8, fd_prestat_dir_name:()=>8, fd_seek:()=>8, fd_write:()=>8,
    proc_exit:code=>{throw new Error('Redbird-DSP beendet ('+code+')');}
  };
  const {exports}=new WebAssembly.Instance(module,{wasi_snapshot_preview1:wasi});
  memory=exports.memory;
  exports._initialize();
  return exports;
}

export class NativeEngine {
  constructor(wasm,bank,rate) {
    this.api=instantiate(wasm instanceof WebAssembly.Module?wasm:new WebAssembly.Module(wasm));
    this.handle=this.api.rb_web_create(rate);
    if(!this.handle)throw new Error('Samplerate für Redbird-DSP nicht unterstützt.');
    try {
      this.loadBank(bank);
      this.row=this.api.malloc(12);
      if(!this.row)throw new Error('Speicher für den Redbird-DSP fehlt.');
      this.rowView=new Uint8Array(this.api.memory.buffer,this.row,12);
      this.left=new Float32Array(this.api.memory.buffer,this.api.rb_web_left(),128);
      this.right=new Float32Array(this.api.memory.buffer,this.api.rb_web_right(),128);
    } catch (error) {
      this.api.redbird_engine_destroy(this.handle);
      throw error;
    }
  }

  loadBank(bank) {
    const view=new DataView(bank);
    const header=4+46*4;
    if(view.byteLength<header||view.getUint32(0,false)!==0x52424431)throw new Error('Ungültige Redbird-Samplebank.');
    const counts=Array.from({length:46},(_,i)=>view.getUint32(4+4*i,true));
    if(counts.some(count=>count===0)||header+2*counts.reduce((sum,count)=>sum+count,0)!==view.byteLength) {
      throw new Error('Redbird-Samplebank ist unvollständig.');
    }
    const bytes=view.byteLength-header;
    const pointer=this.api.malloc(bytes);
    if(!pointer)throw new Error('Speicher für die Redbird-Samplebank fehlt.');
    try {
      new Uint8Array(this.api.memory.buffer,pointer,bytes).set(new Uint8Array(bank,header));
      let offset=pointer;
      for(let i=0;i<counts.length;i++) {
        this.api.rb_web_load_pcm(this.handle,1000+i,offset,counts[i]);
        offset+=counts[i]*2;
      }
    } finally {this.api.free(pointer);}
  }

  reset() {
    this.api.redbird_engine_reset(this.handle);
    this.api.redbird_engine_settle_offline_controls(this.handle);
  }
  set(address,value) {this.api.redbird_engine_set_parameter(this.handle,address,value);}
  get(address) {return this.api.redbird_engine_get_parameter(this.handle,address);}
  bass(unit,note,accent,legato) {this.api.redbird_engine_trigger_bass(this.handle,unit,note,1,accent,legato);}
  rest(unit,note,slide) {
    if(slide)this.api.redbird_engine_pause_slide_bass(this.handle,unit,note);
    else this.api.redbird_engine_note_off_bass(this.handle,unit,0);
  }
  drum(unit,voice) {this.api.redbird_engine_trigger_drum(this.handle,unit,voice,.8,-1,-1,-1,false,-1);}
  drums(unit,row,flam) {
    this.rowView.set(row);
    this.api.redbird_engine_drum_step(this.handle,unit,this.row,flam);
  }
  render(left,right,offset,count) {
    this.api.rb_web_render(this.handle,count);
    for(let i=0;i<count;i++){
      left[offset+i]=this.left[i];
      right[offset+i]=this.right[i];
    }
  }
}
