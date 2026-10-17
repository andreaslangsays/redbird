#pragma once
#include "ModernSynthVoice.h"
#include <cstdint>
#include <limits>
namespace redbird {
// Fixed storage and bounded scans. Tokens double as insertion age and never wrap.
struct SynthVoicePool {
    std::array<ModernSynthVoice,5> voices{};
    std::array<uint64_t,5> tokens{};
    uint64_t next_token=1,token_stride=1;
    void reset(){voices={};tokens={};} // Keep the owner-lifetime identity counter.
    int find(uint64_t token)const{if(token)for(int i=0;i<5;++i)if(tokens[i]==token&&voices[i].stage!=0)return i;return -1;}
    uint64_t note_on(int note,float velocity,bool accent,uint64_t legato,const SynthVoiceControls& c){
        int i=find(legato);
        if(i>=0){voices[i].note_on(note,velocity,accent,true,c);return tokens[i];}
        if(!next_token)return 0; // Exhaustion cannot reissue a stale identity.
        for(int v=0;v<5;++v)if(voices[v].stage==0){i=v;break;}
        if(i<0){
            for(int v=0;v<5;++v)if(!voices[v].gate&&(i<0||tokens[v]<tokens[i]))i=v;
            if(i<0){i=0;for(int v=1;v<5;++v)if(tokens[v]<tokens[i])i=v;}
        }
        auto& voice=voices[i];const bool stealing=voice.stage!=0;
        const float previous_l=voice.last_l,previous_r=voice.last_r;
        voice=ModernSynthVoice{};
        if(stealing){voice.steal_l=previous_l;voice.steal_r=previous_r;voice.steal_length=voice.steal_remaining=unsigned(c.sr*.002);}
        tokens[i]=next_token;
        next_token=next_token>std::numeric_limits<uint64_t>::max()-token_stride?0:next_token+token_stride;
        voice.note_on(note,velocity,accent,false,c);return tokens[i];
    }
};
}
