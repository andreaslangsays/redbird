// KnightDrum — sound engine model (pure C++, no JUCE dependency)
//
// How it works (mirrors the real Linn hardware signal path):
//   1. "Virtual EPROMs": every voice is synthesised once at start-up at the *native* sample rate
//      of the machine/voice it models (LM-1 28 kHz, LinnDrum 35/28 kHz, Linn 9000 11-37 kHz per voice),
//      then encoded to 8-bit companded PCM (mu-law style, like the AM6070 companding DAC) and decoded
//      back — so the stored waveform carries the exact quantisation grit of the originals. No samples
//      of any existing machine are used.
//   2. Playback: each voice reads its ROM with a zero-order hold at clock = nativeRate * 2^(tune/12),
//      exactly like the voice cards (tuning = changing the sample clock, so pitch AND length change).
//   3. Analog stage (run oversampled): fixed per-voice reconstruction low-pass (2-pole), VCA
//      (dynamics / hi-hat decay envelope), per-voice level + pan, mix bus, output op-amp soft limit.
#pragma once
#include <cmath>
#include <cstdint>
#include <vector>
#include <array>
#include <algorithm>

namespace kd {

constexpr int kNumVoices = 16;
enum Voice { BASS = 0, SNARE, SIDESTICK, HIHAT, TOMHI, TOMMID, TOMLO, RIDE, CRASH, CABASA, TAMB,
             CONGAHI, CONGALO, COWBELL, CLAPS, CLICK };
enum Engine { E1980 = 0, E1982 = 1, E1984 = 2 };

static constexpr double kPi = 3.14159265358979323846;

// ------------------------------------------------------------------ small DSP helpers
struct Rng {
    uint32_t s;
    explicit Rng(uint32_t seed) : s(seed * 2654435761u + 12345u) {}
    float next() { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return (float)((s & 0xFFFFFF) / 8388607.5 - 1.0); }
};

struct Biquad {  // RBJ cookbook, direct form I
    double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0, x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    void set(int type, double f, double q, double fs) {   // 0 LP 1 HP 2 BP(peak gain 0dB)
        f = std::min(f, fs * 0.49);
        double w = 2 * kPi * f / fs, c = std::cos(w), s = std::sin(w), al = s / (2 * q), a0 = 1 + al;
        if (type == 0) { b0 = (1 - c) / 2; b1 = 1 - c; b2 = (1 - c) / 2; }
        else if (type == 1) { b0 = (1 + c) / 2; b1 = -(1 + c); b2 = (1 + c) / 2; }
        else { b0 = al; b1 = 0; b2 = -al; }
        a1 = -2 * c; a2 = 1 - al;
        b0 /= a0; b1 /= a0; b2 /= a0; a1 /= a0; a2 /= a0;
    }
    inline double p(double x) {
        double y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
        x2 = x1; x1 = x; y2 = y1; y1 = y; return y;
    }
    void reset() { x1 = x2 = y1 = y2 = 0; }
};

// 8-bit companded PCM (mu-law, mu = 255) — encode + decode = the AM6070-style quantisation
inline float compand8(float x) {
    const double mu = 255.0;
    x = std::max(-1.0f, std::min(1.0f, x));
    double y = (x < 0 ? -1 : 1) * std::log1p(mu * std::fabs(x)) / std::log1p(mu);
    int code = (int)std::lround(y * 127.0);                // 8-bit sign/magnitude code
    double yq = code / 127.0;
    return (float)((yq < 0 ? -1 : 1) * (std::pow(1 + mu, std::fabs(yq)) - 1) / mu);
}

// ------------------------------------------------------------------ ROM description
struct Rom {
    std::vector<float> data;   // decoded 8-bit companded samples
    double rate = 35000;       // native playback clock (Hz)
    double filterHz = 12000;   // fixed analog reconstruction filter on the voice card
};

// ------------------------------------------------------------------ voice synthesis ("burning the EPROMs")
class RomBuilder {
public:
    // flavour per engine: brightness, body, room
    static Rom build(int engine, int voice, int variant = 0, double rateOverride = 0) {
        Rom r;
        r.rate = rateOverride > 0 ? rateOverride : nativeRate(engine, voice);
        r.filterHz = filterFor(engine, r.rate);
        const double fs = r.rate;
        std::vector<double> x;
        Rng rng((uint32_t)(engine * 977 + voice * 131 + variant * 7919 + 1));
        auto len = [&](double sec) { x.assign((size_t)(sec * fs), 0.0); return x.size(); };
        const bool lm1 = engine == E1980, ld = engine == E1982, l9 = engine == E1984;

        switch (voice) {
        case BASS: {
            double f0 = lm1 ? 140 : ld ? 175 : 160, f1 = lm1 ? 56 : ld ? 52 : 47;
            double tp = lm1 ? 0.034 : 0.024, ta = lm1 ? 0.17 : ld ? 0.21 : 0.29;
            size_t n = len(lm1 ? 0.36 : ld ? 0.46 : 0.6);
            double ph = 0; Biquad hp; hp.set(1, 1800, 0.7, fs); Biquad lp; lp.set(0, lm1 ? 3500 : 6000, 0.7, fs);
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs, f = f1 + (f0 - f1) * std::exp(-t / tp);
                ph += 2 * kPi * f / fs;
                double body = std::sin(ph + 0.6 * std::exp(-t / 0.01)) * std::exp(-t / ta);
                body += 0.18 * std::sin(2 * ph) * std::exp(-t / (ta * 0.4));
                double click = lp.p(hp.p(rng.next())) * std::exp(-t / 0.0028) * (lm1 ? 0.9 : ld ? 1.4 : 1.1);
                double beater = std::sin(2 * kPi * 1100 * t) * std::exp(-t / 0.004) * 0.25;
                x[i] = std::tanh(1.6 * (body + click + beater));
            }
            if (l9) addRoom(x, fs, 0.06, 0.09, rng);
        } break;
        case SNARE: {
            size_t n = len(lm1 ? 0.33 : ld ? 0.4 : 0.62);
            double t1 = lm1 ? 175 : ld ? 190 : 182, t2 = lm1 ? 300 : ld ? 335 : 320;
            Biquad hpN; hpN.set(1, lm1 ? 900 : 1300, 0.7, fs);
            Biquad lpN; lpN.set(0, lm1 ? 5500 : ld ? 9500 : 8500, 0.7, fs);
            Biquad bpW; bpW.set(2, lm1 ? 3200 : 4200, 0.9, fs);
            double ph1 = 0, ph2 = 0;
            double dn = lm1 ? 0.15 : ld ? 0.17 : 0.2;
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs;
                ph1 += 2 * kPi * t1 * (1 + 0.25 * std::exp(-t / 0.008)) / fs;
                ph2 += 2 * kPi * t2 * (1 + 0.15 * std::exp(-t / 0.006)) / fs;
                double tone = (lm1 ? 1.0 : 0.8) * std::sin(ph1) * std::exp(-t / (lm1 ? 0.07 : 0.055))
                            + 0.55 * std::sin(ph2) * std::exp(-t / 0.04);
                double nz = rng.next();
                double wires = lpN.p(hpN.p(nz)) * std::exp(-t / dn);
                double sizzle = bpW.p(nz) * std::exp(-t / (dn * 1.4)) * (ld ? 0.9 : 0.6);
                double crack = nz * std::exp(-t / 0.0025) * 0.8;
                x[i] = std::tanh(1.3 * (tone * 0.9 + wires * 1.25 + sizzle + crack));
            }
            if (l9) addRoom(x, fs, 0.16, 0.18, rng);
            if (ld) addRoom(x, fs, 0.05, 0.07, rng);
        } break;
        case SIDESTICK: {
            if (lm1) {   // LM-1 has claves in this slot
                size_t n = len(0.09);
                for (size_t i = 0; i < n; ++i) {
                    double t = i / fs;
                    x[i] = std::sin(2 * kPi * 2480 * t) * std::exp(-t / 0.028) + 0.25 * std::sin(2 * kPi * 4960 * t) * std::exp(-t / 0.01)
                         + 0.3 * rng.next() * std::exp(-t / 0.0015);
                }
            } else {
                size_t n = len(l9 ? 0.16 : 0.11);
                Biquad hp; hp.set(1, 1500, 0.7, fs);
                for (size_t i = 0; i < n; ++i) {
                    double t = i / fs;
                    double knock = std::sin(2 * kPi * 1650 * t) * std::exp(-t / 0.018) + 0.8 * std::sin(2 * kPi * 620 * t) * std::exp(-t / 0.026)
                                 + 0.45 * std::sin(2 * kPi * 3900 * t) * std::exp(-t / 0.008) + 0.3 * std::sin(2 * kPi * 2270 * t) * std::exp(-t / 0.012);
                    double stick = hp.p(rng.next()) * std::exp(-t / 0.0018) * 1.2;
                    x[i] = std::tanh(1.5 * (knock + stick));
                }
                if (l9) addRoom(x, fs, 0.08, 0.12, rng);
            }
        } break;
        case HIHAT: {   // stored "open"; the VCA shapes closed/open on playback (LM-1 style)
            size_t n = len(lm1 ? 0.85 : ld ? 0.95 : 1.1);
            const double fr[6] = {205.3, 304.4, 369.6, 522.7, 540.0, 800.0};
            double mul = lm1 ? 1.62 : ld ? 1.74 : 1.8;
            double ph[6] = {0, 0, 0, 0, 0, 0};
            Biquad bp; bp.set(2, lm1 ? 7800 : 9200, 1.2, fs); Biquad hp; hp.set(1, 6200, 0.7, fs);
            Biquad hp2; hp2.set(1, 7000, 0.7, fs);
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs, m = 0;
                for (int k = 0; k < 6; ++k) { ph[k] += fr[k] * mul / fs; m += (std::fmod(ph[k], 1.0) < 0.5 ? 1 : -1); }
                double metal = hp.p(bp.p(m / 6.0));
                double nz = hp2.p(rng.next());
                double env = std::exp(-t / (lm1 ? 0.32 : 0.38)) * (1 - std::exp(-t / 0.0006));
                x[i] = (metal * (lm1 ? 1.1 : 1.6) + nz * (lm1 ? 0.75 : 0.55)) * env;
            }
        } break;
        case TOMHI: case TOMMID: case TOMLO: {
            int idx = voice - TOMHI;
            double f0;
            if (lm1) f0 = idx == 0 ? 205 : idx == 1 ? 158 : 118;      // LM-1 has two toms: MID is tom-2 retuned
            else if (ld) f0 = idx == 0 ? 225 : idx == 1 ? 165 : 115;
            else f0 = idx == 0 ? 240 : idx == 1 ? 178 : 126;          // Linn 9000 toms 1-3
            double dec = (lm1 ? 0.28 : ld ? 0.36 : 0.46) * (1 + 0.25 * idx);
            size_t n = len(dec * 2.0);
            double ph = 0, ph2 = 0; Biquad lp; lp.set(0, 2600, 0.7, fs);
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs, f = f0 * (1 + 0.32 * std::exp(-t / 0.045));
                ph += 2 * kPi * f / fs; ph2 += 2 * kPi * f * 1.58 / fs;
                double s = std::sin(ph) * std::exp(-t / dec) + 0.22 * std::sin(ph2) * std::exp(-t / (dec * 0.35));
                s += lp.p(rng.next()) * std::exp(-t / 0.010) * 0.4;
                x[i] = std::tanh(1.4 * s);
            }
            if (l9) addRoom(x, fs, 0.14, 0.2, rng);
        } break;
        case RIDE: {
            size_t n = len(lm1 ? 1.2 : ld ? 1.6 : 2.2);
            double base = variant ? 440 : 395;
            const double rat[12] = {1, 1.47, 1.98, 2.43, 2.79, 3.31, 3.86, 4.37, 5.12, 5.93, 6.72, 7.81};
            double ph[12] = {0}; Biquad hp; hp.set(1, 4800, 0.7, fs); Biquad bp; bp.set(2, 9500, 0.8, fs);
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs, s = 0;
                for (int k = 0; k < 12; ++k) {
                    ph[k] += 2 * kPi * base * rat[k] * (1 + 0.003 * k) / fs;
                    s += std::sin(ph[k]) * std::exp(-t / (2.4 / (1 + 0.35 * k))) / (1 + 0.25 * k);
                }
                double nz = rng.next(), shimmer = hp.p(nz) * std::exp(-t / 1.1) * 0.35 + bp.p(nz) * std::exp(-t / 0.5) * 0.4;
                double ping = rng.next() * std::exp(-t / 0.002);
                x[i] = (0.32 * s + shimmer + 0.3 * ping);
            }
        } break;
        case CRASH: {
            size_t n = len(lm1 ? 1.25 : ld ? 1.7 : 2.4);
            Biquad hp; hp.set(1, variant ? 2400 : 3000, 0.6, fs); Biquad bp1; bp1.set(2, variant ? 4800 : 5600, 1.4, fs);
            Biquad bp2; bp2.set(2, variant ? 8400 : 9700, 1.2, fs);
            const int K = 28; double ph[K], fr[K];
            Rng r2(variant ? 99 : 7);
            for (int k = 0; k < K; ++k) { ph[k] = 0; fr[k] = 380 + std::pow(std::fabs(r2.next()), 1.6) * 9000; }
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs, s = 0;
                for (int k = 0; k < K; ++k) { ph[k] += 2 * kPi * fr[k] / fs; s += std::sin(ph[k]); }
                double nz = rng.next();
                double body = hp.p(nz) * 0.9 + bp1.p(nz) * 1.3 + bp2.p(nz) * 1.1 + 0.04 * s;
                double env = (1 - std::exp(-t / 0.004)) * (0.65 * std::exp(-t / (variant ? 0.9 : 1.15)) + 0.35 * std::exp(-t / 0.18));
                x[i] = body * env;
            }
        } break;
        case CABASA: {
            size_t n = len(0.14);
            Biquad hp; hp.set(1, 6500, 0.7, fs); Biquad hp2; hp2.set(1, 5000, 0.7, fs);
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs, env = (1 - std::exp(-t / 0.009)) * std::exp(-t / (lm1 ? 0.045 : 0.06));
                double grain = (rng.next() > 0.6 ? 1.0 : 0.25);
                x[i] = hp.p(hp2.p(rng.next() * grain)) * env;
            }
        } break;
        case TAMB: {
            size_t n = len(l9 ? 0.45 : 0.36);
            Biquad bp; bp.set(2, 8200, 2.0, fs); Biquad bp2; bp2.set(2, 6100, 3.0, fs); Biquad hp; hp.set(1, 4500, 0.7, fs);
            const double hits[3] = {0.0, 0.011, 0.024};
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs, env = 0;
                for (double h : hits) if (t >= h) env += std::exp(-(t - h) / 0.12) * (h == 0 ? 1.0 : 0.55);
                double nz = rng.next();
                x[i] = (bp.p(nz) * 2.2 + bp2.p(nz) * 1.4 + hp.p(nz) * 0.4) * env;
            }
        } break;
        case CONGAHI: case CONGALO: {
            double f0 = voice == CONGAHI ? (lm1 ? 340 : 355) : (lm1 ? 225 : 238);
            double dec = voice == CONGAHI ? 0.17 : 0.24;
            size_t n = len(dec * 2.2);
            double ph = 0; Biquad bp; bp.set(2, 1600, 1.5, fs);
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs, f = f0 * (1 + 0.12 * std::exp(-t / 0.02));
                ph += 2 * kPi * f / fs;
                double s = std::sin(ph) * std::exp(-t / dec) + 0.25 * std::sin(1.62 * ph) * std::exp(-t / (dec * 0.3));
                s += bp.p(rng.next()) * std::exp(-t / 0.006) * 1.6;
                x[i] = std::tanh(1.3 * s);
            }
        } break;
        case COWBELL: {
            size_t n = len(0.32);
            double ph1 = 0, ph2 = 0; Biquad bp; bp.set(2, 900, 1.3, fs); Biquad hp; hp.set(1, 400, 0.7, fs);
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs;
                ph1 += 2 * kPi * (lm1 ? 548 : 562) / fs; ph2 += 2 * kPi * (lm1 ? 822 : 845) / fs;
                double s = std::tanh(2.5 * std::sin(ph1)) * 0.6 + std::tanh(2.5 * std::sin(ph2)) * 0.6;
                double env = 0.7 * std::exp(-t / 0.018) + 0.45 * std::exp(-t / 0.14);
                x[i] = hp.p(bp.p(s)) * env * 3.0 + rng.next() * std::exp(-t / 0.002) * 0.3;
            }
        } break;
        case CLAPS: {
            size_t n = len(l9 ? 0.5 : 0.36);
            Biquad bp; bp.set(2, lm1 ? 1050 : 1150, 1.4, fs); Biquad hp; hp.set(1, 620, 0.7, fs);
            Biquad bp2; bp2.set(2, 2400, 1.0, fs);
            const double hits[4] = {0.0, 0.0095, 0.0185, 0.029};
            for (size_t i = 0; i < n; ++i) {
                double t = i / fs, env = 0;
                for (int h = 0; h < 4; ++h) if (t >= hits[h]) env += std::exp(-(t - hits[h]) / 0.0055) * (h == 3 ? 1.0 : 0.8);
                env += (t > 0.029 ? std::exp(-(t - 0.029) / (l9 ? 0.17 : 0.11)) * 0.55 : 0.0);
                double nz = rng.next();
                x[i] = (bp.p(hp.p(nz)) * 2.6 + bp2.p(nz) * 0.9) * env;
            }
            if (l9) addRoom(x, fs, 0.12, 0.2, rng);
        } break;
        case CLICK: default: {
            size_t n = len(0.03);
            for (size_t i = 0; i < n; ++i) { double t = i / fs; x[i] = (i < 2 ? 1.0 : 0.0) + std::sin(2 * kPi * 2000 * t) * std::exp(-t / 0.004) * 0.6; }
        } break;
        }
        burn(r, x, fs);
        return r;
    }

    // normalise, then 8-bit compand ("burn" the EPROM)
    static void burn(Rom& r, const std::vector<double>& x, double fs) {
        double pk = 1e-9; for (double v : x) pk = std::max(pk, std::fabs(v));
        r.data.resize(x.size());
        for (size_t i = 0; i < x.size(); ++i) r.data[i] = compand8((float)(x[i] / pk * 0.97));
        // short fade on the last 2 ms (the end of an EPROM is abrupt on the originals; keep a hint of that)
        size_t f = std::min<size_t>(r.data.size(), (size_t)(fs * 0.002));
        for (size_t i = 0; i < f; ++i) r.data[r.data.size() - 1 - i] *= (float)i / f;
    }

    static double nativeRate(int e, int v) {
        if (e == E1980) return 28000.0;                                   // LM-1: 28 kHz
        if (e == E1982) return (v == RIDE || v == CRASH) ? 28000.0 : 35000.0;  // LinnDrum: 35 kHz (long cymbals 28k)
        switch (v) {                                                      // Linn 9000: 11-37 kHz per voice
            case BASS: return 18000; case SNARE: return 30000; case SIDESTICK: return 30000;
            case HIHAT: return 37000; case TOMHI: case TOMMID: case TOMLO: return 22000;
            case RIDE: case CRASH: return 30000; case CABASA: case TAMB: return 37000;
            case CONGAHI: case CONGALO: return 22000; case COWBELL: return 30000; case CLAPS: return 30000;
            default: return 37000;
        }
    }
    static double filterFor(int e, double rate) {
        if (e == E1980) return std::min(10500.0, rate * 0.37);   // darker LM-1 voice cards
        return std::min(14500.0, rate * 0.40);
    }

    // tiny diffuse room (Linn 9000 sounds were recorded with more ambience)
    static void addRoom(std::vector<double>& x, double fs, double mix, double decay, Rng& rng) {
        const int taps = 6; double d[taps] = {0.0071, 0.0113, 0.0167, 0.0229, 0.0311, 0.0397};
        std::vector<double> y(x);
        for (int k = 0; k < taps; ++k) {
            size_t off = (size_t)(d[k] * fs);
            double g = mix * std::exp(-d[k] / decay) * (0.8 + 0.2 * rng.next());
            for (size_t i = off; i < x.size(); ++i) y[i] += g * x[i - off] * ((k & 1) ? -1 : 1);
        }
        x.swap(y);
    }
};

// ------------------------------------------------------------------ one playing voice (runs at the oversampled rate)
struct VoicePlayer {
    const Rom* rom = nullptr;
    double pos = 0, inc = 0;      // ROM read position (ZOH)
    bool active = false;
    float gain = 0, env = 1, envMul = 1;    // VCA
    float chokeMul = 1.0f;
    double lp1 = 0, lp2 = 0;               // reconstruction filter state (2-pole, cascaded TPT 1-pole pair + resonance)
    double fc = 0.2;
    Biquad recon;
    void trigger(const Rom* r, double osRate, double tuneSemis, float g, float decayMul) {
        rom = r; pos = 0; active = true; gain = g; env = 1; envMul = decayMul; chokeMul = 1.0f;
        inc = r->rate * std::pow(2.0, tuneSemis / 12.0) / osRate;
        recon.set(0, r->filterHz, 0.62, osRate);
    }
    void choke(double osRate) { chokeMul = (float)std::exp(-1.0 / (0.004 * osRate)); }
    inline float tick() {
        if (!active) return 0.0f;
        size_t i = (size_t)pos;
        if (i >= rom->data.size()) { active = false; return (float)recon.p(0.0); }
        double s = rom->data[i] * gain * env;          // zero-order hold: DAC output steps
        env *= envMul * chokeMul;
        pos += inc;
        if (env < 1e-4f) active = false;
        return (float)recon.p(s);
    }
};

}  // namespace kd
