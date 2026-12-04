// KnightDrum — kit-chip voice engine. Every kit chip is its own sound design, written as a short spec string
// ("aF=238 aEnd=180 aDec=.06 nLvl=.8 ..."), so each one is built from different parts: pitched oscillators with pitch
// sweeps and FM, modal (struck-object) partials, filtered noise with bursts / swells / filter sweeps, a 6-square metal
// bank (analog-machine cymbals and hats), a plucked string, ring modulation, then drive, room, gate and fidelity.
#pragma once
#include "DrumModel.h"
#include <cstdlib>
#include <map>
#include <string>
#include <sstream>

namespace kd {

struct VoiceSpec {
    std::map<std::string, double> v;
    double operator() (const char* k, double def = 0.0) const { auto it = v.find (k); return it == v.end() ? def : it->second; }
    static VoiceSpec parse (const std::string& s)
    {
        VoiceSpec r; std::istringstream is (s); std::string tok;
        while (is >> tok) { auto e = tok.find ('='); if (e != std::string::npos) r.v[tok.substr (0, e)] = std::strtod (tok.substr (e + 1).c_str(), nullptr); }
        return r;
    }
};

class KitVoice {
public:
    static void render (const VoiceSpec& p, std::vector<double>& x, double fs, Rng& rng)
    {
        const double len = p ("len", 0.5);
        const size_t n = (size_t) (len * fs);
        x.assign (n, 0.0);
        auto T = [&] (size_t i) { return (double) i / fs; };
        auto wave = [] (double ph, int w) {
            const double c = ph / (2 * kPi); const double f = c - std::floor (c);
            switch (w) { case 1: return 4 * std::fabs (f - 0.5) - 1; case 2: return f < 0.5 ? 1.0 : -1.0; case 3: return 2 * f - 1; default: return std::sin (ph); }
        };
        // ---- two oscillators (A has FM)
        for (int o = 0; o < 2; ++o)
        {
            const char* P = o == 0 ? "a" : "b";
            auto k = [&] (const char* s) { return std::string (P) + s; };
            const double lvl = p (k ("Lvl").c_str(), o == 0 && p ("aF") > 0 ? 1.0 : 0.0);
            const double f0 = p (k ("F").c_str());
            if (f0 <= 0 || lvl == 0) continue;
            const double fe = p (k ("End").c_str(), f0), sw = p (k ("Sweep").c_str(), 0.0);
            const double dec = p (k ("Dec").c_str(), 0.2), sus = p (k ("Sus").c_str()), dec2 = p (k ("Dec2").c_str(), 0.3);
            const double atk = p (k ("Atk").c_str(), 0.0005);
            const int w = (int) p (k ("Wave").c_str());
            const double fm = o == 0 ? p ("aFm") : 0.0, fmr = p ("aFmR", 2.0), fmDec = p ("aFmDec", 0.04);
            const double rm = o == 0 ? p ("rmLvl") : 0.0, rmF = p ("rmF", 1000);
            double ph = 0;
            for (size_t i = 0; i < n; ++i)
            {
                const double t = T (i);
                const double f = sw > 0 ? fe + (f0 - fe) * std::exp (-t / sw) : f0;
                ph += 2 * kPi * f / fs;
                double s = wave (ph + fm * std::exp (-t / fmDec) * std::sin (ph * fmr), w);
                if (rm > 0) s = s * (1 - rm) + s * std::sin (2 * kPi * rmF * t) * rm;
                const double env = std::min (1.0, t / atk) * (std::exp (-t / dec) + sus * std::exp (-t / dec2));
                x[i] += lvl * s * env;
            }
        }
        // ---- modal partials (struck objects: rims, bells, woodblocks, pipes, ride pings)
        for (int m = 1; m <= 4; ++m)
        {
            const std::string fk = "mF" + std::to_string (m);
            const double f = p (fk.c_str());
            if (f <= 0) continue;
            const double d = p (("mD" + std::to_string (m)).c_str(), 0.1), l = p (("mL" + std::to_string (m)).c_str(), 1.0 / m);
            for (size_t i = 0; i < n; ++i) { const double t = T (i); x[i] += l * std::sin (2 * kPi * f * t) * std::exp (-t / d) * std::min (1.0, t / 0.0004); }
        }
        // ---- noise: filtered, with exp / burst (claps) / shake (shakers) envelopes and optional filter sweep
        if (p ("nLvl") > 0)
        {
            const int typ = (int) p ("nType", 1);
            const double nf = p ("nF", 5000), nq = p ("nQ", 0.7), nsw = p ("nSweep"), nswT = p ("nSweepT", 0.03);
            const double dec = p ("nDec", 0.15), atk = p ("nAtk", 0.0005), lvl = p ("nLvl");
            const int bursts = (int) p ("nBursts"); const double sp = p ("nSpace", 0.01), bd = p ("nBurstDec", 0.005);
            const double tail = p ("nTail"), tailDec = p ("nTailDec", 0.15);
            const bool shake = p ("nShape") > 0.5; const double s2t = p ("nS2T"), s2l = p ("nS2L", 0.7);
            Biquad f1, f2; f1.set (typ, nf, nq, fs); const double nf2 = p ("nF2"); if (nf2 > 0) f2.set (0, nf2, 0.7, fs);
            for (size_t i = 0; i < n; ++i)
            {
                const double t = T (i);
                if (nsw != 0 && (i & 31) == 0) f1.set (typ, std::clamp (nf * (1 + nsw * std::exp (-t / nswT)), 30.0, fs * 0.45), nq, fs);
                double env;
                if (bursts > 0)
                {
                    env = 0; for (int b = 0; b < bursts; ++b) { const double tb = t - b * sp; if (tb >= 0) env += std::exp (-tb / bd) * (b == bursts - 1 ? 1.0 : 0.85); }
                    const double tl = t - (bursts - 1) * sp; if (tail > 0 && tl > 0) env += tail * std::exp (-tl / tailDec);
                }
                else if (shake)
                {
                    env = std::exp (-std::pow ((t - atk) / dec, 2));
                    if (s2t > 0) env += s2l * std::exp (-std::pow ((t - s2t) / dec, 2));
                }
                else env = std::min (1.0, t / atk) * std::exp (-t / dec);
                double s = f1.p (rng.next());
                if (nf2 > 0) s = f2.p (s);
                x[i] += lvl * s * env * (typ == 2 ? 1.0 + nq * 0.6 : 1.0);
            }
        }
        // ---- 6-square metal bank (analog hats / cymbals / cowbell-ish clank)
        if (p ("mt") > 0)
        {
            const double fr[6] = { 205.3, 304.4, 369.6, 522.7, 540.0, 800.0 }; double ph[6] = {};
            const double mul = p ("mtMul", 1.0), dec = p ("mtDec", 0.3), lvl = p ("mt");
            Biquad bp, hp; bp.set (2, p ("mtF", 8000), p ("mtQ", 1.0), fs); hp.set (1, p ("mtHP", 6000), 0.7, fs);
            const double mdec2 = p ("mtDec2"), msus = p ("mtSus");
            for (size_t i = 0; i < n; ++i)
            {
                const double t = T (i); double s = 0;
                for (int q = 0; q < 6; ++q) { ph[q] += fr[q] * mul / fs; s += (std::fmod (ph[q], 1.0) < 0.5 ? 1 : -1); }
                const double env = (std::exp (-t / dec) + msus * std::exp (-t / std::max (0.01, mdec2))) * std::min (1.0, t / 0.0005);
                x[i] += lvl * hp.p (bp.p (s / 6.0)) * 2.2 * env;
            }
        }
        // ---- click (beater / stick transient)
        if (p ("cLvl") > 0)
        {
            Biquad bp; bp.set (2, p ("cF", 3000), 0.9, fs);
            const double cd = p ("cDec", 0.0015), l = p ("cLvl");
            for (size_t i = 0; i < n && i < (size_t) (fs * 0.03); ++i) x[i] += l * bp.p (rng.next()) * 3.0 * std::exp (-T (i) / cd);
        }
        // ---- plucked string (Karplus-Strong)
        if (p ("ksF") > 0)
        {
            const double f0 = p ("ksF"), kd = p ("ksDec", 0.4), l = p ("ksLvl", 1.0);
            const int N = std::max (2, (int) std::lround (fs / f0));
            const double g = std::exp (-1.0 / (f0 * kd));
            std::vector<double> buf ((size_t) N); for (auto& b : buf) b = rng.next();
            size_t k = 0;
            for (size_t i = 0; i < n; ++i) { const double cur = buf[k]; buf[k] = 0.5 * (cur + buf[(k + 1) % N]) * g; k = (k + 1) % N; x[i] += l * cur; }
        }
        // ---- post
        double pk = 1e-9; for (double v : x) pk = std::max (pk, std::fabs (v));
        for (auto& v : x) v /= pk;
        if (p ("drive") > 0) { const double d = p ("drive"); for (auto& v : x) v = std::tanh (d * v) / std::tanh (d); }
        if (p ("lp") > 0) { Biquad f; f.set (0, p ("lp"), 0.7, fs); for (auto& v : x) v = f.p (v); }
        if (p ("hp") > 0) { Biquad f; f.set (1, p ("hp"), 0.7, fs); for (auto& v : x) v = f.p (v); }
        if (p ("bp") > 0) { Biquad f; f.set (2, p ("bp"), p ("bpQ", 1.0), fs); for (auto& v : x) v = f.p (v); }
        if (p ("room") > 0) RomBuilder::addRoom (x, fs, p ("room"), p ("roomDec", 0.25), rng);
        if (p ("gate") > 0)
            for (size_t i = 0; i < x.size(); ++i) { const double t = T (i), g = p ("gate"); if (t > g) x[i] *= std::max (0.0, 1 - (t - g) / 0.012); }
        // fade the very end so nothing clicks
        const size_t fl = std::min (x.size(), (size_t) (fs * 0.01));
        for (size_t i = 0; i < fl; ++i) x[x.size() - 1 - i] *= (double) i / fl;
    }
};

}  // namespace kd
