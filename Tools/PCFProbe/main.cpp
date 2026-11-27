// White-box DSP checks compile the production C++ source without a Swift/UI host.
#include "../../Sources/RedbirdNativeEngine/src/RedbirdNativeEngine.cpp"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <new>

static bool allocation_guard=false;
static size_t render_allocations=0,render_frees=0;
void* operator new(std::size_t n) { if(allocation_guard)++render_allocations;if(void* p=std::malloc(n?n:1))return p;throw std::bad_alloc(); }
void* operator new[](std::size_t n) { return ::operator new(n); }
void operator delete(void* p) noexcept { if(allocation_guard&&p)++render_frees;std::free(p); }
void operator delete[](void* p) noexcept { ::operator delete(p); }

static int failures = 0;
static void check(bool value, const char* message) {
    if (!value) { ++failures; std::fprintf(stderr, "FAIL: %s\n", message); }
}
static void originalFilterLandmarks() {
    auto* engine = redbird_engine_create(44100, 512);
    // Independently recovered from the original initializer at Q code 64, index 256.
    constexpr double a1 = 1.9715917110443115, a2 = .974466860294342;
    for (bool bp : {false, true}) {
        auto& filter = engine->pcf_l; filter.reset();
        const double gain = bp ? .06642710417509079 : .002375396667048335;
        double previous = 0, older = 0;
        for (int i=0; i<64; ++i) {
            const double input = i == 0 ? 1 : 0;
            const double feed = gain * (input - (bp && i==1 ? 1 : 0));
            const double expected = feed + a1*previous - a2*older;
            const float actual = filter.process(float(input), 256.f/511, 64.f/127, bp);
            if (i<6) check(std::abs(actual-expected)<1e-6, bp ? "Original BP impulse" : "Original LP impulse");
            older=previous;previous=expected;
        }
    }
    redbird_engine_destroy(engine);
}
static void originalEnvelopeRules() {
    for(double rate : {44100.,48000.,96000.,192000.}) {
        redbird::NativePCFEnvelope e;e.prepare(rate);
        float first=e.advance(0,120,.1f,1,1),last=first;
        for(int i=1;i<int(rate*.5);++i)last=e.advance(0,120,.1f,1,1);
        check(first==last,"Decay endpoint holds through empty steps");
        e.reset();
        float previous=0,boundary=0;
        for(int i=0;i<int(rate*.125)+1;++i) { previous=boundary;boundary=e.advance(12,120,.2f,1,1); }
        check(std::abs(boundary-previous)<.0001f,"Encoded slow attack has no step jump");
        float later=boundary;
        for(int i=0;i<int(rate*.02);++i)later=e.advance(12,120,.2f,1,1);
        check(later>boundary+.025f,"Encoded slow attack rises towards its target");
        e.reset();
        float opening=0;
        for(int i=0;i<int(rate*.1);++i)opening=e.advance(0,120,.1f,.6f,.5f);
        const double expected=52./511+(285./511)*std::pow(double(.9995f),44100*.1/4);
        check(std::abs(opening-expected)<.00002,"Original decay/intensity across sample rates");
    }
}
static void stableStereoAndRates() {
    for(double rate:{22050.,44100.,48000.,96000.,192000.}) {
        auto* engine=redbird_engine_create(rate,512);
        for(int i=0;i<20000;++i) {
            const float cutoff=float(i%2000)/1999;
            const float y=engine->pcf_l.process(float(std::sin(i*.01)),cutoff,1,i%4000>=2000);
            const float silence=engine->pcf_r.process(0,cutoff,1,i%4000>=2000);
            check(std::isfinite(y)&&std::abs(y)<100,"Stable swept PCF across rates and modes");
            check(silence==0,"No stereo cross-talk");
        }
        redbird_engine_destroy(engine);
    }
}
static void highRatePoleStability() {
    for(double rate:{176400.,192000.}) {
        auto* engine=redbird_engine_create(rate,512);
        float peak=0,last=0;
        for(int i=0;i<int(rate*2);++i) {
            last=engine->pcf_l.process(i<int(rate)?1.f:0.f,.003784295171f,1.f/127,false);
            peak=std::max(peak,std::abs(last));
        }
        check(std::isfinite(peak)&&peak<4,"Sustained low cutoff must stay bounded at high rates");
        check(std::abs(last)<.001f,"High-rate PCF must decay after its input stops");
        redbird::PCFCoefficients coefficients;coefficients.prepare(rate);
        size_t unstable=0;
        for(int q=0;q<128;++q)for(int i=0;i<32768;++i) {
            const auto c=coefficients.at(float(i)/32767,float(q)/127);
            if(!(c.feedback2<1 && 1-c.feedback1+c.feedback2>0 && 1+c.feedback1+c.feedback2>0))++unstable;
        }
        check(unstable==0,"Every interpolated high-rate pole pair must remain stable");
        redbird_engine_destroy(engine);
    }
}
// Small-signal DC checks isolate feedback loss from oscillator/limiter levels.
// These relative passband landmarks come from the original initializer's
// pole/gain coefficients at a fixed physical cutoff, compared with Q bank zero.
static void synthResonancePassband() {
    for(float cutoff:{100.f,1000.f,5000.f})for(float slope:{0.f,1.f}) {
        const double expected=cutoff==100?.5625:cutoff==1000?.378229385879483:.38;
        for(int mode=1;mode<6;++mode) {
            double low=0,high=0;
            for(int resonant=0;resonant<2;++resonant) {
                redbird::ModernSynthVoice voice;redbird::SynthVoiceControls controls;
                controls.tables=&redbird::synth_tables();controls.sr=48000;controls.mode=mode;
                controls.base_cutoff=cutoff;controls.current[2]=float(resonant);controls.filter_slope_mix=slope;
                float l=0,r=0;voice.render(l,r,controls,false);voice.filter.fill(0);
                const float drive=mode==1?.45f:mode==2?.18f:.28f;
                double output=0;
                for(int i=0;i<96000;++i)output=voice.run_ladder(voice.filter,1e-6f,drive,slope);
                (resonant?high:low)=output;
            }
            check(std::abs(low/1e-6-1)<.002,"Zero resonance keeps its original passband level");
            check(std::abs(high/low-expected)<.008,"Synth resonance retains original-derived relative passband level");
        }
    }
}
static void synthResonanceLandmarksAndStability() {
    const auto& table=redbird::synth_resonance_table();
    struct Landmark { double hz;float resonance;double feedback,level; };
    for(auto v:{Landmark{366.491228387077,4.f/7,3.0007766059571765,.4977214684659935},
                Landmark{2803.3828500576774,1,3.9178834925686314,.38},
                Landmark{100,1,2.8,.5625},Landmark{1000,1,3.858800538028837,.378229385879483}}) {
        const auto actual=table.at(v.hz,v.resonance);
        check(std::abs(actual.feedback-v.feedback)<.001,"Original-derived synth damping landmark");
        check(std::abs(actual.relative_level-v.level)<.001,"Original-derived synth gain landmark");
    }
    for(double rate:{22050.,44100.,48000.,96000.,192000.}) {
        for(int mode=1;mode<6;++mode)for(float slope:{0.f,.5f,1.f}) {
            redbird::ModernSynthVoice voice;redbird::SynthVoiceControls controls;
            controls.tables=&redbird::synth_tables();controls.sr=rate;controls.mode=mode;
            bool bounded=true;float last=0;
            for(int i=0;i<int(rate*.25);++i) {
                const float resonance=float(i%1000)/999;
                const double cutoff=30+std::min(15000.,rate*.39)*double(i%2000)/1999;
                const float source=i<int(rate*.15)?float(.2*std::sin(i*.1)):0;
                controls.current[2]=resonance;controls.base_cutoff=cutoff;controls.filter_slope_mix=slope;
                float l=0,r=0;voice.render(l,r,controls,false);
                const double output=voice.run_ladder(voice.side_filter,source,mode==1?.45f:mode==2?.18f:.28f,slope);
                bounded=bounded&&std::isfinite(output)&&std::abs(output)<8;
                last=float(output);
            }
            check(bounded,"All synth filters remain bounded under resonance/cutoff automation at every rate/slope");
            check(std::abs(last)<.03f,"Synth filters return to silence after a modulated input");
        }
    }
}
static void openRBStability() {
    for (double rate : {22050., 44100., 48000., 96000., 192000.}) {
        redbird::OpenRB303Voice voice;
        voice.init(rate);
        voice.param_waveform = 1;
        voice.note_on(48, 1, true, false);
        bool bounded = true;
        float peak = 0;
        for (int frame = 0; frame < int(rate * .5); ++frame) {
            voice.param_cutoff = float(frame % 2999) / 2998;
            voice.param_resonance = float(frame % 1999) / 1998;
            const float sample = voice.render_sample();
            peak = std::max(peak, std::abs(sample));
            bounded = bounded && std::isfinite(sample) && std::abs(sample) < 8;
        }
        check(bounded && peak > .001f, "OpenRB remains audible and bounded under automation at every rate");
        voice.reset();
        check(voice.render_sample() == 0, "OpenRB hard reset clears the pending block and resampler");
    }
}
static void benchmark() {
    auto* engine = redbird_engine_create(48000, 512);
    for (int u=0;u<2;++u) {
        redbird_engine_set_parameter(engine,u?0x7200:0x7100,3);
        redbird_engine_set_parameter(engine,u?0x200c:0x100c,1);
        for (int n=0;n<5;++n) redbird_engine_note_on_synth(engine,u,uint8_t(36+u*12+n*3),.7f,false,0);
    }
    redbird_engine_set_parameter(engine,0x5002,1);
    redbird_engine_set_parameter(engine,0x5003,37);
    redbird_engine_set_parameter(engine,0x5006,.8f);
    std::array<float,512> l{},r{};
    for(int i=0;i<16;++i)redbird_engine_render(engine,512,l.data(),r.data());
    std::array<double,1000> timings{};
    const auto start=std::chrono::steady_clock::now();
    allocation_guard=true;
    for(int i=0;i<1000;++i) {
        const auto before=std::chrono::steady_clock::now();
        redbird_engine_render(engine,512,l.data(),r.data());
        timings[i]=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-before).count();
    }
    allocation_guard=false;
    const double ms=std::chrono::duration<double,std::milli>(std::chrono::steady_clock::now()-start).count();
    std::printf("10 voices + shared modulated PCF: %.3f ms for 10.667 s audio (%.1fx realtime)\n",ms,10666.667/ms);
    std::sort(timings.begin(),timings.end());
    std::printf("512-frame callback: median %.3f ms, p99 %.3f ms, max %.3f ms; budget 10.667 ms\n",timings[500],timings[990],timings.back());
    std::printf("Render C++ allocations/frees: %zu/%zu\n",render_allocations,render_frees);
    check(render_allocations==0&&render_frees==0,"Render must not allocate or free");
    redbird_engine_destroy(engine);
}
static void realtimeLiveChordsAndDrums() {
    auto* engine=redbird_engine_create(48000,512);
    redbird_engine_set_parameter(engine,0x7100,1);
    redbird_engine_set_parameter(engine,0x7200,3);
    std::array<float,512> sample{};sample.fill(.01f);
    for(int id=1000;id<=1045;++id)redbird_engine_load_sample(engine,id,sample.data(),512,48000);
    std::array<float,512> l{},r{};std::array<uint64_t,10> tokens{};
    redbird_engine_render(engine,512,l.data(),r.data());
    render_allocations=render_frees=0;allocation_guard=true;
    for(int block=0;block<256;++block) {
        if(block%8==0) {
            for(int unit=0;unit<2;++unit)for(int n=0;n<5;++n) {
                auto& token=tokens[unit*5+n];
                redbird_engine_note_off_synth(engine,unit,token);
                token=redbird_engine_note_on_synth(engine,unit,uint8_t(36+unit*12+n*3+block%12),.78f,false,0);
            }
            for(int instrument=1;instrument<=11;++instrument)for(int unit:{2,3})
                redbird_engine_trigger_drum(engine,unit,instrument,redbird_control_drum_step_gain(unit,1+instrument%3,true,1,false),-1,-1,-1,false,-1);
        }
        redbird_engine_render(engine,512,l.data(),r.data());
    }
    allocation_guard=false;
    std::printf("Live chords + simultaneous drum hits: allocations/frees %zu/%zu\n",render_allocations,render_frees);
    check(render_allocations==0&&render_frees==0,"Live-note/drum event handling must not allocate or free");
    redbird_engine_destroy(engine);
}
int main() { originalFilterLandmarks();originalEnvelopeRules();stableStereoAndRates();highRatePoleStability();synthResonancePassband();synthResonanceLandmarksAndStability();openRBStability();realtimeLiveChordsAndDrums();benchmark();std::printf("PCF checks: %d failures\n",failures);return failures?1:0; }
