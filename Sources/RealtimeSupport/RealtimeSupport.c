#include "RealtimeSupport.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

_Static_assert(sizeof(RTSynthNote) == 24, "RTSynthNote layout");
static void retain_notes(const RTRackSnapshot *r) { for (int i=0;i<64;i++) rt_notes_retain(r->synthPatterns[i].extended); }
static void release_notes(const RTRackSnapshot *r) { for (int i=0;i<64;i++) rt_notes_release(r->synthPatterns[i].extended); }

typedef struct { _Atomic uint32_t state; _Atomic uint64_t ticket; RTRackSnapshot rack; } RTSlot;
struct RTMailbox {
    _Atomic uint64_t head, tail, generation, pending, telemetryVersion, callbackGate;
    _Atomic uint64_t telemetry[48];
    RTCommand commands[RT_QUEUE_CAPACITY];
    RTSlot slots[RT_SNAPSHOT_SLOTS];
    uint64_t nextTicket; /* producer only */
};
RTMailbox *rt_mailbox_create(void) {
    RTMailbox *m = calloc(1, sizeof(*m));
    if (!m) return NULL;
    atomic_init(&m->head, 0); atomic_init(&m->tail, 0); atomic_init(&m->generation, 1);
    atomic_init(&m->pending, 0); atomic_init(&m->telemetryVersion, 0); atomic_init(&m->callbackGate, 0);
    for (size_t i=0;i<48;i++) atomic_init(&m->telemetry[i], 0);
    for (size_t i=0;i<RT_SNAPSHOT_SLOTS;i++) { atomic_init(&m->slots[i].state, 0); atomic_init(&m->slots[i].ticket, 0); }
    return m;
}
void rt_mailbox_destroy(RTMailbox *m) { if(!m)return; for(int i=0;i<RT_SNAPSHOT_SLOTS;i++) release_notes(&m->slots[i].rack); free(m); rt_notes_collect(); }
bool rt_mailbox_lock_free(const RTMailbox *m) {
    return atomic_is_lock_free(&m->head) && atomic_is_lock_free(&m->tail) && atomic_is_lock_free(&m->generation)
        && atomic_is_lock_free(&m->pending) && atomic_is_lock_free(&m->slots[0].state)
        && atomic_is_lock_free(&m->slots[0].ticket) && atomic_is_lock_free(&m->telemetry[0])
        && atomic_is_lock_free(&m->telemetryVersion) && atomic_is_lock_free(&m->callbackGate);
}
bool rt_submit(RTMailbox *m, RTCommand command) {
    uint64_t head=atomic_load_explicit(&m->head,memory_order_relaxed);
    uint64_t tail=atomic_load_explicit(&m->tail,memory_order_acquire);
    if (head-tail>=RT_QUEUE_CAPACITY) return false;
    m->commands[head & (RT_QUEUE_CAPACITY-1)] = command;
    atomic_store_explicit(&m->head,head+1,memory_order_release); return true;
}
bool rt_pop(RTMailbox *m, RTCommand *out) {
    uint64_t tail=atomic_load_explicit(&m->tail,memory_order_relaxed);
    uint64_t head=atomic_load_explicit(&m->head,memory_order_acquire);
    if (tail==head) return false;
    *out=m->commands[tail & (RT_QUEUE_CAPACITY-1)];
    atomic_store_explicit(&m->tail,tail+1,memory_order_release); return true;
}
uint64_t rt_queue_depth(const RTMailbox *m) {
    uint64_t tail=atomic_load_explicit(&m->tail,memory_order_acquire);
    uint64_t head=atomic_load_explicit(&m->head,memory_order_acquire);
    uint64_t depth=head-tail; return depth > RT_QUEUE_CAPACITY ? RT_QUEUE_CAPACITY : depth;
}
uint64_t rt_generation(const RTMailbox *m) { return atomic_load_explicit(&m->generation,memory_order_acquire); }
uint64_t rt_request_stop(RTMailbox *m) { return atomic_fetch_add_explicit(&m->generation,1,memory_order_acq_rel)+1; }
/* Producer validation only. Every temporary and loop is bounded by 128. */
static bool rt_valid_synth_pattern(const RTSynthPattern *p,const RTPattern *steps) {
    if (p->hasFreeNotes>1 || p->noteCount>131072 || (!p->hasFreeNotes && p->noteCount)) return false;
    const uint32_t count=p->noteCount;
    if (p->extended) return p->hasFreeNotes && rt_notes_valid_for(p->extended,count,steps->durationBeats>0 ? steps->durationBeats : (double)steps->length*(steps->triplet ? 1.0/6.0 : 1.0/4.0));
    if(count>RT_SYNTH_NOTE_CAPACITY) return false;
    const float end=(float)(steps->durationBeats>0 ? steps->durationBeats : (double)steps->length*(steps->triplet ? 1.0/6.0 : 1.0/4.0));
    int16_t predecessors[RT_SYNTH_NOTE_CAPACITY];
    bool endsSeen[RT_SYNTH_NOTE_CAPACITY]={false};
    for (uint32_t i=0;i<count;i++) {
        const RTSynthNote *n=&p->notes[i];
        if (!n->noteID || n->note>127 || n->flags>7 || n->reserved ||
            !isfinite(n->startBeat) || n->startBeat<0 || n->startBeat>=end || !isfinite(n->durationBeats) || n->durationBeats<=0 ||
            n->startBeat+n->durationBeats>end || !isfinite(n->velocity) || n->velocity<=0 || n->velocity>1) return false;
        if (i && (n->startBeat<p->notes[i-1].startBeat ||
            (n->startBeat==p->notes[i-1].startBeat && n->noteID<p->notes[i-1].noteID))) return false;
        int16_t predecessor=-1;
        bool transfers=false;
        for (uint32_t j=0;j<count;j++) {
            if (i!=j && n->noteID==p->notes[j].noteID) return false;
            if (n->legatoFromID==p->notes[j].noteID) predecessor=(int16_t)j;
            const RTSynthNote *arrival=&p->notes[j];
            if (arrival->legatoFromID==n->noteID &&
                ((arrival->flags&2) ? arrival->startBeat==0 && n->startBeat+n->durationBeats==end :
                                     arrival->startBeat==n->startBeat+n->durationBeats)) transfers=true;
        }
        if ((n->flags&4) && !transfers) return false;
        if (n->legatoFromID && predecessor<0) return false;
        if (n->flags&2) {
            if (predecessor<0 || n->startBeat!=0 || p->notes[predecessor].startBeat+p->notes[predecessor].durationBeats!=end) return false;
            predecessor=-1; /* Cross-iteration edges cannot form an in-loop cycle. */
        }
        predecessors[i]=predecessor;
        uint8_t e=p->endOrder[i];
        if (e>=count || endsSeen[e]) return false;
        endsSeen[e]=true;
        if (i) {
            const RTSynthNote *a=&p->notes[p->endOrder[i-1]], *b=&p->notes[e];
            float ae=a->startBeat+a->durationBeats,be=b->startBeat+b->durationBeats;
            if (be<ae || (be==ae && b->noteID<a->noteID)) return false;
        }
    }
    for (uint32_t i=0;i<count;i++) {
        int16_t current=(int16_t)i;
        uint32_t depth=0;
        while(current>=0) {
            if (++depth>count) return false;
            current=predecessors[current];
        }
    }
    return true;
}
/* Producer-only bounded song validation. No pointers enter the payload. */
static bool rt_valid_song_block(const RTSongBlock *b) {
    const double end=b->startBeat+b->durationBeats;
    return b->id && b->pattern<32 && isfinite(b->startBeat) && b->startBeat>=0 &&
        isfinite(b->durationBeats) && b->durationBeats>0 && isfinite(end) && end>b->startBeat && end<=65536;
}
static bool rt_valid_song(const RTSongArrangement *song) {
    if(song->enabled>1 || song->loop>1 || !isfinite(song->durationBeats) || song->durationBeats<0 || song->durationBeats>65536) return false;
    double duration=0;
    for(uint32_t u=0;u<RT_SONG_TRACK_COUNT;u++) if(song->counts[u]>RT_SONG_BLOCK_CAPACITY) return false;
    uint32_t seen[2048]={0};
    for(uint32_t u=0;u<RT_SONG_TRACK_COUNT;u++) {
        double previousEnd=0;
        for(uint32_t i=0;i<song->counts[u];i++) {
            const RTSongBlock *b=&song->blocks[u][i];
            if(!rt_valid_song_block(b) || b->startBeat<previousEnd) return false;
            previousEnd=b->startBeat+b->durationBeats;
            if(previousEnd>duration) duration=previousEnd;
            uint32_t slot=(b->id*2654435761u)&2047u;
            while(seen[slot]) {
                if(seen[slot]==b->id) return false;
                slot=(slot+1u)&2047u;
            }
            seen[slot]=b->id;
        }
    }
    return song->durationBeats==duration;
}
void rt_song_clear(RTRackSnapshot *rack) {
    if(!rack) return;
    const uint64_t revision=rack->song.revision;
    memset(&rack->song,0,sizeof(rack->song));
    rack->song.revision=revision;
}
bool rt_song_set_block(RTRackSnapshot *rack,uint32_t unit,uint32_t index,uint32_t id,uint32_t pattern,double startBeat,double durationBeats) {
    if(!rack || unit>=RT_SONG_TRACK_COUNT || index>=RT_SONG_BLOCK_CAPACITY) return false;
    RTSongArrangement *song=&rack->song;
    if(song->counts[unit]>RT_SONG_BLOCK_CAPACITY || index>song->counts[unit]) return false;
    const RTSongBlock block={id,pattern,startBeat,durationBeats};
    if(!rt_valid_song_block(&block)) return false;
    if(index && startBeat<song->blocks[unit][index-1].startBeat+song->blocks[unit][index-1].durationBeats) return false;
    if(index+1<song->counts[unit] && startBeat+durationBeats>song->blocks[unit][index+1].startBeat) return false;
    for(uint32_t u=0;u<RT_SONG_TRACK_COUNT;u++) {
        if(song->counts[u]>RT_SONG_BLOCK_CAPACITY) return false;
        for(uint32_t i=0;i<song->counts[u];i++) if((u!=unit || i!=index) && song->blocks[u][i].id==id) return false;
    }
    song->blocks[unit][index]=block;
    if(index==song->counts[unit]) song->counts[unit]++;
    return true;
}
RTSongBlock rt_song_block(const RTRackSnapshot *rack,uint32_t unit,uint32_t index) {
    if(rack && unit<RT_SONG_TRACK_COUNT && index<RT_SONG_BLOCK_CAPACITY && index<rack->song.counts[unit]) return rack->song.blocks[unit][index];
    return (RTSongBlock){0};
}
uint32_t rt_song_count(const RTRackSnapshot *rack,uint32_t unit) {
    return rack && unit<RT_SONG_TRACK_COUNT ? rack->song.counts[unit] : 0;
}
void rt_song_configure(RTRackSnapshot *rack,uint32_t enabled,uint32_t loop,double durationBeats) {
    if(!rack || enabled>1 || loop>1 || !isfinite(durationBeats) || durationBeats<0 || durationBeats>65536) return;
    rack->song.enabled=enabled;
    rack->song.loop=loop;
    rack->song.durationBeats=durationBeats;
}
uint64_t rt_publish_snapshot(RTMailbox *m,const RTRackSnapshot *rack) {
    /* Validate on producer, before any slot is made visible to the callback. */
    if (!rack || !rt_valid_song(&rack->song) || (rack->pcf.length != 16 && rack->pcf.length != 32 && rack->pcf.length != 64)) return 0;
    for (uint32_t i=0;i<rack->pcf.length;i++) if (!isfinite(rack->pcf.values[i]) || rack->pcf.values[i]<0 || rack->pcf.values[i]>1) return 0;
    for (size_t u=0;u<4;u++) if (rack->selected[u]>=32) return 0;
    for (size_t p=0;p<128;p++) {
        if (rack->patterns[p].length<1 || rack->patterns[p].length>64 || rack->patterns[p].triplet>1 || rack->patterns[p].freeMode>1 || !isfinite(rack->patterns[p].durationBeats) || rack->patterns[p].durationBeats<0 || rack->patterns[p].durationBeats>3600) return 0;
        for (size_t s=0;s<64;s++) {
            const RTStep *step=&rack->patterns[p].steps[s];
            if (step->note<0 || step->note>127 || step->flags>7 || step->reserved>127) return 0;
            /* High flam is a 909 instrument hit, not a global accent value. */
            for (size_t i=0;i<12;i++) if(step->hits[i]>(p>=96 && i>0 ? 4 : 3)) return 0;
        }
    }
    for (uint32_t p=0;p<64;p++) if (!rt_valid_synth_pattern(&rack->synthPatterns[p],&rack->patterns[p])) return 0;
    for (uint32_t i=0;i<RT_SNAPSHOT_SLOTS;i++) {
        uint32_t freeState=0;
        if (!atomic_compare_exchange_strong_explicit(&m->slots[i].state,&freeState,1,memory_order_acquire,memory_order_relaxed)) continue;
        uint64_t ticket=(++m->nextTicket<<3)|i;
        release_notes(&m->slots[i].rack);
        rt_notes_collect();
        memcpy(&m->slots[i].rack,rack,sizeof(*rack));
        m->slots[i].rack.ownsNotes=0;
        retain_notes(&m->slots[i].rack);
        atomic_store_explicit(&m->slots[i].ticket,ticket,memory_order_relaxed);
        atomic_store_explicit(&m->slots[i].state,2,memory_order_release);
        uint64_t old=atomic_exchange_explicit(&m->pending,ticket,memory_order_acq_rel);
        if (old) atomic_store_explicit(&m->slots[old&7].state,0,memory_order_release);
        return ticket;
    }
    return 0;
}
const RTRackSnapshot *rt_claim_snapshot(RTMailbox *m,uint64_t *token) {
    uint64_t ticket=atomic_exchange_explicit(&m->pending,0,memory_order_acq_rel);
    if (!ticket) return NULL;
    atomic_store_explicit(&m->slots[ticket&7].state,3,memory_order_relaxed);
    *token=ticket; return &m->slots[ticket&7].rack;
}
void rt_release_snapshot(RTMailbox *m,uint64_t token) {
    RTSlot *slot=&m->slots[token&7];
    if (atomic_load_explicit(&slot->ticket,memory_order_relaxed)==token) {
        uint32_t claimed=3;
        atomic_compare_exchange_strong_explicit(&slot->state,&claimed,0,memory_order_release,memory_order_relaxed);
    }
}
void rt_init_empty_rack(RTRackSnapshot *out) {
    if(!out) return;
    memset(out, 0, sizeof(*out)); out->pcf.length=32;
    for(uint32_t i=0;i<32;i++) out->pcf.values[i]=(float)(i%8)/7;
    for(uint32_t p=0;p<128;p++) {
        out->patterns[p].length=16;
        for(uint32_t s=0;s<64;s++) { out->patterns[p].steps[s].note=36;out->patterns[p].steps[s].flags=4; }
    }
}
RTRackSnapshot rt_empty_rack(void) {
    RTRackSnapshot result;
    rt_init_empty_rack(&result);
    return result;
}
RTPattern rt_empty_pattern(void) {
    RTPattern result = {0};
    return result;
}
RTSynthPattern rt_empty_synth_pattern(void) {
    RTSynthPattern result = {0};
    return result;
}
void rt_copy_rack(RTRackSnapshot *out,const RTRackSnapshot *in) {
    if(out==in)return;
    retain_notes(in);
    if(out->ownsNotes)release_notes(out);
    memcpy(out,in,sizeof(*out)); out->ownsNotes=1;
}
void rt_set_selected(RTRackSnapshot *r,uint32_t u,uint32_t s) { if(u<4 && s<32) r->selected[u]=s; }
uint32_t rt_selected(const RTRackSnapshot *r,uint32_t u) { return u<4?r->selected[u]:0; }
void rt_set_pattern(RTRackSnapshot *r,uint32_t u,uint32_t s,const RTPattern *p) { if(u<4 && s<32) r->patterns[u*32+s]=*p; }
const RTPattern *rt_pattern(const RTRackSnapshot *r,uint32_t u,uint32_t s) { return u<4 && s<32? &r->patterns[u*32+s]:NULL; }
const RTSynthPattern *rt_synth_pattern(const RTRackSnapshot *r,uint32_t u,uint32_t s) {
    return r && u<2 && s<32 ? &r->synthPatterns[u*32+s] : NULL;
}
void rt_set_synth_pattern(RTRackSnapshot *r,uint32_t u,uint32_t s,const RTSynthPattern *p) {
    if(r && p && u<2 && s<32) r->synthPatterns[u*32+s]=*p;
}
void rt_synth_copy_pattern(RTSynthPattern *dst,const RTSynthPattern *src) {
    if(!dst || !src || dst==src) return;
    rt_notes_retain(src->extended);
    rt_notes_release(dst->extended);
    dst->hasFreeNotes=src->hasFreeNotes;
    dst->noteCount=src->noteCount;
    dst->extended=src->extended;
    if(!src->extended && src->noteCount>0) {
        const uint32_t count=src->noteCount<=RT_SYNTH_NOTE_CAPACITY ? src->noteCount : RT_SYNTH_NOTE_CAPACITY;
        memcpy(dst->notes,src->notes,count*sizeof(RTSynthNote));
        memcpy(dst->endOrder,src->endOrder,count);
    }
}
uint64_t rt_pattern_revision(const RTRackSnapshot *r,uint32_t u,uint32_t s) { const RTPattern *p=rt_pattern(r,u,s); return p?p->revision:0; }
void rt_set_pattern_engine(RTPattern *p,int32_t engine) { if(p) p->synthEngine=engine>=0 && engine<6 ? (uint32_t)engine+1 : 0; }
int32_t rt_pattern_engine(const RTPattern *p) { return p && p->synthEngine>=1 && p->synthEngine<=6 ? (int32_t)p->synthEngine-1 : -1; }
void rt_set_step(RTPattern *p,uint32_t s,int16_t n,uint8_t f) { if(s<64) {p->steps[s].note=n;p->steps[s].flags=f;} }
void rt_set_hit(RTPattern *p,uint32_t i,uint32_t s,uint8_t h) { if(i<12 && s<64) p->steps[s].hits[i]=h; }
RTStep rt_step(const RTPattern *p,uint32_t s) { return p->steps[s&63]; }
uint8_t rt_hit(const RTPattern *p,uint32_t i,uint32_t s) { return i<12 ? p->steps[s&63].hits[i] : 0; }
void rt_set_unit_telemetry(RTTelemetry *t,uint32_t u,uint64_t s,uint64_t p,uint64_t ps,uint64_t pp) {
    if(u<4) { t->unitSteps[u]=s;t->activePatterns[u]=p;t->previousSteps[u]=ps;t->previousPatterns[u]=pp; }
}
uint64_t rt_unit_step(const RTTelemetry *t,uint32_t u,bool previous) { return u<4 ? (previous?t->previousSteps[u]:t->unitSteps[u]) : 0; }
uint64_t rt_unit_pattern(const RTTelemetry *t,uint32_t u,bool previous) { return u<4 ? (previous?t->previousPatterns[u]:t->activePatterns[u]) : 0; }
void rt_write_telemetry(RTMailbox *m,const RTTelemetry *t) {
    uint64_t fields[48]={t->revision,t->generation,t->sampleClock,t->step,t->playing,t->queueDepth,t->errors,0,0,t->rackRevision,0,t->pcfMask,t->compMask};
    memcpy(&fields[10],&t->samplesPerStep,8);
    uint32_t l,r; memcpy(&l,&t->peakL,4); memcpy(&r,&t->peakR,4); fields[7]=l; fields[8]=r;
    for(size_t u=0;u<4;u++) { fields[13+u]=t->unitSteps[u];fields[17+u]=t->activePatterns[u];fields[21+u]=t->previousSteps[u];fields[25+u]=t->previousPatterns[u]; }
    fields[29]=t->lastTickClock;fields[30]=t->blockStartClock;fields[31]=t->blockHostTime;
    memcpy(&fields[32],&t->sampleRate,8);fields[33]=t->previousWasPlaying;fields[34]=t->hasTriggered;
    fields[35]=t->synthEngineOne;fields[36]=t->synthEngineTwo;
    memcpy(&fields[37],&t->synthBeatOne,8);memcpy(&fields[38],&t->synthBeatTwo,8);
    memcpy(&fields[39],&t->synthLoopStartOne,8);memcpy(&fields[40],&t->synthLoopStartTwo,8);
    memcpy(&fields[41],&t->synthLoopDurationOne,8);memcpy(&fields[42],&t->synthLoopDurationTwo,8);
    memcpy(&fields[43],&t->recordingSeconds,8);fields[44]=t->recordingLimitReached;memcpy(&fields[45],&t->pcfPhase,8);
    memcpy(&fields[46],&t->songPositionBeat,8); fields[47]=t->songModeEnabled;
    /* Acquire/release seqlock over atomic payload words avoids 48 full barriers per block. */
    atomic_fetch_add_explicit(&m->telemetryVersion,1,memory_order_acq_rel);
    for(size_t i=0;i<48;i++) atomic_store_explicit(&m->telemetry[i],fields[i],memory_order_relaxed);
    atomic_fetch_add_explicit(&m->telemetryVersion,1,memory_order_release);
}
bool rt_read_telemetry(const RTMailbox *m,RTTelemetry *t) {
    uint64_t before=atomic_load_explicit(&m->telemetryVersion,memory_order_acquire), fields[48];
    if(before&1) return false;
    for(size_t i=0;i<48;i++) fields[i]=atomic_load_explicit(&m->telemetry[i],memory_order_relaxed);
    atomic_thread_fence(memory_order_acquire);
    if(before!=atomic_load_explicit(&m->telemetryVersion,memory_order_relaxed)) return false;
    *t=(RTTelemetry){.revision=fields[0],.generation=fields[1],.sampleClock=fields[2],.step=fields[3],.playing=fields[4],.queueDepth=fields[5],.errors=fields[6]};
    uint32_t l=(uint32_t)fields[7],r=(uint32_t)fields[8]; memcpy(&t->peakL,&l,4);memcpy(&t->peakR,&r,4); t->rackRevision=fields[9]; memcpy(&t->samplesPerStep,&fields[10],8); t->pcfMask=fields[11]; t->compMask=fields[12];
    for(size_t u=0;u<4;u++) { t->unitSteps[u]=fields[13+u];t->activePatterns[u]=fields[17+u];t->previousSteps[u]=fields[21+u];t->previousPatterns[u]=fields[25+u]; }
    t->lastTickClock=fields[29];t->blockStartClock=fields[30];t->blockHostTime=fields[31];
    memcpy(&t->recordingSeconds,&fields[43],8);t->recordingLimitReached=fields[44];memcpy(&t->pcfPhase,&fields[45],8);
    memcpy(&t->sampleRate,&fields[32],8);t->previousWasPlaying=fields[33];t->hasTriggered=fields[34];
    t->synthEngineOne=fields[35];t->synthEngineTwo=fields[36];
    memcpy(&t->songPositionBeat,&fields[46],8);t->songModeEnabled=fields[47];
    memcpy(&t->synthBeatOne,&fields[37],8);memcpy(&t->synthBeatTwo,&fields[38],8);
    memcpy(&t->synthLoopStartOne,&fields[39],8);memcpy(&t->synthLoopStartTwo,&fields[40],8);
    memcpy(&t->synthLoopDurationOne,&fields[41],8);memcpy(&t->synthLoopDurationTwo,&fields[42],8);return true;
}
bool rt_callback_enter(RTMailbox *m) {
    uint64_t previous=atomic_fetch_add_explicit(&m->callbackGate,2,memory_order_acq_rel);
    if(previous&1) {atomic_fetch_sub_explicit(&m->callbackGate,2,memory_order_release);return false;}
    return true;
}
void rt_callback_leave(RTMailbox *m) {atomic_fetch_sub_explicit(&m->callbackGate,2,memory_order_release);}
void rt_callback_close(RTMailbox *m) {atomic_fetch_or_explicit(&m->callbackGate,1,memory_order_acq_rel);}
uint64_t rt_callback_count(const RTMailbox *m) {return atomic_load_explicit(&m->callbackGate,memory_order_acquire)>>1;}

void rt_set_gate(RTPattern *p,uint32_t step,uint8_t gate) { if(step<64) p->steps[step].reserved=gate; }

void rt_callback_open(RTMailbox *m) { atomic_store_explicit(&m->callbackGate,0,memory_order_release); }
struct RTAUControls { _Atomic uint64_t values[256]; _Atomic uint32_t route; _Atomic uint32_t soloMask; _Atomic uint64_t mixerSequence; _Atomic uint32_t mixerValues[12]; _Atomic uint32_t mixerEnabled; _Atomic uint32_t mixerAutomation; _Atomic uint64_t mixerDerivedState[12]; _Atomic uint32_t mixerDerivedValues[12]; };
RTAUControls *rt_au_controls_create(void) {
    RTAUControls *p=calloc(1,sizeof(*p)); if(!p) return NULL;
    for(int i=0;i<256;i++) atomic_init(&p->values[i],0);
    atomic_init(&p->route,0); atomic_init(&p->soloMask,0); atomic_init(&p->mixerSequence,0); atomic_init(&p->mixerEnabled,0); atomic_init(&p->mixerAutomation,0); for(int i=0;i<12;i++) { atomic_init(&p->mixerValues[i],0); atomic_init(&p->mixerDerivedValues[i],0); atomic_init(&p->mixerDerivedState[i],0); } return p;
}
void rt_au_controls_destroy(RTAUControls *p) { free(p); }
void rt_au_store(RTAUControls *p,uint32_t i,float v,bool dirty) {
    if(i>=256) return; uint32_t bits; memcpy(&bits,&v,4);
    atomic_store_explicit(&p->values[i],(uint64_t)bits | (dirty ? (1ULL<<32) : 0),memory_order_seq_cst);
}
bool rt_au_feedback(RTAUControls *p,uint32_t index,float value,int32_t mixerIndex) {
    if(index>=256 || mixerIndex < -1 || mixerIndex>12) return false;
    uint64_t previous=atomic_load_explicit(&p->values[index],memory_order_seq_cst);
    if(previous&(1ULL<<32)) return false;
    if(mixerIndex>=0 && (atomic_load_explicit(&p->mixerAutomation,memory_order_seq_cst)&(1u<<mixerIndex))) return false;
    uint32_t bits;memcpy(&bits,&value,4);
    if(!atomic_compare_exchange_strong_explicit(&p->values[index],&previous,(uint64_t)bits,memory_order_seq_cst,memory_order_seq_cst)) return false;
    if(mixerIndex>=0 && mixerIndex<12) atomic_fetch_and_explicit(&p->mixerDerivedState[mixerIndex],~1ULL,memory_order_seq_cst);
    return true;
}
float rt_au_load(const RTAUControls *p,uint32_t i) {
    if(i>=256) return 0; uint32_t bits=(uint32_t)atomic_load_explicit(&p->values[i],memory_order_seq_cst);
    float v; memcpy(&v,&bits,4); return v;
}
bool rt_au_take(RTAUControls *p,uint32_t i,float *v) {
    if(i>=256) return false;
    uint64_t word=atomic_fetch_and_explicit(&p->values[i],~(1ULL<<32),memory_order_seq_cst);
    uint32_t bits=(uint32_t)word; memcpy(v,&bits,4); return (word&(1ULL<<32))!=0;
}
void rt_au_route_store(RTAUControls *p,uint32_t route) { atomic_store_explicit(&p->route,route,memory_order_seq_cst); }
uint32_t rt_au_route_load(const RTAUControls *p) { return atomic_load_explicit(&p->route,memory_order_seq_cst); }
void rt_au_solo_store(RTAUControls *p,uint32_t mask) { atomic_store_explicit(&p->soloMask,mask & 15,memory_order_seq_cst); }
uint32_t rt_au_solo_load(const RTAUControls *p) { return atomic_load_explicit(&p->soloMask,memory_order_seq_cst); }

RTRackSnapshot *rt_rack_create(void) {
    RTRackSnapshot *r=calloc(1,sizeof(*r)); if(!r) return NULL;
    r->pcf.length=32; for(uint32_t i=0;i<32;i++) r->pcf.values[i]=(float)(i%8)/7;
    for(uint32_t p=0;p<128;p++) {
        r->patterns[p].length=16;
        for(uint32_t s=0;s<64;s++) {r->patterns[p].steps[s].note=36;r->patterns[p].steps[s].flags=4;}
    }
    return r;
}
void rt_rack_destroy(RTRackSnapshot *r) { if(r && r->ownsNotes)release_notes(r);free(r);rt_notes_collect(); }

void rt_set_pcf_pattern(RTRackSnapshot *r,const float *values,uint32_t length) {
    if(!r || !values || (length!=16 && length!=32 && length!=64)) return;
    for(uint32_t i=0;i<length;i++) if(!isfinite(values[i]) || values[i]<0 || values[i]>1) return;
    r->pcf.length=length; memcpy(r->pcf.values,values,length*sizeof(float));
}
const float *rt_pcf_values(const RTRackSnapshot *r) { return r ? r->pcf.values : NULL; }
uint32_t rt_pcf_length(const RTRackSnapshot *r) { return r ? r->pcf.length : 0; }

/* Single non-render writer, externally serialized by the AU host lock. */
void rt_au_mixer_publish(RTAUControls *p,const float *values,uint32_t enabled) {
    atomic_fetch_add_explicit(&p->mixerSequence,1,memory_order_seq_cst);
    for(int i=0;i<12;i++) {
        atomic_fetch_add_explicit(&p->mixerDerivedState[i],2,memory_order_seq_cst);
        atomic_fetch_and_explicit(&p->mixerDerivedState[i],~1ULL,memory_order_seq_cst);
    }
    for(int i=0;i<12;i++) { uint32_t bits; memcpy(&bits,&values[i],4); atomic_store_explicit(&p->mixerValues[i],bits,memory_order_seq_cst); }
    atomic_store_explicit(&p->mixerEnabled,enabled!=0,memory_order_seq_cst);
    atomic_fetch_add_explicit(&p->mixerSequence,1,memory_order_seq_cst);
}
bool rt_au_mixer_take(const RTAUControls *p,float *values,uint32_t *enabled,uint64_t *revision) {
    uint64_t before=atomic_load_explicit(&p->mixerSequence,memory_order_seq_cst);
    if((before&1) || before==*revision) return false;
    for(int i=0;i<12;i++) { uint32_t bits=atomic_load_explicit(&p->mixerValues[i],memory_order_seq_cst); memcpy(&values[i],&bits,4); }
    *enabled=atomic_load_explicit(&p->mixerEnabled,memory_order_seq_cst);
    if(before!=atomic_load_explicit(&p->mixerSequence,memory_order_seq_cst)) return false;
    *revision=before; return true;
}
void rt_au_mixer_automate(RTAUControls *p,uint32_t index,bool legacyUpgrade) {
    if(index>12) return;
    atomic_fetch_or_explicit(&p->mixerAutomation,(1u<<index)|(legacyUpgrade?(1u<<16):0),memory_order_seq_cst);
    if(index<12) {
        atomic_fetch_add_explicit(&p->mixerDerivedState[index],2,memory_order_seq_cst);
        atomic_fetch_and_explicit(&p->mixerDerivedState[index],~1ULL,memory_order_seq_cst);
    }
}
uint32_t rt_au_mixer_pending(const RTAUControls *p) { return atomic_load_explicit(&p->mixerAutomation,memory_order_seq_cst); }
uint32_t rt_au_mixer_take_automation(RTAUControls *p) { return atomic_exchange_explicit(&p->mixerAutomation,0,memory_order_seq_cst); }
/* Derived legacy amounts never overwrite producer-owned scalar controls. A versioned
   overlay makes one render CAS sufficient: any intervening producer invalidates it. */
bool rt_au_mixer_derive(RTAUControls *p,uint32_t index,float value,uint64_t revision) {
    if(index>=12 || !revision || (revision&1)) return false;
    uint64_t old=atomic_load_explicit(&p->mixerDerivedState[index],memory_order_seq_cst);
    if(atomic_load_explicit(&p->mixerAutomation,memory_order_seq_cst)&(1u<<index)) return false;
    if(atomic_load_explicit(&p->mixerSequence,memory_order_seq_cst)!=revision) return false;
    uint32_t bits; memcpy(&bits,&value,4);
    atomic_store_explicit(&p->mixerDerivedValues[index],bits,memory_order_seq_cst);
    return atomic_compare_exchange_strong_explicit(&p->mixerDerivedState[index],&old,old|1ULL,memory_order_seq_cst,memory_order_seq_cst);
}
bool rt_au_mixer_derived(const RTAUControls *p,uint32_t index,float *value) {
    if(index>=12) return false;
    uint64_t before=atomic_load_explicit(&p->mixerDerivedState[index],memory_order_seq_cst);
    if(!(before&1ULL)) return false;
    uint32_t bits=atomic_load_explicit(&p->mixerDerivedValues[index],memory_order_seq_cst);
    if(before!=atomic_load_explicit(&p->mixerDerivedState[index],memory_order_seq_cst)) return false;
    memcpy(value,&bits,4);return true;
}
