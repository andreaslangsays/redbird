#include "RealtimeSupport.h"
#include <stdatomic.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>
typedef struct { uint32_t id,index; } IDIndex;
struct RTNoteStorage { _Atomic uint32_t references; uint32_t count; RTSynthNote *notes; uint32_t *order; IDIndex *ids; struct RTNoteStorage *next; };
static pthread_mutex_t hostLock=PTHREAD_MUTEX_INITIALIZER;
static RTNoteStorage *allNotes;
static int compareID(const void *a,const void *b) { const IDIndex *x=a,*y=b;return (x->id>y->id)-(x->id<y->id); }
static bool validate(const RTSynthNote *notes,const uint32_t *order,uint32_t count) {
    IDIndex *ids=calloc(count,sizeof(*ids)); int32_t *pred=malloc(count*sizeof(*pred)); uint8_t *colors=calloc(count,1),*seen=calloc(count,1);
    if(!ids || !pred || !colors || !seen){free(ids);free(pred);free(colors);free(seen);return false;}
    bool valid=true;
    for(uint32_t i=0;i<count;i++) {
        const RTSynthNote *n=&notes[i]; ids[i]=(IDIndex){n->noteID,i}; pred[i]=-1;
        if(!n->noteID || n->note>127 || n->flags>7 || n->reserved || !isfinite(n->startBeat) || n->startBeat<0 || !isfinite(n->durationBeats) || n->durationBeats<=0 || n->startBeat+n->durationBeats>3600 || !isfinite(n->velocity) || n->velocity<=0 || n->velocity>1) valid=false;
        if(i && (n->startBeat<notes[i-1].startBeat || (n->startBeat==notes[i-1].startBeat && n->noteID<notes[i-1].noteID)))valid=false;
        uint32_t e=order[i]; if(e>=count || (e<count && seen[e]))valid=false;else seen[e]=1;
        if(i && e<count && order[i-1]<count){const RTSynthNote *a=&notes[order[i-1]],*b=&notes[e];float ae=a->startBeat+a->durationBeats,be=b->startBeat+b->durationBeats;if(be<ae || (be==ae && b->noteID<a->noteID))valid=false;}
    }
    qsort(ids,count,sizeof(*ids),compareID);
    for(uint32_t i=0;i<count;i++) { if(i && ids[i].id==ids[i-1].id)valid=false;
        const RTSynthNote *n=&notes[i]; if(n->legatoFromID){ IDIndex key={n->legatoFromID,0};IDIndex *found=bsearch(&key,ids,count,sizeof(*ids),compareID);if(!found)valid=false;else {
            const RTSynthNote *previous=&notes[found->index];
            if((n->flags&2) ? n->startBeat==0 : n->startBeat==previous->startBeat+previous->durationBeats)colors[found->index]=1;
            if(!(n->flags&2))pred[i]=(int32_t)found->index;
        } }
        if((n->flags&2) && (!n->legatoFromID || n->startBeat!=0))valid=false;
    }
    for(uint32_t i=0;i<count;i++)if((notes[i].flags&4) && !colors[i])valid=false;
    memset(colors,0,count);
    for(uint32_t i=0;i<count && valid;i++) { int32_t j=(int32_t)i;while(j>=0 && colors[j]==0){colors[j]=1;j=pred[j];}if(j>=0 && colors[j]==1)valid=false;j=(int32_t)i;while(j>=0 && colors[j]==1){colors[j]=2;j=pred[j];} }
    free(ids);free(pred);free(colors);free(seen);return valid;
}
RTNoteStorage *rt_notes_create(const RTSynthNote *notes,const uint32_t *order,uint32_t count) {
    if(!count || count>131072 || !notes || !order || !validate(notes,order,count))return NULL;
    RTNoteStorage *p=calloc(1,sizeof(*p));if(!p)return NULL;
    p->notes=malloc(count*sizeof(*notes));p->order=malloc(count*sizeof(*order));if(!p->notes || !p->order){free(p->notes);free(p->order);free(p);return NULL;}
    p->ids=malloc(count*sizeof(IDIndex));if(!p->ids){free(p->notes);free(p->order);free(p);return NULL;}
    for(uint32_t i=0;i<count;i++)p->ids[i]=(IDIndex){notes[i].noteID,i};qsort(p->ids,count,sizeof(IDIndex),compareID);
    memcpy(p->notes,notes,count*sizeof(*notes));memcpy(p->order,order,count*sizeof(*order));p->count=count;atomic_init(&p->references,1);
    pthread_mutex_lock(&hostLock);p->next=allNotes;allNotes=p;pthread_mutex_unlock(&hostLock);return p;
}
void rt_notes_retain(const RTNoteStorage *p){if(p)atomic_fetch_add_explicit(&((RTNoteStorage *)p)->references,1,memory_order_relaxed);}
void rt_notes_release(const RTNoteStorage *p){if(p)atomic_fetch_sub_explicit(&((RTNoteStorage *)p)->references,1,memory_order_release);}
void rt_notes_collect(void){pthread_mutex_lock(&hostLock);RTNoteStorage **link=&allNotes;while(*link){RTNoteStorage *p=*link;if(atomic_load_explicit(&p->references,memory_order_acquire)==0){*link=p->next;free(p->notes);free(p->order);free(p->ids);free(p);}else link=&p->next;}pthread_mutex_unlock(&hostLock);}
bool rt_notes_valid_for(const RTNoteStorage *p,uint32_t count,double end){if(!p || p->count!=count)return false;for(uint32_t i=0;i<count;i++){const RTSynthNote *n=&p->notes[i];if(n->startBeat>=(float)end || n->startBeat+n->durationBeats>(float)end)return false;
        if(n->flags&2){IDIndex key={n->legatoFromID,0};IDIndex *found=bsearch(&key,p->ids,count,sizeof(IDIndex),compareID);if(!found)return false;const RTSynthNote *previous=&p->notes[found->index];if(previous->startBeat+previous->durationBeats!=(float)end)return false;}}return true;}
RTSynthNote rt_synth_note(const RTSynthPattern *p,uint32_t i){if(!p || i>=p->noteCount)return (RTSynthNote){0};return p->extended ? p->extended->notes[i] : p->notes[i];}
uint32_t rt_synth_end_index(const RTSynthPattern *p,uint32_t i){if(!p || i>=p->noteCount)return 0;return p->extended ? p->extended->order[i] : p->endOrder[i];}

bool rt_synth_find_note(const RTSynthPattern *p,uint32_t id,RTSynthNote *out) {
    if(!p || !id || !out)return false;
    if(p->extended){IDIndex key={id,0};IDIndex *found=bsearch(&key,p->extended->ids,p->extended->count,sizeof(IDIndex),compareID);if(!found)return false;*out=p->extended->notes[found->index];return true;}
    for(uint32_t i=0;i<p->noteCount;i++){RTSynthNote n=rt_synth_note(p,i);if(n.noteID==id){*out=n;return true;}}
    return false;
}
