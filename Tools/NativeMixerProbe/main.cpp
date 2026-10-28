#ifndef MIXER_ENGINE_SOURCE
#define MIXER_ENGINE_SOURCE "../../Sources/RedbirdNativeEngine/src/RedbirdNativeEngine.cpp"
#endif
#include MIXER_ENGINE_SOURCE
#include <cstdio>
#include <cstdlib>
#include <chrono>
#include <new>
static bool guarding=false;
static size_t allocations=0,deallocations=0;
void* operator new(size_t n){if(guarding)++allocations; if(auto*p=std::malloc(n?n:1))return p;throw std::bad_alloc();}
void* operator new[](size_t n){return ::operator new(n);}
void operator delete(void*p) noexcept{if(guarding&&p)++deallocations;std::free(p);}
void operator delete[](void*p) noexcept{::operator delete(p);}
static int failures=0;
static void check(bool condition,const char* message){if(!condition){std::fprintf(stderr,"FAIL: %s\n",message);++failures;}}
using Buses=std::array<std::array<float,512>,13>;
static void render(RedbirdNativeEngine*e,Buses&l,Buses&r,int n=512,uint32_t mask=0){std::array<float*,13> lp{},rp{};for(int b=0;b<13;++b){lp[b]=l[b].data();rp[b]=r[b].data();}redbird_engine_render_multibus(e,n,lp.data(),rp.data(),mask);}
static void mode(RedbirdNativeEngine*e,bool enabled){redbird_engine_set_parameter(e,0x7400,enabled?1:0);}
static RedbirdNativeEngine* fixture(int effect,float amount,bool bypass=false,int unit=2){
 auto*e=redbird_engine_create(48000,512);mode(e,true);
 std::array<float,65536> sample{};for(size_t i=0;i<sample.size();++i)sample[i]=.7f+.2f*std::sin(float(i)*.03f);
 redbird_engine_load_sample(e,unit==2?1000:1026,sample.data(),sample.size(),48000);
 redbird_engine_set_parameter(e,unit==2?0x301b:0x401c,1);
 redbird_engine_set_parameter(e,unit==2?0x3008:0x4005,1);
 redbird_engine_set_parameter(e,0x5013,1);redbird_engine_set_parameter(e,0x5012,1);redbird_engine_set_parameter(e,0x500f,1);
 constexpr uint32_t power[]{0x500e,0x5002,0x5011};constexpr uint32_t route808[]{0x301f,0x3020,0x3021};constexpr uint32_t route909[]{0x4020,0x4021,0x4022};
 redbird_engine_set_parameter(e,power[effect],1);redbird_engine_set_parameter(e,unit==2?route808[effect]:route909[effect],bypass?0:1);
 redbird_engine_set_parameter(e,0x7410+unit*16+effect,amount);
 redbird_engine_trigger_drum(e,unit,1,1,.5,1,.5,false,.5);return e;
}
static void endpoints() {
 for(int effect=0;effect<3;++effect) {
  auto*dry=fixture(effect,0);auto*wet=fixture(effect,1);
  auto*half=fixture(effect,.5);auto*bypass=fixture(effect,1,true);
  auto*legacy=fixture(effect,1);mode(legacy,false);
  Buses dl{},dr{},wl{},wr{},hl{},hr{},bl{},br{},ll{},lr{};
  for(int i=0;i<16;++i) {
   render(dry,dl,dr);render(wet,wl,wr);render(half,hl,hr);
   render(bypass,bl,br);render(legacy,ll,lr);
  }
  double difference=0;bool dryEqual=true,midpoint=true,wetEqual=true;
  for(int i=0;i<512;++i) {
   dryEqual=dryEqual&&std::abs(dl[3][i]-bl[3][i])<1e-6;
   midpoint=midpoint&&std::abs(hl[3][i]-(dl[3][i]+wl[3][i])*.5f)<2e-6;
   wetEqual=wetEqual&&std::abs(wl[3][i]-ll[3][i])<1e-6;
   difference+=std::abs(wl[3][i]-dl[3][i]);
  }
  check(dryEqual,"Zero amount equals dry bypass");
  check(midpoint,"Half wet is dry/wet midpoint");
  check(wetEqual,"Fully wet equals established single-source effect");
  check(difference>.001,"Fully wet changes source");
  for(auto*e:{dry,wet,half,bypass,legacy})redbird_engine_destroy(e);
 }
}
static void residualRouting(){for(int effect=0;effect<3;++effect){auto*e=fixture(effect,1);Buses l{},r{};for(int i=0;i<16;++i)render(e,l,r,512,1<<4);double energy=0;for(float v:l[0])energy+=v*v;check(energy<1e-14,"Active drum stem excluded before nonlinear channel FX");redbird_engine_destroy(e);auto*f=fixture(effect,1);for(int i=0;i<16;++i)render(f,l,r,512,(1<<3)|(1<<4));energy=0;double full=0;for(int i=0;i<512;++i){energy+=l[0][i]*l[0][i];full+=l[3][i]*l[3][i];}check(energy<1e-14&&full>.001,"Active drum full mix stays full and excluded from master");redbird_engine_destroy(f);}}
static void parameterContract(){auto*e=redbird_engine_create(48000,512);check(redbird_engine_get_parameter(e,0x7400)==0,"Default legacy mode");for(int u=0;u<4;++u)for(int fx=0;fx<3;++fx)check(redbird_engine_get_parameter(e,0x7410+u*16+fx)==1,"Default wet amount");redbird_engine_set_parameter(e,0x7410,.5f);check(redbird_engine_get_parameter(e,0x7400)==1,"Mix automation activates channel topology");check(redbird_engine_get_parameter(e,0x7410)==.5f,"Getter returns mix target");redbird_engine_set_parameter(e,0x500e,0);redbird_engine_set_parameter(e,0x100b,0);mode(e,false);check(redbird_engine_get_parameter(e,0x7410)==.5f,"Bypass/global/mode preserve amount");redbird_engine_destroy(e);}

static void secondDrum(RedbirdNativeEngine*e) {
 std::array<float,65536> sample{};for(size_t i=0;i<sample.size();++i)sample[i]=.9f*std::sin(float(i)*.017f);
 redbird_engine_load_sample(e,1026,sample.data(),sample.size(),48000);
 redbird_engine_set_parameter(e,0x4005,1);redbird_engine_set_parameter(e,0x401c,1);
 redbird_engine_trigger_drum(e,3,1,1,.5,1,.5,false,.5);
}
static void channelIsolation(){for(int fx:{1,2}) {
 auto*single=fixture(fx,1);auto*both=fixture(fx,1);secondDrum(both);
 redbird_engine_set_parameter(both,fx==1?0x4021:0x4022,1);
 Buses sl{},sr{},bl{},br{};bool same=true;
 for(int block=0;block<24;++block){render(single,sl,sr);render(both,bl,br);for(int i=0;i<512;++i)same=same&&std::abs(sl[3][i]-bl[3][i])<1e-6;}
 check(same,fx==1?"PCF history independent of other channel":"Compressor envelope independent of other channel");
 check(redbird_engine_get_parameter(both,fx==1?0x3020:0x3021)==1&&redbird_engine_get_parameter(both,fx==1?0x4021:0x4022)==1,"Multiple channel assignments coexist");
 // Compare the second processor against the same source in a separate engine.
 auto*reference=fixture(fx,1,true);secondDrum(reference);redbird_engine_set_parameter(reference,fx==1?0x4021:0x4022,1);
 redbird_engine_reset(both);redbird_engine_reset(reference);
 redbird_engine_trigger_drum(both,2,1,1,.5,1,.5,false,.5);redbird_engine_trigger_drum(reference,2,1,1,.5,1,.5,false,.5);
 redbird_engine_trigger_drum(both,3,1,1,.5,1,.5,false,.5);redbird_engine_trigger_drum(reference,3,1,1,.5,1,.5,false,.5);
 same=true;for(int block=0;block<24;++block){render(reference,sl,sr);render(both,bl,br);for(int i=0;i<512;++i)same=same&&std::abs(sl[8][i]-bl[8][i])<1e-6;}
 check(same,"Second channel state independent of first channel");
 for(auto*e:{single,both,reference})redbird_engine_destroy(e);
}}

static void partialResidualAndMaster(){
 for(int fx=0;fx<3;++fx){auto*full=fixture(fx,1);auto*residual=fixture(fx,1);
  std::array<float,65536> sample{};for(int i=0;i<65536;++i)sample[i]=.4f*std::sin(i*.04f);
  for(auto*e:{full,residual}){redbird_engine_load_sample(e,1023,sample.data(),sample.size(),48000);redbird_engine_trigger_drum(e,2,6,1,.5,1,.5,false,.5);}
  // The reference has only the non-diverted rimshot. Removing BD at source
  // must yield the same nonlinear chain as rendering that source alone.
  redbird_engine_all_notes_off(residual);redbird_engine_trigger_drum(residual,2,6,1,.5,1,.5,false,.5);
  Buses fl{},fr{},rl{},rr{};bool same=true;
  for(int block=0;block<24;++block){render(full,fl,fr,512,1<<4);render(residual,rl,rr,512,1<<4);for(int i=0;i<512;++i)same=same&&std::abs(fl[0][i]-rl[0][i])<1e-6&&std::abs(fr[0][i]-rr[0][i])<1e-6;}
  check(same,"Partial drum residual matches processing undiverted sources alone");
  redbird_engine_destroy(full);redbird_engine_destroy(residual);
 }
 auto*channel=fixture(2,1);auto*master=fixture(2,1);secondDrum(channel);secondDrum(master);
 for(auto*e:{channel,master})redbird_engine_set_parameter(e,0x4022,1);
 redbird_engine_set_parameter(master,0x5001,1);
 Buses cl{},cr{},ml{},mr{};bool same=true;double difference=0;
 for(int block=0;block<24;++block){render(channel,cl,cr);render(master,ml,mr);for(int i=0;i<512;++i){same=same&&cl[3][i]==ml[3][i]&&cl[8][i]==ml[8][i];difference+=std::abs(cl[0][i]-ml[0][i]);}}
 check(same,"Master compressor does not alter per-channel compressor envelopes");
 check(difference>.01,"Independent master compressor remains effective after channel compressors");
 redbird_engine_destroy(channel);redbird_engine_destroy(master);
}

static void legacyAndTransitions(){auto*original=fixture(1,1);auto*configured=fixture(1,1);
 mode(original,false);mode(configured,false);
 for(int u=0;u<4;++u)for(int fx=0;fx<3;++fx)redbird_engine_set_parameter(configured,0x7410+u*16+fx,.2f);
 mode(configured,false);Buses ol{},orr{},cl{},cr{};bool same=true;
 for(int block=0;block<24;++block){render(original,ol,orr);render(configured,cl,cr);for(int b=0;b<13;++b)for(int i=0;i<512;++i)same=same&&ol[b][i]==cl[b][i]&&orr[b][i]==cr[b][i];}
 check(same,"Legacy topology ignores all stored channel amounts exactly");
 // A constant source has no discontinuity of its own, so a one-sample jump is
 // evidence of an abrupt topology or wet/bypass switch.
 auto*e=fixture(0,1);mode(e,false);std::array<float,65536> sample{};sample.fill(.4f);redbird_engine_load_sample(e,1000,sample.data(),sample.size(),48000);redbird_engine_all_notes_off(e);redbird_engine_trigger_drum(e,2,1,1,.5,1,.5,false,.5);
 for(int i=0;i<8;++i)render(e,cl,cr);
 float previous=cl[3][511];double largest=0;bool finite=true;
 for(int block=0;block<32;++block){
   mode(e,block<16);redbird_engine_set_parameter(e,0x7430,block%2?.1f:.9f);if(block>=16)mode(e,false);
   if(block>0&&block<16&&block%4==0)redbird_engine_set_parameter(e,0x301f,block%8?1:0);
   render(e,cl,cr);
   for(int i=0;i<512;++i){largest=std::max(largest,double(std::abs(cl[3][i]-previous)));previous=cl[3][i];for(int b=0;b<13;++b)finite=finite&&std::isfinite(cl[b][i])&&std::isfinite(cr[b][i]);}
 }
 check(finite,"Topology changes and automation stay finite");check(largest<.01,"Topology/wet/bypass transitions avoid one-sample level jump");
 check(redbird_engine_latency_frames(e)==0,"Channel FX add no render latency");
 for(auto*p:{original,configured,e})redbird_engine_destroy(p);
}
static void stress(){
 for(double rate:{44100.,48000.,96000.})for(int frames:{64,128,512}) {
  auto*e=redbird_engine_create(rate,512);mode(e,true);
  for(int u=0;u<2;++u){redbird_engine_set_parameter(e,u?0x7200:0x7100,3);for(int n=0;n<5;++n)redbird_engine_note_on_synth(e,u,uint8_t(36+12*u+3*n),.8f,false,0);}
  std::array<float,4096> sample{};for(int i=0;i<4096;++i)sample[i]=.1f*std::sin(i*.1f);
  for(int id=1000;id<=1045;++id)redbird_engine_load_sample(e,id,sample.data(),sample.size(),rate);
  for(uint32_t id:{0x100b,0x100c,0x100d,0x200b,0x200c,0x200d,0x301f,0x3020,0x3021,0x4020,0x4021,0x4022,0x5001,0x5002,0x5009,0x500e,0x5011})redbird_engine_set_parameter(e,id,1);
  for(uint32_t id:{0x1009,0x2009,0x301d,0x401e})redbird_engine_set_parameter(e,id,.5f);
  redbird_engine_set_parameter(e,0x5003,37);redbird_engine_set_parameter(e,0x5006,.8f);
  Buses l{},r{};render(e,l,r,frames);std::array<double,400> times{};bool finite=true;
  allocations=deallocations=0;guarding=true;
  for(int block=0;block<400;++block){auto start=std::chrono::steady_clock::now();
   if(block%8==0)for(int u:{2,3})for(int instrument=1;instrument<=11;++instrument)redbird_engine_trigger_drum(e,u,instrument,1,-1,-1,-1,false,-1);
   if(block%40==0){redbird_engine_set_parameter(e,0x7431,float(block%80)/80);mode(e,block%80==0);}
   render(e,l,r,frames);times[block]=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count();
   for(int b=0;b<13;++b)for(int i=0;i<frames;++i)finite=finite&&std::isfinite(l[b][i])&&std::isfinite(r[b][i]);
  }
  guarding=false;std::sort(times.begin(),times.end());const double budget=frames/rate*1000;
  std::printf("Mixer %.0f Hz/%d frames: median %.3f, p99 %.3f, max %.3f ms; budget %.3f ms; allocations/frees %zu/%zu\n",rate,frames,times[200],times[396],times.back(),budget,allocations,deallocations);
  check(finite,"Stress output finite");check(allocations==0&&deallocations==0,"Render/event/automation allocation guard 0/0");check(times[396]<budget,"Stress p99 meets realtime callback budget");
  redbird_engine_destroy(e);
 }
}
int main(){parameterContract();endpoints();residualRouting();channelIsolation();partialResidualAndMaster();legacyAndTransitions();stress();std::printf("Native mixer: %d failures\n",failures);return failures?1:0;}
