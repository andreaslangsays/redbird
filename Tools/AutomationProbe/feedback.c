#include "RealtimeSupport.h"
#include <assert.h>
int main(void) {
    RTAUControls *controls=rt_au_controls_create();
    rt_au_store(controls,1,.2f,true);
    assert(!rt_au_feedback(controls,1,.4f,-1));
    float value=0;assert(rt_au_take(controls,1,&value)&&value==.2f);
    assert(rt_au_feedback(controls,1,.4f,-1));
    assert(rt_au_load(controls,1)==.4f&&!rt_au_take(controls,1,&value));
    rt_au_mixer_automate(controls,0,false);
    assert(!rt_au_feedback(controls,1,.6f,0));
    rt_au_mixer_take_automation(controls);
    assert(rt_au_feedback(controls,1,.6f,0));
    rt_au_controls_destroy(controls);
}
