// Compile the actual native renderer to test controls before master saturation.
#include "../../Sources/RedbirdNativeEngine/src/RedbirdNativeEngine.cpp"
#include <cstdio>
#include <tuple>
static int failures=0;
static void check(bool ok,const char* message) { if(!ok){++failures;std::fprintf(stderr,"FAIL: %s\n",message);} }
static double stemLevel(int unit,float channel,float instrument=1) {
    auto* e=redbird_engine_create(48000,512);
    constexpr uint32_t channels[]{0x1007,0x2007,0x301b,0x401c};
    redbird_engine_set_parameter(e,channels[unit],channel);
    if(unit<2)redbird_engine_trigger_bass(e,unit,48,1,false,false);
    else {
        std::array<float,2048> sample{};sample.fill(.01f);
        redbird_engine_load_sample(e,unit==2?1000:1027,sample.data(),int(sample.size()),48000);
        redbird_engine_set_parameter(e,unit==2?0x3008:0x4005,instrument);
        redbird_engine_trigger_drum(e,unit,1,1,.5,1,.5,false,.5);
    }
    std::array<std::array<float,512>,13> l{},r{};
    std::array<float*,13> lp{},rp{};
    for(int b=0;b<13;++b){lp[b]=l[b].data();rp[b]=r[b].data();}
    redbird_engine_render_multibus(e,512,lp.data(),rp.data(),0);
    const int bus=unit<2?unit+1:unit==2?3:8;
    double energy=0;for(float x:l[bus])energy+=double(x)*x;
    redbird_engine_destroy(e);return std::sqrt(energy/512);
}
static void originalStepLandmarks() {
    for(int code:{0,63,100,127}) {
        const float a=1+code/32.f;
        for(bool accented:{false,true}) {
            const float base=accented?a:1;
            for(auto [unit,step,hit]:{std::tuple<int,int,float>{2,1,1},{3,1,.8f},{3,2,2},{3,3,.8f}})
                check(std::abs(redbird_control_drum_step_gain(unit,step,accented,code/127.f,false)-base*hit)<1e-6f,
                    "808/909 step and Accent original landmarks");
            check(std::abs(redbird_control_drum_step_gain(3,3,accented,code/127.f,true)-base*1.5f)<1e-6f,
                "Original 909 delayed flam gain");
        }
    }
    check(redbird_control_drum_step_gain(2,0,false,1,false)==0,"Rest remains silent");
    check(redbird_control_drum_step_gain(0,1,false,1,false)==0,"Invalid drum unit remains silent");
}
static void originalAccentHeadroom() {
    for (int unit : {2, 3}) {
        auto gain = [unit](float trigger_gain) {
            auto* engine = redbird_engine_create(44100, 64);
            std::array<float, 512> pcm{};
            pcm.fill(.01f);
            redbird_engine_load_sample(engine, unit == 2 ? 1000 : 1027, pcm.data(), pcm.size(), 44100);
            redbird_engine_set_parameter(engine, unit == 2 ? 0x3008 : 0x4005, 1);
            redbird_engine_trigger_drum(engine, unit, 1, trigger_gain, .5f, 1, 1, false, .5f);
            float groups[4]{};
            const float tap = engine->drums[unit - 2].render_sample_groups(groups);
            redbird_engine_destroy(engine);
            return tap;
        };
        const float normal = gain(1.0f);
        const float accented = gain(9.9375f);
        check(normal > 0 && std::abs(accented / normal - 9.9375f) < 1e-5f,
              "Original accented hits must preserve their gain in the rendered kick stem");
    }
}
static void originalGainLandmarks() {
    // Independent floats read from original initializer0x100046b0 table0x10054550.
    const std::array<std::pair<int,float>,11> landmarks{{{0,0},{1,.0046891141682863235f},
        {16,.008878547698259354f},{32,.01754189096391201f},{48,.03465859591960907f},
        {64,.06847710907459259f},{80,.13529443740844727f},{96,.2673095166683197f},
        {102,.3450760841369629f},{112,.5281397700309753f},{127,1}}};
    for(auto [code,expected]:landmarks)
        check(std::abs(redbird_control_mixer_gain(float(code)/127)-expected)<1e-7f,"Original logarithmic level landmark");
    for(int unit=0;unit<4;++unit) {
        const double full=stemLevel(unit,1),half=stemLevel(unit,64.f/127);
        check(full>0,"Stem fixture must be audible");
        check(std::abs(half/full-.06847710907459259)<1e-6,"303/808/909 channel faders must share ReBirth law");
    }
    for(int unit:{2,3})check(std::abs(stemLevel(unit,1,64.f/127)/stemLevel(unit,1)-.2539525079050158)<1e-6,
        "Original drum Level must retain its separate squared control law");
}
static void originalMaster() {
    auto* e=redbird_engine_create(48000,512);
    std::array<float,512> sample{};sample.fill(.001f);
    redbird_engine_load_sample(e,1000,sample.data(),512,48000);
    redbird_engine_set_parameter(e,0x301b,1);redbird_engine_set_parameter(e,0x3008,1);
    redbird_engine_set_parameter(e,0x5000,64.f/127);
    redbird_engine_trigger_drum(e,2,1,1,.5,1,.5,false,.5);
    std::array<float,512> master{},stem{},right{};
    std::array<float*,13> l{},r{};l[0]=master.data();l[3]=stem.data();r[0]=right.data();
    redbird_engine_render_multibus(e,512,l.data(),r.data(),0);
    for(int i:{64,128,256})check(std::abs(master[i]-redbird::fast_tanh(float(stem[i]*.9*2*.06847710907459259)))<1e-9,
        "Master gain must be twice the original level curve");
    redbird_engine_destroy(e);
}
static double delayTail(float send) {
    auto* e=redbird_engine_create(48000,512);
    std::array<float,512> sample{};sample.fill(.0001f);
    redbird_engine_load_sample(e,1000,sample.data(),512,48000);
    for(auto [id,value]:{std::pair<uint32_t,float>{0x301b,1},{0x3008,1},{0x5000,1},
        {0x5009,1},{0x500a,1},{0x500c,0},{0x301d,send}})redbird_engine_set_parameter(e,id,value);
    redbird_engine_trigger_drum(e,2,1,1,.5,1,.5,false,.5);
    std::array<float,512> l{},r{};double energy=0;
    for(int b=0;b<20;++b){redbird_engine_render(e,512,l.data(),r.data());if(b>=5)for(float x:l)energy+=double(x)*x;}
    redbird_engine_destroy(e);return std::sqrt(energy);
}
static void quantizedSilentPCFRoute() {
    auto* a=redbird_engine_create(48000,512);auto* b=redbird_engine_create(48000,512);
    std::array<float,512> l{},r{},other{},otherR{};
    for(auto* e:{a,b}) {
        for(auto [id,value]:{std::pair<uint32_t,float>{0x5002,1},{0x100c,1},{0x200c,1},{0x1007,.35f}})
            redbird_engine_set_parameter(e,id,value);
        redbird_engine_trigger_bass(e,0,48,1,false,false);
        for(int i=0;i<4;++i)redbird_engine_render(e,512,l.data(),r.data());
    }
    redbird_engine_set_parameter(a,0x2007,0);
    redbird_engine_set_parameter(b,0x2007,.001f); // both encode original Level zero
    redbird_engine_render(a,512,l.data(),r.data());redbird_engine_render(b,512,other.data(),otherR.data());
    check(l==other&&r==otherR,"Quantized-silent second PCF route must behave exactly like zero volume");
    redbird_engine_destroy(a);redbird_engine_destroy(b);
}
int main() {
    originalGainLandmarks();originalMaster();originalStepLandmarks();originalAccentHeadroom();quantizedSilentPCFRoute();
    const double tail=delayTail(1);check(tail>0,"Delay fixture must produce an effect tail");
    check(std::abs(delayTail(64.f/127)/tail-.06847710907459259)<1e-5,"Delay send must use original level law");
    std::printf("Native mix checks: %d failures\n",failures);return failures?1:0;
}
