// KnightDrum — sound PROM library (pure C++, no JUCE dependency)
//
// On the LinnDrum every voice lives on its own 2732 (4K x 8) EPROM(s) in sockets on the voice board:
// bass, snare, sidestick, cabasa, tambourine, cowbell and claps on one chip each, toms and congas on two,
// the hi-hat on four and ride / crash on eight. Pull a chip, push another in, and the same pattern plays
// with the new sound — through that socket's own clock (tuning) and reconstruction filter.
// Linn sold an "Alternate Sounds" library of such chips (ordered from a demo tape).
//
// KnightDrum models that: every slot holds one "chip". STOCK chips are the factory voices of the three
// machines (LM-1 / LinnDrum / Linn 9000, as modelled by the KnightDrum engine). RECREATION chips are newly
// made sounds in the spirit of the alternate library — they are not copies of any original chip data.
// A chip is "burned" for the socket it goes into: synthesised at that socket's native sample clock,
// 8-bit companded, and played through that socket's filter, tuning and VCA.
// KIT chips (10 classic-machine and 10 genre kits, one chip per socket) are a different format on purpose:
// linear PCM at each kit's own rate/resolution (e.g. full-band 808, 12-bit SP-1200 grit) with their own synthesis
// (analog-style oscillators, FM, ring modulation, extra drum modes), so they don't sound like the Linn's own chips.
#pragma once
#include "DrumModel.h"
#include "KitVoice.h"
#include <array>
#include <string>
#include "KitSpecs.h"

namespace kd {

constexpr int kNumSlots = 15;   // every voice except the metronome click

inline const char* slotName (int v)
{
    static const char* n[kNumSlots] = { "BASS", "SNARE", "SIDESTICK", "HIHAT", "TOM HI", "TOM MID", "TOM LO", "RIDE", "CRASH",
                                        "CABASA", "TAMB", "CONGA HI", "CONGA LO", "COWBELL", "CLAPS" };
    return v >= 0 && v < kNumSlots ? n[v] : "";
}
// chips per sound on the LinnDrum voice board (4K x 8 each)
inline int chipsPerSlot (int v)
{
    switch (v) { case HIHAT: return 4; case RIDE: case CRASH: return 8;
                 case TOMHI: case TOMMID: case TOMLO: case CONGAHI: case CONGALO: return 2; default: return 1; }
}

enum Recipe {
    R_NONE = -1,
    R_KICK808, R_KICKDMX, R_KICKROCK, R_KICKTIGHT,
    R_SNSIMMONS, R_SNJAZZ, R_SNGATED, R_SNPICCOLO,
    R_RIMSHOT, R_WOODBLOCK,
    R_HHJAZZ, R_HHNOISE,
    R_TOMELEC, R_TIMPANI, R_FUNKBASS, R_CONCERTTOM,
    R_TIMBALE, R_TEMPLE, R_BONGO,
    R_RIDEBELL, R_JAZZRIDE,
    R_CHINA, R_SPLASH,
    R_SHAKER, R_DANCESTICKS,
    R_TRIANGLE, R_JINGLE,
    R_AGOGO, R_BELL, R_WATERDRIP,
    R_SNAP, R_DOORSLAM, R_BIGCLAP
};

struct ChipDef {
    std::string id;          // stable id saved in presets / projects
    std::string name;        // printed on the chip
    std::string line2;       // "STOCK 1982" / "RECREATION"
    bool recreation = false;
    uint32_t fits = 0;       // bitmask of slots this chip can go in
    int srcEngine = -1, srcVoice = -1, variant = 0;   // stock chips: which modelled voice
    int recipe = R_NONE;                              // recreations
    int kit = -1;                                     // kit-set chips: which kit
};

inline uint32_t bit (int v) { return 1u << v; }

// ------------------------------------------------------------------ kit sets (one click fills all 15 sockets)
struct KitStyle {
    double kF0 = 150, kF1 = 55, kPT = 0.025, kDec = 0.3, kClick = 0.6, kDrive = 1.5;              // bass
    double sT1 = 190, sT2 = 330, sTDec = 0.05, sNDec = 0.17, sNHP = 1200, sNLP = 10000, sNMix = 1.0, sLen = 0.4, sSweep = 0.25, sGate = 0;  // snare
    double rF = 1700, rDec = 0.015;                                                                // sidestick
    double hMetal = 0.5, hHP = 7500, hDec = 0.4, hMul = 1.6;                                       // hihat (stored open)
    double tF = 200, tRatio = 1.3, tSweep = 0.25, tDec = 0.35, tNoise = 0.15;                      // toms
    double rdBase = 420, rdDec = 1.6, crHP = 3200, crDec = 1.3;                                    // cymbals
    double cgF = 350, cgDec = 0.15, cbF1 = 560, cbF2 = 840, cbDec = 0.16, clTail = 0.14, clBP = 1100;  // percussion
    int bits = 0, cymBits = 0; double srDiv = 1, room = 0, roomDec = 0.2, sat = 1.0, vinyl = 0;    // character
    double chipRate = 48000;     // kit chips keep their own format: linear PCM at this rate (not the Linn 8-bit companded chip)
    double fm = 0, ring = 0, ringF = 1250, modal = 0;                                              // FM bodies, ring-mod metal, extra drum modes
};
struct KitDef { std::string id, name, tag, line2; bool genre; KitStyle st; };

inline const std::vector<KitDef>& kitLibrary()
{
    static const std::vector<KitDef> K = [] {
        std::vector<KitDef> v;
        auto add = [&] (const char* id, const char* name, const char* tag, bool genre, KitStyle k) {
            v.push_back ({ id, name, tag, genre ? "GENRE KIT" : "CLASSIC KIT", genre, k }); };
        KitStyle k;
        // ---- classic machines (recreations, made from scratch)
        k = {}; k.kF0=120; k.kF1=49; k.kPT=0.04; k.kDec=0.55; k.kClick=0.15; k.kDrive=1.0;
        k.sT1=180; k.sT2=330; k.sTDec=0.07; k.sNDec=0.12; k.sNHP=1800; k.sNLP=9000; k.sNMix=0.7; k.sLen=0.35; k.sSweep=0.1;
        k.rF=1650; k.rDec=0.012; k.hMetal=1; k.hHP=7000; k.hDec=0.5; k.hMul=1.0; k.tF=165; k.tSweep=0.08; k.tNoise=0.05;
        k.rdBase=420; k.rdDec=1.4; k.crHP=4000; k.crDec=1.0; k.cgF=370; k.cgDec=0.14; k.cbF1=540; k.cbF2=800; k.cbDec=0.2; k.clTail=0.12;
        k.chipRate=48000;
        add ("K808", "808-STYLE KIT", "808-STYLE", false, k);
        k = {}; k.kF0=260; k.kF1=55; k.kPT=0.018; k.kDec=0.32; k.kClick=0.9; k.kDrive=1.6;
        k.sT1=190; k.sT2=340; k.sTDec=0.05; k.sNDec=0.2; k.sNHP=1500; k.sNLP=12000; k.sNMix=1.1; k.rF=1900; k.rDec=0.01;
        k.hMetal=0.5; k.hHP=8000; k.hDec=0.35; k.tF=200; k.tRatio=1.28; k.tDec=0.3; k.rdBase=480; k.rdDec=2.0; k.crHP=3500; k.crDec=1.4;
        k.cgF=330; k.cbF2=845; k.cbDec=0.18; k.clTail=0.16; k.clBP=1200; k.cymBits=6;
        k.chipRate=48000; k.modal=0.15;
        add ("K909", "909-STYLE KIT", "909-STYLE", false, k);
        k = {}; k.kF0=150; k.kF1=58; k.kPT=0.02; k.kDec=0.25; k.kClick=0.5; k.kDrive=1.2; k.sT1=200; k.sT2=360; k.sNDec=0.15; k.sNHP=1300; k.sLen=0.3;
        k.rF=1800; k.rDec=0.012; k.hMetal=0.3; k.hDec=0.3; k.hMul=1.7; k.tF=210; k.tSweep=0.15; k.tDec=0.25; k.tNoise=0.1;
        k.rdBase=460; k.crDec=1.2; k.cbF1=580; k.cbF2=870; k.cbDec=0.15; k.clBP=1150;
        k.chipRate=40000;
        add ("K707", "707-STYLE KIT", "707-STYLE", false, k);
        k = {}; k.kF0=90; k.kF1=55; k.kPT=0.02; k.kDec=0.18; k.kClick=0.1; k.kDrive=1.0; k.sT1=240; k.sT2=400; k.sTDec=0.03; k.sNDec=0.09; k.sNHP=2500; k.sNMix=1.3; k.sLen=0.22;
        k.rF=1700; k.rDec=0.01; k.hMetal=1; k.hHP=8500; k.hDec=0.25; k.hMul=1.25; k.tF=230; k.tRatio=1.35; k.tSweep=0.05; k.tDec=0.2; k.tNoise=0.02;
        k.rdBase=500; k.rdDec=1.0; k.crHP=5000; k.crDec=0.8; k.cgF=400; k.cgDec=0.1; k.cbF1=600; k.cbF2=900; k.cbDec=0.12; k.clTail=0.08; k.clBP=1300;
        k.chipRate=48000;
        add ("K606", "606-STYLE KIT", "606-STYLE", false, k);
        k = {}; k.kF0=75; k.kF1=60; k.kPT=0.01; k.kDec=0.16; k.kClick=0.05; k.kDrive=0.9; k.sT1=260; k.sT2=450; k.sTDec=0.03; k.sNDec=0.08; k.sNLP=6000; k.sNMix=0.6; k.sLen=0.2; k.sSweep=0;
        k.rF=2300; k.rDec=0.02; k.hMetal=0.2; k.hHP=6000; k.hDec=0.2; k.hMul=1.3; k.tF=180; k.tRatio=1.25; k.tSweep=0.02; k.tDec=0.2; k.tNoise=0;
        k.rdBase=600; k.rdDec=0.8; k.crHP=6000; k.crDec=0.6; k.cgF=300; k.cgDec=0.12; k.cbF1=800; k.cbF2=1200; k.cbDec=0.1; k.clTail=0.06; k.clBP=1500; k.sat=0.8;
        k.chipRate=44100; k.ring=0.15; k.ringF=1900;
        add ("KCR78", "CR-78-STYLE KIT", "CR-78-STYLE", false, k);
        k = {}; k.kF0=168; k.kF1=58; k.kPT=0.018; k.kDec=0.17; k.kClick=1.4; k.kDrive=2.2; k.sT1=195; k.sT2=330; k.sTDec=0.06; k.sNHP=1100; k.sNMix=1.2;
        k.rDec=0.018; k.hMetal=0.4; k.hHP=7000; k.hDec=0.5; k.hMul=1.7; k.tRatio=1.32; k.tSweep=0.3; k.tDec=0.38; k.tNoise=0.2;
        k.rdBase=400; k.rdDec=1.8; k.crHP=3000; k.crDec=1.4; k.cgF=360; k.cbF2=840; k.clTail=0.13; k.room=0.06; k.roomDec=0.1;
        k.chipRate=25000; k.bits=8; k.modal=0.3;
        add ("KDMX", "DMX-STYLE KIT", "DMX-STYLE", false, k);
        k = {}; k.kF0=160; k.kF1=50; k.kPT=0.06; k.kDec=0.3; k.kClick=0.6; k.kDrive=1.4; k.sT1=300; k.sT2=0; k.sTDec=0.12; k.sNDec=0.18; k.sNHP=1500; k.sNLP=5000; k.sNMix=1.5; k.sLen=0.35; k.sSweep=1.0;
        k.hMetal=0; k.hHP=6000; k.hDec=0.3; k.tF=320; k.tSweep=1.2; k.tDec=0.4; k.tNoise=0.2; k.rdBase=380; k.rdDec=1.2; k.crHP=3000; k.crDec=1.0;
        k.cgF=450; k.cgDec=0.2; k.cbF1=700; k.cbF2=1050; k.cbDec=0.2; k.clTail=0.1; k.clBP=1300; k.room=0.1; k.roomDec=0.2;
        k.chipRate=48000; k.fm=0.7;
        add ("KSDS", "SIMMONS-STYLE KIT", "SIMMONS-STYLE", false, k);
        k = {}; k.kF0=120; k.kF1=55; k.kPT=0.025; k.kDec=0.22; k.kClick=0.8; k.kDrive=1.5; k.sT1=185; k.sT2=320; k.sTDec=0.06; k.sNDec=0.2; k.sNHP=1000; k.sNLP=7000;
        k.rF=1600; k.rDec=0.02; k.hDec=0.45; k.tF=190; k.rdBase=380; k.rdDec=1.5; k.crHP=2800; k.crDec=1.2; k.cgF=340; k.cgDec=0.16; k.cbF1=550; k.cbF2=820; k.cbDec=0.15; k.clTail=0.15; k.clBP=1000;
        k.srDiv=1.4; k.sat=1.3;
        k.chipRate=27500; k.bits=8; k.modal=0.3;
        add ("KEMU", "DRUMULATOR-STYLE KIT", "DRUMULATOR-ST", false, k);
        k = {}; k.kF0=110; k.kF1=50; k.kPT=0.03; k.kDec=0.35; k.kClick=0.7; k.kDrive=2.0; k.sT1=200; k.sT2=340; k.sNDec=0.22; k.sNHP=900; k.sNLP=8000; k.sNMix=1.1; k.sLen=0.45;
        k.rDec=0.02; k.hMetal=0.4; k.hHP=6500; k.tF=180; k.tSweep=0.2; k.tDec=0.4; k.rdBase=400; k.crHP=3000; k.cgF=330; k.cgDec=0.16; k.cbF1=540; k.cbF2=810; k.clTail=0.2; k.clBP=1000;
        k.bits=10; k.srDiv=1.3; k.sat=1.6; k.room=0.12; k.roomDec=0.2;
        k.chipRate=26040; k.modal=0.5;
        add ("KSP12", "SP-1200-STYLE KIT", "SP-1200-STYLE", false, k);
        k = {}; k.kF0=100; k.kF1=48; k.kPT=0.035; k.kDec=0.4; k.kClick=0.5; k.kDrive=1.8; k.sT1=190; k.sT2=320; k.sTDec=0.06; k.sNDec=0.25; k.sNHP=800; k.sNLP=9000; k.sLen=0.45;
        k.rF=1600; k.rDec=0.02; k.hMetal=0.35; k.hHP=7000; k.hDec=0.45; k.tF=170; k.tSweep=0.2; k.tDec=0.45; k.tNoise=0.1; k.rdBase=380; k.rdDec=1.8; k.crHP=3000; k.crDec=1.4;
        k.cgF=320; k.cgDec=0.16; k.cbF1=540; k.cbF2=810; k.cbDec=0.15; k.clTail=0.22; k.clBP=1050; k.bits=12; k.sat=1.3; k.room=0.15; k.roomDec=0.22;
        k.chipRate=40000; k.modal=0.5;
        add ("KMPC", "MPC60-STYLE KIT", "MPC60-STYLE", false, k);
        // ---- genres
        k = {}; k.kF0=90; k.kF1=52; k.kPT=0.03; k.kDec=0.3; k.kClick=0.2; k.kDrive=1.6; k.sT1=180; k.sT2=300; k.sTDec=0.06; k.sNDec=0.22; k.sNHP=600; k.sNLP=4500; k.sNMix=0.9;
        k.rF=1400; k.rDec=0.02; k.hMetal=0.2; k.hHP=5000; k.hDec=0.3; k.hMul=1.4; k.tF=160; k.tSweep=0.1; k.tNoise=0.05; k.rdBase=360; k.rdDec=1.3; k.crHP=2500; k.crDec=1.0;
        k.cgF=300; k.cbF1=520; k.cbF2=780; k.clTail=0.2; k.clBP=900; k.bits=7; k.srDiv=2.0; k.sat=1.4; k.room=0.12; k.roomDec=0.25; k.vinyl=0.03;
        k.chipRate=22050; k.modal=0.4;
        add ("GLOFI", "LO-FI KIT", "LO-FI", true, k);
        k = {}; k.kF0=200; k.kF1=52; k.kPT=0.022; k.kDec=0.35; k.kClick=0.7; k.kDrive=1.8; k.sT1=200; k.sT2=350; k.sTDec=0.04; k.sNDec=0.18; k.sNHP=1600; k.sNLP=12000; k.sNMix=1.1; k.sLen=0.35;
        k.rF=1800; k.rDec=0.012; k.hHP=8500; k.hDec=0.3; k.hMul=1.65; k.tF=190; k.tSweep=0.2; k.tDec=0.3; k.tNoise=0.1; k.rdBase=480; k.rdDec=2.0; k.crHP=3500; k.crDec=1.5;
        k.cgF=340; k.cbF2=845; k.cbDec=0.18; k.clTail=0.2; k.clBP=1150; k.cymBits=6; k.room=0.08; k.roomDec=0.2;
        k.chipRate=48000; k.modal=0.15;
        add ("GHOUSE", "HOUSE KIT", "HOUSE", true, k);
        k = {}; k.kF0=100; k.kF1=50; k.kPT=0.03; k.kDec=0.32; k.kClick=0.9; k.kDrive=2.2; k.sT1=190; k.sT2=320; k.sTDec=0.07; k.sNDec=0.24; k.sNHP=900; k.sNLP=7500; k.sNMix=1.2; k.sLen=0.45;
        k.rF=1600; k.rDec=0.02; k.hMetal=0.3; k.hHP=6000; k.hDec=0.35; k.hMul=1.5; k.tF=170; k.tSweep=0.15; k.tDec=0.4; k.tNoise=0.2; k.rdBase=380; k.crHP=2800; k.crDec=1.2;
        k.cgF=320; k.cgDec=0.16; k.cbF1=540; k.cbF2=810; k.clTail=0.18; k.clBP=1000; k.bits=9; k.srDiv=1.5; k.sat=1.8; k.room=0.1; k.roomDec=0.2; k.vinyl=0.015;
        k.chipRate=32000; k.modal=0.55;
        add ("GBOOM", "BOOM BAP KIT", "BOOM BAP", true, k);
        k = {}; k.kF0=160; k.kF1=45; k.kPT=0.02; k.kDec=0.45; k.kClick=0.8; k.kDrive=2.6; k.sT1=230; k.sT2=380; k.sTDec=0.03; k.sNDec=0.14; k.sNHP=2500; k.sNLP=11000; k.sNMix=1.2; k.sLen=0.3;
        k.rF=2000; k.rDec=0.008; k.hMetal=0.7; k.hHP=9000; k.hDec=0.25; k.hMul=1.8; k.tF=150; k.tRatio=1.35; k.tSweep=0.5; k.tDec=0.35; k.tNoise=0.05;
        k.rdBase=520; k.rdDec=2.0; k.crHP=4000; k.cgF=300; k.cgDec=0.12; k.cbF1=580; k.cbF2=870; k.cbDec=0.14; k.clTail=0.25; k.clBP=1250; k.room=0.15; k.roomDec=0.35; k.sat=1.5;
        k.chipRate=48000; k.ring=0.2; k.ringF=2400;
        add ("GTECHNO", "TECHNO KIT", "TECHNO", true, k);
        k = {}; k.kF0=110; k.kF1=42; k.kPT=0.05; k.kDec=0.9; k.kClick=0.2; k.kDrive=1.3; k.sT1=220; k.sT2=380; k.sTDec=0.04; k.sNDec=0.2; k.sNHP=1800; k.sNLP=12000; k.sNMix=1.2; k.sLen=0.35;
        k.rF=2000; k.rDec=0.01; k.hMetal=1; k.hHP=9000; k.hDec=0.18; k.hMul=1.1; k.tF=140; k.tSweep=0.15; k.tDec=0.5; k.tNoise=0.03; k.rdBase=450; k.rdDec=1.4; k.crHP=4500; k.crDec=1.2;
        k.cgF=380; k.cgDec=0.12; k.cbF1=540; k.cbF2=800; k.cbDec=0.2; k.clTail=0.22; k.clBP=1200; k.room=0.1; k.roomDec=0.3;
        k.chipRate=48000;
        add ("GTRAP", "TRAP KIT", "TRAP", true, k);
        k = {}; k.kF0=180; k.kF1=58; k.kPT=0.015; k.kDec=0.2; k.kClick=1.0; k.kDrive=1.8; k.sT1=240; k.sT2=420; k.sNDec=0.2; k.sNHP=1700; k.sNLP=13000; k.sNMix=1.3;
        k.rF=2100; k.rDec=0.01; k.hMetal=0.4; k.hHP=9000; k.hDec=0.2; k.hMul=1.7; k.tF=220; k.tSweep=0.2; k.tDec=0.3; k.rdBase=500; k.rdDec=1.8; k.crHP=3800; k.crDec=1.4;
        k.cgF=380; k.cgDec=0.13; k.cbF1=600; k.cbF2=900; k.cbDec=0.15; k.clTail=0.15; k.clBP=1300; k.room=0.1; k.roomDec=0.2; k.sat=1.4;
        k.chipRate=44100; k.modal=0.35;
        add ("GDNB", "DRUM & BASS KIT", "DRUM & BASS", true, k);
        k = {}; k.kF0=130; k.kF1=45; k.kPT=0.05; k.kDec=0.6; k.kClick=0.3; k.kDrive=1.4; k.sT1=200; k.sT2=360; k.sTDec=0.05; k.sNDec=0.1; k.sNHP=2000; k.sNMix=0.8; k.sLen=0.3; k.sSweep=0.5;
        k.rF=1800; k.rDec=0.01; k.hMetal=1; k.hHP=7500; k.hDec=0.3; k.hMul=1.2; k.tF=260; k.tSweep=0.8; k.tDec=0.3; k.tNoise=0; k.rdBase=450; k.rdDec=1.2; k.crHP=4000; k.crDec=1.0;
        k.cgF=420; k.cgDec=0.12; k.cbDec=0.2; k.clTail=0.12; k.clBP=1150;
        k.chipRate=48000; k.fm=2.0;
        add ("GELECTRO", "ELECTRO KIT", "ELECTRO", true, k);
        k = {}; k.kF0=120; k.kF1=55; k.kPT=0.02; k.kDec=0.25; k.kClick=0.6; k.kDrive=1.3; k.sT1=200; k.sT2=330; k.sNDec=0.18; k.sLen=0.35;
        k.hMetal=0.5; k.hHP=8000; k.hDec=0.35; k.hMul=1.7; k.tF=210; k.tRatio=1.28; k.tSweep=0.2; k.tDec=0.35; k.rdBase=430; k.rdDec=1.8; k.crHP=3500; k.crDec=1.4;
        k.cgF=360; k.cgDec=0.16; k.cbDec=0.15; k.clTail=0.16; k.room=0.12; k.roomDec=0.25;
        k.chipRate=44100; k.modal=0.4;
        add ("GDISCO", "DISCO KIT", "DISCO", true, k);
        k = {}; k.kF0=140; k.kF1=48; k.kPT=0.03; k.kDec=0.4; k.kClick=0.6; k.kDrive=1.5; k.sT1=190; k.sT2=330; k.sTDec=0.06; k.sNDec=0.35; k.sNHP=1100; k.sNLP=9000; k.sNMix=1.2; k.sLen=0.5; k.sGate=0.28;
        k.rDec=0.015; k.hMetal=0.4; k.hHP=8000; k.hDec=0.35; k.tF=200; k.tSweep=0.6; k.tDec=0.45; k.tNoise=0.1; k.rdBase=450; k.rdDec=1.8; k.crHP=3500; k.crDec=1.6;
        k.cgF=360; k.cbDec=0.15; k.clTail=0.3; k.room=0.3; k.roomDec=0.45;
        k.chipRate=48000; k.fm=1.0;
        add ("GSYNTHWAVE", "SYNTHWAVE KIT", "SYNTHWAVE", true, k);
        k = {}; k.kF0=100; k.kF1=40; k.kPT=0.04; k.kDec=0.45; k.kClick=1.2; k.kDrive=3.5; k.sT1=160; k.sT2=290; k.sTDec=0.05; k.sNDec=0.25; k.sNHP=600; k.sNLP=6000; k.sNMix=1.5; k.sLen=0.45;
        k.rF=1300; k.rDec=0.03; k.hMetal=0.9; k.hHP=5500; k.hDec=0.4; k.hMul=2.3; k.tF=140; k.tRatio=1.4; k.tSweep=0.3; k.tDec=0.45; k.tNoise=0.4;
        k.rdBase=300; k.rdDec=1.6; k.crHP=2000; k.crDec=1.6; k.cgF=260; k.cgDec=0.18; k.cbF1=380; k.cbF2=620; k.cbDec=0.3; k.clTail=0.25; k.clBP=900;
        k.bits=6; k.sat=2.5; k.room=0.2; k.roomDec=0.4;
        k.chipRate=32000; k.ring=0.6; k.ringF=730; k.fm=0.8;
        add ("GINDUSTRIAL", "INDUSTRIAL KIT", "INDUSTRIAL", true, k);
        return v;
    }();
    return K;
}

class KitSynth {
public:
    static void render (const KitStyle& k, int slot, std::vector<double>& x, double fs, Rng& rng)
    {
        auto len = [&] (double sec) { x.assign ((size_t) (sec * fs), 0.0); return x.size(); };
        auto T = [&] (size_t i) { return i / fs; };
        bool cym = false;
        switch (slot)
        {
        case BASS: {
            size_t n = len (std::min (1.4, k.kDec * 2.6 + 0.05)); double ph = 0; Biquad hp; hp.set (1, 2200, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = k.kF1 + (k.kF0 - k.kF1) * std::exp (-t / k.kPT); ph += 2 * kPi * f / fs;
                double s = std::sin (ph + k.fm * std::exp (-t / 0.03) * std::sin (ph * 2.0)) * std::exp (-t / k.kDec) + hp.p (rng.next()) * std::exp (-t / 0.003) * k.kClick;
                s += k.modal * 0.35 * std::sin (ph * 2.32) * std::exp (-t / (k.kDec * 0.25));
                x[i] = std::tanh (k.kDrive * s); }
        } break;
        case SNARE: {
            size_t n = len (k.sLen); double p1 = 0, p2 = 0; Biquad hp; hp.set (1, k.sNHP, 0.7, fs); Biquad lp; lp.set (0, k.sNLP, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), sw = 1 + k.sSweep * std::exp (-t / 0.03);
                p1 += 2 * kPi * k.sT1 * sw / fs; p2 += 2 * kPi * k.sT2 * sw / fs;
                double tone = std::sin (p1 + k.fm * std::exp (-t / 0.02) * std::sin (p1 * 1.41)) * std::exp (-t / k.sTDec)
                            + (k.sT2 > 0 ? 0.5 * std::sin (p2) * std::exp (-t / (k.sTDec * 0.7)) : 0.0)
                            + k.modal * (0.35 * std::sin (p1 * 2.14) * std::exp (-t / (k.sTDec * 1.6)) + 0.25 * std::sin (p1 * 2.65) * std::exp (-t / (k.sTDec * 1.2)));
                if (k.ring > 0) tone += k.ring * std::sin (p1) * std::sin (2 * kPi * k.ringF * t) * std::exp (-t / (k.sNDec * 1.5)) * 1.5;
                double nz = lp.p (hp.p (rng.next())) * std::exp (-t / k.sNDec) * k.sNMix;
                x[i] = std::tanh (1.3 * (tone + nz + rng.next() * std::exp (-t / 0.002) * 0.5)); }
        } break;
        case SIDESTICK: {
            size_t n = len (std::max (0.08, k.rDec * 7)); Biquad hp; hp.set (1, 1500, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i);
                x[i] = std::tanh (1.6 * (std::sin (2 * kPi * k.rF * t) * std::exp (-t / k.rDec) + 0.6 * std::sin (2 * kPi * k.rF * 0.37 * t) * std::exp (-t / (k.rDec * 2))
                     + hp.p (rng.next()) * std::exp (-t / 0.0015))); }
        } break;
        case HIHAT: {
            cym = true;
            size_t n = len (std::min (1.4, k.hDec * 2.6)); const double fr[6] = { 205.3, 304.4, 369.6, 522.7, 540.0, 800.0 }; double ph[6] = {};
            Biquad hp; hp.set (1, k.hHP, 0.7, fs); Biquad hp2; hp2.set (1, k.hHP * 0.8, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), m = 0;
                for (int q = 0; q < 6; ++q) { ph[q] += fr[q] * k.hMul / fs; m += (std::fmod (ph[q], 1.0) < 0.5 ? 1 : -1); }
                double src = k.hMetal * m / 6.0 * 1.4 + (1 - k.hMetal * 0.7) * hp2.p (rng.next());
                if (k.ring > 0) src += k.ring * (m / 6.0) * std::sin (2 * kPi * k.ringF * 3.1 * t);
                x[i] = hp.p (src) * std::exp (-t / k.hDec) * (1 - std::exp (-t / 0.0007)); }
        } break;
        case TOMHI: case TOMMID: case TOMLO: {
            const double f0 = k.tF / std::pow (k.tRatio, slot - TOMHI);
            size_t n = len (std::min (1.4, k.tDec * 2.4)); double ph = 0; Biquad lp; lp.set (0, 2600, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = f0 * (1 + k.tSweep * std::exp (-t / 0.08)); ph += 2 * kPi * f / fs;
                x[i] = std::tanh (1.3 * (std::sin (ph + k.fm * std::exp (-t / 0.06) * std::sin (ph * 1.5)) * std::exp (-t / k.tDec)
                     + (0.2 + k.modal * 0.4) * std::sin (1.59 * ph) * std::exp (-t / (k.tDec * 0.35)) + k.modal * 0.25 * std::sin (2.14 * ph) * std::exp (-t / (k.tDec * 0.25))
                     + lp.p (rng.next()) * std::exp (-t / 0.012) * (0.2 + k.tNoise))); }
        } break;
        case RIDE: {
            cym = true;
            size_t n = len (std::min (2.4, k.rdDec * 1.4)); const double rat[10] = { 1, 1.47, 1.98, 2.43, 2.79, 3.31, 3.86, 4.37, 5.12, 5.93 }; double ph[10] = {};
            Biquad hp; hp.set (1, 5000, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), s = 0;
                for (int q = 0; q < 10; ++q) { ph[q] += 2 * kPi * k.rdBase * rat[q] * (1 + 0.003 * q) / fs; s += std::sin (ph[q]) * std::exp (-t / (k.rdDec / (1 + 0.35 * q))) / (1 + 0.25 * q); }
                x[i] = 0.32 * s + hp.p (rng.next()) * std::exp (-t / (k.rdDec * 0.5)) * 0.4 + rng.next() * std::exp (-t / 0.002) * 0.3; }
        } break;
        case CRASH: {
            cym = true;
            size_t n = len (std::min (2.4, k.crDec * 1.8)); Biquad hp; hp.set (1, k.crHP, 0.6, fs); Biquad bp; bp.set (2, k.crHP * 1.8, 1.3, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), nz = rng.next();
                x[i] = (hp.p (nz) + bp.p (nz) * 1.2) * (1 - std::exp (-t / 0.003)) * (0.65 * std::exp (-t / k.crDec) + 0.35 * std::exp (-t / 0.15)); }
        } break;
        case CABASA: {
            size_t n = len (0.14); Biquad hp; hp.set (1, std::max (4500.0, k.hHP * 0.85), 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i); x[i] = hp.p (rng.next()) * (1 - std::exp (-t / 0.008)) * std::exp (-t / 0.05); }
        } break;
        case TAMB: {
            size_t n = len (0.4); Biquad bp; bp.set (2, 8000, 2.0, fs); Biquad bp2; bp2.set (2, 6000, 3.0, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), env = 0;
                for (double h : { 0.0, 0.012, 0.025 }) if (t >= h) env += std::exp (-(t - h) / 0.11) * (h == 0 ? 1.0 : 0.5);
                double nz = rng.next(); x[i] = (bp.p (nz) * 2.2 + bp2.p (nz) * 1.4) * env; }
        } break;
        case CONGAHI: case CONGALO: {
            const double f0 = slot == CONGAHI ? k.cgF : k.cgF * 0.67;
            size_t n = len (k.cgDec * 2.6); double ph = 0; Biquad bp; bp.set (2, 1600, 1.5, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = f0 * (1 + 0.12 * std::exp (-t / 0.02)); ph += 2 * kPi * f / fs;
                x[i] = std::tanh (1.3 * (std::sin (ph) * std::exp (-t / k.cgDec) + bp.p (rng.next()) * std::exp (-t / 0.006) * 1.4)); }
        } break;
        case COWBELL: {
            size_t n = len (std::max (0.2, k.cbDec * 2.2)); double p1 = 0, p2 = 0; Biquad bp; bp.set (2, (k.cbF1 + k.cbF2) * 0.6, 1.2, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i); p1 += 2 * kPi * k.cbF1 / fs; p2 += 2 * kPi * k.cbF2 / fs;
                double s = (std::fmod (p1 / (2 * kPi), 1.0) < 0.5 ? 1.0 : -1.0) + (std::fmod (p2 / (2 * kPi), 1.0) < 0.5 ? 1.0 : -1.0);
                if (k.ring > 0) s *= (1 - k.ring) + k.ring * std::sin (2 * kPi * k.ringF * t) * 2.0;
                x[i] = bp.p (s) * (0.7 * std::exp (-t / 0.015) + 0.5 * std::exp (-t / k.cbDec)); }
        } break;
        case CLAPS: default: {
            size_t n = len (0.06 + k.clTail * 3.0); Biquad bp; bp.set (2, k.clBP, 1.3, fs); Biquad hp; hp.set (1, 600, 0.7, fs);
            const double hits[4] = { 0.0, 0.0095, 0.0185, 0.029 };
            for (size_t i = 0; i < n; ++i) { double t = T (i), env = 0;
                for (int h = 0; h < 4; ++h) if (t >= hits[h]) env += std::exp (-(t - hits[h]) / 0.0055) * (h == 3 ? 1.0 : 0.8);
                env += t > 0.029 ? std::exp (-(t - 0.029) / k.clTail) * 0.55 : 0.0;
                x[i] = bp.p (hp.p (rng.next())) * env * 2.6; }
        } break;
        }
        // character: room, saturation, gate, sample-rate and bit reduction, vinyl
        if (k.room > 0) RomBuilder::addRoom (x, fs, k.room, k.roomDec, rng);
        if (k.sGate > 0 && (slot == SNARE || slot == CLAPS))
            for (size_t i = 0; i < x.size(); ++i) { double t = T (i); if (t > k.sGate) x[i] *= std::max (0.0, 1 - (t - k.sGate) / 0.015); }
        double pk = 1e-9; for (double v : x) pk = std::max (pk, std::fabs (v));
        if (k.sat != 1.0) for (auto& v : x) v = std::tanh (k.sat * v / pk) / std::tanh (k.sat);
        if (k.srDiv > 1.01) { double acc = 0, hold = 0; for (auto& v : x) { acc += 1.0; if (acc >= k.srDiv) { acc -= k.srDiv; hold = v; } v = hold; } }
        const int b = cym && k.cymBits > 0 ? k.cymBits : k.bits;
        if (b > 0) { pk = 1e-9; for (double v : x) pk = std::max (pk, std::fabs (v)); const double q = std::pow (2.0, b - 1); for (auto& v : x) v = std::round (v / pk * q) / q; }
        if (k.vinyl > 0) { Biquad lp; lp.set (0, 5000, 0.7, fs); for (auto& v : x) v += lp.p (rng.next()) * k.vinyl + (rng.next() > 0.9993 ? rng.next() * k.vinyl * 12 : 0.0); }
    }
};

inline const std::vector<ChipDef>& chipLibrary()
{
    static const std::vector<ChipDef> lib = [] {
        std::vector<ChipDef> L;
        const char* mid[3] = { "LM1", "LD", "L9K" };
        const char* mname[3] = { "LM-1", "LINNDRUM", "LINN 9000" };
        const char* vid[kNumSlots] = { "BASS", "SNARE", "SIDESTICK", "HIHAT", "TOMHI", "TOMMID", "TOMLO", "RIDE", "CRASH",
                                       "CABASA", "TAMB", "CONGAHI", "CONGALO", "COWBELL", "CLAPS" };
        const uint32_t toms = bit (TOMHI) | bit (TOMMID) | bit (TOMLO), congas = bit (CONGAHI) | bit (CONGALO);
        for (int v = 0; v < kNumSlots; ++v)
            for (int e = 0; e < 3; ++e)
            {
                if (e == E1980 && (v == RIDE || v == CRASH)) continue;     // the LM-1 had no cymbals
                ChipDef c;
                c.id = std::string (mid[e]) + "_" + vid[v];
                c.name = std::string (mname[e]) + " " + ((e == E1980 && v == SIDESTICK) ? "CLAVES" : slotName (v));
                c.line2 = "STOCK " + std::to_string (1980 + 2 * e);
                c.fits = (v >= TOMHI && v <= TOMLO) ? toms : (v == CONGAHI || v == CONGALO) ? congas : bit (v);
                c.srcEngine = e; c.srcVoice = v;
                L.push_back (c);
                if (e == E1984 && (v == RIDE || v == CRASH))
                {   // the Linn 9000 carried a second ride and crash
                    ChipDef d = c; d.id += "2"; d.name += " 2"; d.variant = 1; L.push_back (d);
                }
            }
        auto rec = [&] (const char* id, const char* name, uint32_t fits, int recipe) {
            ChipDef c; c.id = id; c.name = name; c.line2 = "RECREATION"; c.recreation = true; c.fits = fits; c.recipe = recipe; L.push_back (c);
        };
        rec ("R_KICK808",   "808-STYLE BASS",   bit (BASS), R_KICK808);
        rec ("R_KICKDMX",   "DMX-STYLE BASS",   bit (BASS), R_KICKDMX);
        rec ("R_KICKROCK",  "ROCK BASS",        bit (BASS), R_KICKROCK);
        rec ("R_KICKTIGHT", "TIGHT BASS",       bit (BASS), R_KICKTIGHT);
        rec ("R_SNSIMMONS", "SIMMONS-STYLE SN", bit (SNARE), R_SNSIMMONS);
        rec ("R_SNJAZZ",    "JAZZ SNARE",       bit (SNARE), R_SNJAZZ);
        rec ("R_SNGATED",   "GATED SNARE",      bit (SNARE), R_SNGATED);
        rec ("R_SNPICCOLO", "PICCOLO SNARE",    bit (SNARE), R_SNPICCOLO);
        rec ("R_RIMSHOT",   "RIMSHOT",          bit (SIDESTICK) | bit (SNARE), R_RIMSHOT);
        rec ("R_WOODBLOCK", "WOODBLOCK",        bit (SIDESTICK) | congas, R_WOODBLOCK);
        rec ("R_HHJAZZ",    "JAZZ HIHAT",       bit (HIHAT), R_HHJAZZ);
        rec ("R_HHNOISE",   "WHITE NOISE HAT",  bit (HIHAT), R_HHNOISE);
        rec ("R_TOMELEC",   "ELECTRONIC TOM",   toms, R_TOMELEC);
        rec ("R_TIMPANI",   "TIMPANI",          toms, R_TIMPANI);
        rec ("R_FUNKBASS",  "FUNK BASS",        toms, R_FUNKBASS);
        rec ("R_CONCERT",   "CONCERT TOM",      toms, R_CONCERTTOM);
        rec ("R_TIMBALE",   "TIMBALE",          congas | toms, R_TIMBALE);
        rec ("R_TEMPLE",    "TEMPLE BLOCK",     congas, R_TEMPLE);
        rec ("R_BONGO",     "BONGO",            congas, R_BONGO);
        rec ("R_RIDEBELL",  "RIDE BELL",        bit (RIDE), R_RIDEBELL);
        rec ("R_JAZZRIDE",  "JAZZ RIDE",        bit (RIDE), R_JAZZRIDE);
        rec ("R_CHINA",     "CHINA CYMBAL",     bit (CRASH), R_CHINA);
        rec ("R_SPLASH",    "SPLASH",           bit (CRASH), R_SPLASH);
        rec ("R_SHAKER",    "SHAKER",           bit (CABASA) | bit (TAMB), R_SHAKER);
        rec ("R_STICKS",    "DANCE STICKS",     bit (CABASA) | bit (SIDESTICK), R_DANCESTICKS);
        rec ("R_TRIANGLE",  "TRIANGLE",         bit (TAMB) | bit (COWBELL), R_TRIANGLE);
        rec ("R_JINGLE",    "JINGLE STICK",     bit (TAMB), R_JINGLE);
        rec ("R_AGOGO",     "AGOGO",            bit (COWBELL), R_AGOGO);
        rec ("R_BELL",      "BELL",             bit (COWBELL) | bit (TAMB), R_BELL);
        rec ("R_DRIP",      "WATER DRIP",       bit (COWBELL) | congas, R_WATERDRIP);
        rec ("R_SNAP",      "FINGER SNAP",      bit (CLAPS), R_SNAP);
        rec ("R_DOOR",      "DOOR SLAM",        bit (CLAPS) | bit (SNARE), R_DOORSLAM);
        rec ("R_BIGCLAP",   "BIG CLAP",         bit (CLAPS), R_BIGCLAP);
        const auto& K = kitLibrary();
        for (int k = 0; k < (int) K.size(); ++k)
            for (int v = 0; v < kNumSlots; ++v)
            {
                ChipDef c; c.id = K[(size_t) k].id + "_" + vid[v]; c.name = K[(size_t) k].tag + " " + slotName (v);
                c.line2 = "RECREATION"; c.recreation = true; c.fits = bit (v); c.kit = k;
                L.push_back (c);
            }
        return L;
    }();
    return lib;
}


inline int chipIndexById (const std::string& id)
{
    const auto& L = chipLibrary();
    for (size_t i = 0; i < L.size(); ++i) if (L[i].id == id) return (int) i;
    return -1;
}

// the chip that ships in this socket (the LM-1 played the LinnDrum cymbal chips through its 28 kHz cards)
inline int factoryChip (int year, int slot)
{
    const char* mid[3] = { "LM1", "LD", "L9K" };
    const char* vid[kNumSlots] = { "BASS", "SNARE", "SIDESTICK", "HIHAT", "TOMHI", "TOMMID", "TOMLO", "RIDE", "CRASH",
                                   "CABASA", "TAMB", "CONGAHI", "CONGALO", "COWBELL", "CLAPS" };
    int e = (year == E1980 && (slot == RIDE || slot == CRASH)) ? E1982 : year;
    return chipIndexById (std::string (mid[e]) + "_" + vid[slot]);
}

// chips offered for one socket, by group: 0 MACHINES (stock, factory first) 1 ALTERNATES 2 CLASSIC KITS 3 GENRE KITS
enum ChipGroup { G_MACHINES = 0, G_ALTERNATES, G_CLASSIC, G_GENRE, G_ALL };
inline int chipGroup (const ChipDef& c)
{
    if (! c.recreation) return G_MACHINES;
    if (c.kit < 0) return G_ALTERNATES;
    return kitLibrary()[(size_t) c.kit].genre ? G_GENRE : G_CLASSIC;
}
inline std::vector<int> chipsForSlot (int year, int slot, int group = G_ALL)
{
    std::vector<int> out;
    const int f = factoryChip (year, slot);
    if (f >= 0 && (group == G_ALL || group == G_MACHINES)) out.push_back (f);
    const auto& L = chipLibrary();
    for (int g = 0; g < 4; ++g)
        if (group == G_ALL || group == g)
            for (size_t i = 0; i < L.size(); ++i)
                if ((int) i != f && (L[i].fits & bit (slot)) && chipGroup (L[i]) == g)
                    out.push_back ((int) i);
    return out;
}
inline int kitChip (int kit, int slot)
{
    const char* vid[kNumSlots] = { "BASS", "SNARE", "SIDESTICK", "HIHAT", "TOMHI", "TOMMID", "TOMLO", "RIDE", "CRASH",
                                   "CABASA", "TAMB", "CONGAHI", "CONGALO", "COWBELL", "CLAPS" };
    return chipIndexById (kitLibrary()[(size_t) kit].id + "_" + vid[slot]);
}

// ------------------------------------------------------------------ burning a chip for a socket
class ChipBuilder {
public:
    static Rom build (int chip, int year, int slot)
    {
        const auto& c = chipLibrary()[(size_t) chip];
        const double rate = RomBuilder::nativeRate (year, slot);
        Rom r;
        if (c.kit >= 0)
        {   // kit chips are their own format: linear PCM at the kit's rate and resolution, wide-open filter
            const auto& st = kitLibrary()[(size_t) c.kit].st;
            std::vector<double> x;
            Rng rng ((uint32_t) (c.kit * 131 + slotOf (c) * 17 + 5));
            const int slot = slotOf (c);
            const auto spec = VoiceSpec::parse (kitSpec (kitLibrary()[(size_t) c.kit].id, slot));
            KitVoice::render (spec, x, st.chipRate, rng);
            // the kit's fidelity: sample-rate reduction, bit depth (cymbals can have their own), vinyl
            const bool cym = slot == HIHAT || slot == RIDE || slot == CRASH;
            if (st.srDiv > 1.01) { double acc = 0, hold = 0; for (auto& v : x) { acc += 1.0; if (acc >= st.srDiv) { acc -= st.srDiv; hold = v; } v = hold; } }
            const int b = (int) spec ("bits", cym && st.cymBits > 0 ? st.cymBits : st.bits);
            if (b > 0) { double pk = 1e-9; for (double v : x) pk = std::max (pk, std::fabs (v)); const double q = std::pow (2.0, b - 1); for (auto& v : x) v = std::round (v / pk * q) / q; }
            if (st.vinyl > 0) { Biquad lp; lp.set (0, 5000, 0.7, st.chipRate); for (auto& v : x) v += lp.p (rng.next()) * st.vinyl + (rng.next() > 0.9993 ? rng.next() * st.vinyl * 12 : 0.0); }
            double pk = 1e-9; for (double v : x) pk = std::max (pk, std::fabs (v));
            r.data.resize (x.size());
            for (size_t i = 0; i < x.size(); ++i) r.data[i] = (float) (x[i] / pk * 0.97);
            const size_t f = std::min<size_t> (r.data.size(), (size_t) (st.chipRate * 0.002));
            for (size_t i = 0; i < f; ++i) r.data[r.data.size() - 1 - i] *= (float) i / f;
            r.rate = st.chipRate;
            r.filterHz = std::min (19000.0, st.chipRate * 0.45);
            return r;
        }
        if (! c.recreation) r = RomBuilder::build (c.srcEngine, c.srcVoice, c.variant, rate);
        else
        {
            r.rate = rate;
            std::vector<double> x;
            Rng rng ((uint32_t) (c.recipe * 7717 + 3));
            synth (c.recipe, x, rate, rng);
            RomBuilder::burn (r, x, rate);
        }
        r.rate = rate;
        r.filterHz = RomBuilder::filterFor (year, rate);
        return r;
    }

private:
    static int slotOf (const ChipDef& c) { for (int v = 0; v < kNumSlots; ++v) if (c.fits == bit (v)) return v; return 0; }
    static void synth (int recipe, std::vector<double>& x, double fs, Rng& rng)
    {
        auto len = [&] (double sec) { x.assign ((size_t) (sec * fs), 0.0); return x.size(); };
        auto T = [&] (size_t i) { return i / fs; };
        switch (recipe)
        {
        case R_KICK808: {
            size_t n = len (0.95); double ph = 0; Biquad lp; lp.set (0, 2500, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 49 + 70 * std::exp (-t / 0.03); ph += 2 * kPi * f / fs;
                x[i] = std::sin (ph) * std::exp (-t / 0.42) + lp.p (rng.next()) * std::exp (-t / 0.0015) * 0.3; }
        } break;
        case R_KICKDMX: {
            size_t n = len (0.42); double ph = 0; Biquad hp; hp.set (1, 2200, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 58 + 110 * std::exp (-t / 0.018); ph += 2 * kPi * f / fs;
                x[i] = std::tanh (2.2 * (std::sin (ph) * std::exp (-t / 0.17) + hp.p (rng.next()) * std::exp (-t / 0.004) * 1.4)); }
        } break;
        case R_KICKROCK: {
            size_t n = len (0.55); double ph = 0; Biquad lp; lp.set (0, 900, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 56 + 70 * std::exp (-t / 0.03); ph += 2 * kPi * f / fs;
                double s = std::sin (ph) * std::exp (-t / 0.26) + std::sin (2 * kPi * 900 * t) * std::exp (-t / 0.005) * 0.35
                         + lp.p (rng.next()) * std::exp (-t / 0.09) * 0.25;
                x[i] = std::tanh (1.7 * s); }
            RomBuilder::addRoom (x, fs, 0.14, 0.16, rng);
        } break;
        case R_KICKTIGHT: {
            size_t n = len (0.22); double ph = 0; Biquad hp; hp.set (1, 3000, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 72 + 150 * std::exp (-t / 0.011); ph += 2 * kPi * f / fs;
                x[i] = std::tanh (1.8 * (std::sin (ph) * std::exp (-t / 0.085) + hp.p (rng.next()) * std::exp (-t / 0.0025))); }
        } break;
        case R_SNSIMMONS: {
            size_t n = len (0.38); double ph = 0; Biquad bp; bp.set (2, 2100, 0.8, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 170 + 260 * std::exp (-t / 0.04); ph += 2 * kPi * f / fs;
                x[i] = std::tanh (1.4 * (std::sin (ph) * std::exp (-t / 0.12) + bp.p (rng.next()) * std::exp (-t / 0.16) * 2.2)); }
        } break;
        case R_SNJAZZ: {
            size_t n = len (0.45); double p1 = 0, p2 = 0; Biquad lp; lp.set (0, 6500, 0.7, fs); Biquad hp; hp.set (1, 700, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i); p1 += 2 * kPi * 205 / fs; p2 += 2 * kPi * 338 / fs;
                x[i] = 0.55 * std::sin (p1) * std::exp (-t / 0.05) + 0.22 * std::sin (p2) * std::exp (-t / 0.26)
                     + lp.p (hp.p (rng.next())) * std::exp (-t / 0.17) * 0.9; }
        } break;
        case R_SNGATED: {
            size_t n = len (0.34); double p1 = 0; Biquad hp; hp.set (1, 1100, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i); p1 += 2 * kPi * 185 * (1 + 0.3 * std::exp (-t / 0.006)) / fs;
                x[i] = std::tanh (1.5 * (std::sin (p1) * std::exp (-t / 0.06) + hp.p (rng.next()) * 1.1 * std::exp (-t / 0.5))); }
            RomBuilder::addRoom (x, fs, 0.3, 0.4, rng);
            for (size_t i = 0; i < n; ++i) { double t = T (i); if (t > 0.24) x[i] *= std::max (0.0, 1 - (t - 0.24) / 0.015); }   // hard gate
        } break;
        case R_SNPICCOLO: {
            size_t n = len (0.3); double p1 = 0, p2 = 0; Biquad hp; hp.set (1, 2400, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i); p1 += 2 * kPi * 330 / fs; p2 += 2 * kPi * 565 / fs;
                x[i] = std::tanh (1.3 * (0.8 * std::sin (p1) * std::exp (-t / 0.04) + 0.4 * std::sin (p2) * std::exp (-t / 0.03)
                     + hp.p (rng.next()) * std::exp (-t / 0.11) * 1.3)); }
        } break;
        case R_RIMSHOT: {
            size_t n = len (0.2); Biquad hp; hp.set (1, 1800, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i);
                x[i] = std::tanh (1.8 * (std::sin (2 * kPi * 1750 * t) * std::exp (-t / 0.012) + 0.8 * std::sin (2 * kPi * 480 * t) * std::exp (-t / 0.03)
                     + hp.p (rng.next()) * (std::exp (-t / 0.002) * 1.5 + std::exp (-t / 0.06) * 0.35))); }
        } break;
        case R_WOODBLOCK: {
            size_t n = len (0.12);
            for (size_t i = 0; i < n; ++i) { double t = T (i);
                x[i] = std::sin (2 * kPi * 1180 * t) * std::exp (-t / 0.045) + 0.35 * std::sin (2 * kPi * 2650 * t) * std::exp (-t / 0.015)
                     + 0.3 * rng.next() * std::exp (-t / 0.001); }
        } break;
        case R_HHJAZZ: {
            size_t n = len (0.9); const double fr[6] = { 205.3, 304.4, 369.6, 522.7, 540.0, 800.0 }; double ph[6] = {};
            Biquad bp; bp.set (2, 7000, 0.9, fs); Biquad lp; lp.set (0, 9500, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), m = 0;
                for (int k = 0; k < 6; ++k) { ph[k] += fr[k] * 1.45 / fs; m += (std::fmod (ph[k], 1.0) < 0.5 ? 1 : -1); }
                x[i] = lp.p (bp.p (m / 6.0) * 1.2 + rng.next() * 0.25) * std::exp (-t / 0.36) * (1 - std::exp (-t / 0.002)); }
        } break;
        case R_HHNOISE: {
            size_t n = len (0.95); Biquad hp; hp.set (1, 5200, 0.7, fs); Biquad hp2; hp2.set (1, 4000, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i);
                x[i] = hp.p (hp2.p (rng.next())) * (1 - std::exp (-t / 0.012)) * std::exp (-t / 0.33); }
        } break;
        case R_TOMELEC: {
            size_t n = len (0.7); double ph = 0; Biquad lp; lp.set (0, 3000, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 110 + 240 * std::exp (-t / 0.11); ph += 2 * kPi * f / fs;
                x[i] = std::tanh (1.3 * (std::sin (ph) * std::exp (-t / 0.32) + lp.p (rng.next()) * std::exp (-t / 0.02) * 0.6)); }
        } break;
        case R_TIMPANI: {
            size_t n = len (1.4); const double rat[4] = { 1, 1.5, 1.98, 2.44 }; double ph[4] = {}; Biquad lp; lp.set (0, 1200, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), s = 0;
                for (int k = 0; k < 4; ++k) { ph[k] += 2 * kPi * 98 * rat[k] / fs; s += std::sin (ph[k]) * std::exp (-t / (1.1 / (1 + 0.6 * k))) / (1 + k); }
                x[i] = s + lp.p (rng.next()) * std::exp (-t / 0.03) * 0.5; }
        } break;
        case R_FUNKBASS: {    // plucked / slapped electric bass (E1), Karplus-Strong string
            size_t n = len (0.9); const double f0 = 41.2 * 2; int N = std::max (2, (int) std::lround (fs / f0));
            std::vector<double> buf ((size_t) N); for (auto& b : buf) b = rng.next();
            double last = 0; size_t k = 0;
            for (size_t i = 0; i < n; ++i) { double t = T (i), cur = buf[k];
                double nxt = 0.5 * (cur + buf[(k + 1) % N]) * 0.9965; buf[k] = nxt; k = (k + 1) % N;
                double y = cur * 0.7 + last * 0.3; last = y;
                x[i] = std::tanh (1.6 * (y + std::sin (2 * kPi * f0 * t) * 0.6 * std::exp (-t / 0.5)
                     + rng.next() * std::exp (-t / 0.003) * 0.8)) * (t > 0.8 ? std::max (0.0, 1 - (t - 0.8) / 0.1) : 1.0); }
        } break;
        case R_CONCERTTOM: {
            size_t n = len (1.1); double p1 = 0, p2 = 0;
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 150 * (1 + 0.08 * std::exp (-t / 0.05)); p1 += 2 * kPi * f / fs; p2 += 2 * kPi * f * 1.52 / fs;
                x[i] = std::sin (p1) * std::exp (-t / 0.55) + 0.3 * std::sin (p2) * std::exp (-t / 0.25) + rng.next() * std::exp (-t / 0.004) * 0.4; }
            RomBuilder::addRoom (x, fs, 0.12, 0.25, rng);
        } break;
        case R_TIMBALE: {
            size_t n = len (0.5); double p1 = 0; Biquad bp; bp.set (2, 1400, 4.0, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i); p1 += 2 * kPi * 520 / fs;
                double nz = rng.next();
                x[i] = std::sin (p1) * std::exp (-t / 0.22) + bp.p (nz) * std::exp (-t / 0.15) * 3.0 + nz * std::exp (-t / 0.002) * 0.6; }
        } break;
        case R_TEMPLE: {
            size_t n = len (0.16);
            for (size_t i = 0; i < n; ++i) { double t = T (i);
                x[i] = std::sin (2 * kPi * 780 * t) * std::exp (-t / 0.06) + 0.45 * std::sin (2 * kPi * 1720 * t) * std::exp (-t / 0.025)
                     + 0.2 * rng.next() * std::exp (-t / 0.0012); }
        } break;
        case R_BONGO: {
            size_t n = len (0.25); double ph = 0; Biquad bp; bp.set (2, 2500, 1.5, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 420 * (1 + 0.15 * std::exp (-t / 0.015)); ph += 2 * kPi * f / fs;
                x[i] = std::sin (ph) * std::exp (-t / 0.085) + bp.p (rng.next()) * std::exp (-t / 0.004) * 1.4; }
        } break;
        case R_RIDEBELL: {
            size_t n = len (1.6); const double rat[5] = { 1, 2.0, 2.76, 3.5, 5.4 }; double ph[5] = {}; Biquad hp; hp.set (1, 6000, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), s = 0;
                for (int k = 0; k < 5; ++k) { ph[k] += 2 * kPi * 760 * rat[k] / fs; s += std::sin (ph[k]) * std::exp (-t / (1.3 / (1 + 0.5 * k))) / (1 + 0.6 * k); }
                x[i] = 0.6 * s + hp.p (rng.next()) * std::exp (-t / 0.4) * 0.15 + rng.next() * std::exp (-t / 0.0015) * 0.3; }
        } break;
        case R_JAZZRIDE: {
            size_t n = len (2.2); const double rat[10] = { 1, 1.41, 1.93, 2.38, 2.81, 3.36, 3.9, 4.44, 5.2, 6.1 }; double ph[10] = {};
            Biquad hp; hp.set (1, 4200, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), s = 0;
                for (int k = 0; k < 10; ++k) { ph[k] += 2 * kPi * 330 * rat[k] * (1 + 0.004 * k) / fs; s += std::sin (ph[k]) * std::exp (-t / (2.6 / (1 + 0.3 * k))) / (1 + 0.3 * k); }
                x[i] = 0.3 * s + hp.p (rng.next()) * std::exp (-t / 1.2) * 0.55 + rng.next() * std::exp (-t / 0.002) * 0.25; }
        } break;
        case R_CHINA: {
            size_t n = len (1.4); Biquad bp; bp.set (2, 3300, 2.5, fs); Biquad hp; hp.set (1, 2000, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), nz = rng.next();
                double ring = std::sin (2 * kPi * 517 * t) * std::sin (2 * kPi * 1813 * t);
                x[i] = (bp.p (nz) * 2.2 + hp.p (nz) * 0.6 + ring * 0.25) * (1 - std::exp (-t / 0.003)) * std::exp (-t / 0.5); }
        } break;
        case R_SPLASH: {
            size_t n = len (0.75); Biquad hp; hp.set (1, 4200, 0.7, fs); Biquad bp; bp.set (2, 8000, 1.2, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), nz = rng.next();
                x[i] = (hp.p (nz) + bp.p (nz) * 1.2) * (1 - std::exp (-t / 0.002)) * std::exp (-t / 0.22); }
        } break;
        case R_SHAKER: {
            size_t n = len (0.16); Biquad hp; hp.set (1, 5500, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i);
                double env = std::exp (-std::pow ((t - 0.025) / 0.014, 2)) + 0.7 * std::exp (-std::pow ((t - 0.085) / 0.02, 2));
                x[i] = hp.p (rng.next()) * env; }
        } break;
        case R_DANCESTICKS: {
            size_t n = len (0.12);
            for (size_t i = 0; i < n; ++i) { double t = T (i), s = 0;
                for (double h : { 0.0, 0.034 }) if (t >= h) { double u = t - h; s += std::sin (2 * kPi * 2300 * u) * std::exp (-u / 0.012) + 0.4 * rng.next() * std::exp (-u / 0.0008); }
                x[i] = s; }
        } break;
        case R_TRIANGLE: {
            size_t n = len (1.4); const double rat[4] = { 1, 2.76, 5.4, 8.9 }; double ph[4] = {};
            for (size_t i = 0; i < n; ++i) { double t = T (i), s = 0;
                for (int k = 0; k < 4; ++k) { ph[k] += 2 * kPi * 1750 * rat[k] / fs; s += std::sin (ph[k]) * std::exp (-t / (1.2 / (1 + k))) / (1 + k); }
                x[i] = s + rng.next() * std::exp (-t / 0.001) * 0.2; }
        } break;
        case R_JINGLE: {
            size_t n = len (0.45); Biquad bp; bp.set (2, 7200, 2.5, fs); Biquad bp2; bp2.set (2, 10500, 3.0, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), env = 0;
                for (double h : { 0.0, 0.016, 0.031, 0.05 }) if (t >= h) env += std::exp (-(t - h) / 0.09) * (h == 0 ? 1.0 : 0.5);
                double nz = rng.next(); x[i] = (bp.p (nz) * 2.0 + bp2.p (nz) * 1.6) * env; }
        } break;
        case R_AGOGO: {
            size_t n = len (0.4);
            for (size_t i = 0; i < n; ++i) { double t = T (i);
                x[i] = std::tanh (2.0 * std::sin (2 * kPi * 945 * t)) * 0.5 * std::exp (-t / 0.17) + 0.4 * std::sin (2 * kPi * 2420 * t) * std::exp (-t / 0.05)
                     + 0.25 * rng.next() * std::exp (-t / 0.001); }
        } break;
        case R_BELL: {
            size_t n = len (1.2); const double rat[4] = { 1, 2.4, 3.9, 5.6 }; double ph[4] = {};
            for (size_t i = 0; i < n; ++i) { double t = T (i), s = 0;
                for (int k = 0; k < 4; ++k) { ph[k] += 2 * kPi * 1180 * rat[k] / fs; s += std::sin (ph[k]) * std::exp (-t / (0.8 / (1 + 0.7 * k))) / (1 + k); }
                x[i] = s; }
        } break;
        case R_WATERDRIP: {
            size_t n = len (0.14); double ph = 0;
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 600 + 1300 * (1 - std::exp (-t / 0.018)); ph += 2 * kPi * f / fs;
                x[i] = std::sin (ph) * (1 - std::exp (-t / 0.002)) * std::exp (-t / 0.045); }
        } break;
        case R_SNAP: {
            size_t n = len (0.12); Biquad bp; bp.set (2, 2600, 1.6, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i);
                x[i] = bp.p (rng.next()) * std::exp (-t / 0.022) * 2.0 + std::sin (2 * kPi * 1250 * t) * std::exp (-t / 0.006) * 0.6; }
        } break;
        case R_DOORSLAM: {
            size_t n = len (0.6); double ph = 0; Biquad lp; lp.set (0, 1500, 0.7, fs);
            for (size_t i = 0; i < n; ++i) { double t = T (i), f = 52 + 50 * std::exp (-t / 0.02); ph += 2 * kPi * f / fs;
                double rattle = t > 0.045 ? lp.p (rng.next()) * std::exp (-(t - 0.045) / 0.05) * 0.5 : 0.0;
                x[i] = std::tanh (2.0 * (std::sin (ph) * std::exp (-t / 0.13) + lp.p (rng.next()) * std::exp (-t / 0.03) * 1.2 + rattle)); }
            RomBuilder::addRoom (x, fs, 0.25, 0.3, rng);
        } break;
        case R_BIGCLAP: default: {
            size_t n = len (0.7); Biquad bp; bp.set (2, 1100, 1.2, fs); Biquad hp; hp.set (1, 600, 0.7, fs);
            const double hits[5] = { 0.0, 0.008, 0.017, 0.027, 0.038 };
            for (size_t i = 0; i < n; ++i) { double t = T (i), env = 0;
                for (int h = 0; h < 5; ++h) if (t >= hits[h]) env += std::exp (-(t - hits[h]) / 0.006);
                env += t > 0.038 ? std::exp (-(t - 0.038) / 0.2) * 0.6 : 0.0;
                x[i] = bp.p (hp.p (rng.next())) * env * 2.4; }
            RomBuilder::addRoom (x, fs, 0.3, 0.35, rng);
        } break;
        }
    }
};

}  // namespace kd
