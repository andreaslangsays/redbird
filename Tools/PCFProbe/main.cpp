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
int main() { originalFilterLandmarks();originalEnvelopeRules();stableStereoAndRates();highRatePoleStability();benchmark();std::printf("PCF checks: %d failures\n",failures);return failures?1:0; }
