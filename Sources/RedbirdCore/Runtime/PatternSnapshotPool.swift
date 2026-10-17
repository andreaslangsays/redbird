// The pool's eight fixed slots and their ownership protocol are implemented in
// RealtimeSupport. EngineMailbox exposes publication and explicit claim/release;
// RenderKernel owns the destination copy so no Swift arrays cross threads.
