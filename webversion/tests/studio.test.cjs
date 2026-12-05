const { test } = require('node:test');
const assert = require('node:assert/strict');
const M = require('../studio-model.js');
require('../studio-audio.js');
const StudioAudio = globalThis.RedbirdStudioAudio;

function createMockAudioContext() {
  const created = { oscillators: [], filters: [], shapers: [], delays: [], gains: [], panners: [], buffers: [] };
  const makeParam = (v = 0) => {
    const param = {
      value: v, events: [],
      setValueAtTime(val, t) { this.value = val; this.events.push(['set', val, t]); },
      linearRampToValueAtTime(val, t) { this.value = val; this.events.push(['lin', val, t]); },
      exponentialRampToValueAtTime(val, t) { this.value = val; this.events.push(['exp', val, t]); },
      setTargetAtTime(val, t, tc) { this.value = val; this.events.push(['target', val, t, tc]); },
      cancelScheduledValues(t) { this.events.push(['cancel', t]); }
    };
    return param;
  };
  const nodeBase = () => ({ connect() {}, disconnect() {}, start() {}, stop() {} });
  const ctx = {
    sampleRate: 44100, currentTime: 0, state: 'running', destination: {},
    async resume() {},
    createBuffer(ch, len) { return { getChannelData: () => new Float32Array(len) }; },
    createPeriodicWave(r, i) { return { real: r, imag: i }; },
    createGain() { const n = { ...nodeBase(), gain: makeParam(1) }; created.gains.push(n); return n; },
    createBiquadFilter() { const n = { ...nodeBase(), type: 'lowpass', frequency: makeParam(350), Q: makeParam(1) }; created.filters.push(n); return n; },
    createWaveShaper() { const n = { ...nodeBase(), curve: null, oversample: 'none' }; created.shapers.push(n); return n; },
    createDelay() { const n = { ...nodeBase(), delayTime: makeParam(0) }; created.delays.push(n); return n; },
    createStereoPanner() { const n = { ...nodeBase(), pan: makeParam(0) }; created.panners.push(n); return n; },
    createDynamicsCompressor() { return { ...nodeBase(), threshold: makeParam(-24), knee: makeParam(30), ratio: makeParam(12) }; },
    createBufferSource() { const n = { ...nodeBase(), buffer: null }; created.buffers.push(n); return n; },
    createOscillator() {
      const n = { ...nodeBase(), type: 'sine', frequency: makeParam(440), detune: makeParam(0), setPeriodicWave(w) { this.wave = w; } };
      created.oscillators.push(n);
      return n;
    },
    created
  };
  return ctx;
}

test('default Web Studio project starts lean with 1 Unified Drum Machine + 1 Synth', () => {
  const project = M.createDefaultProject();
  assert.equal(project.format, 'Redbird.studio');
  assert.equal(project.tracks.length, 2);
  assert.equal(project.tracks[0].kind, 'drums');
  assert.equal(project.tracks[1].kind, 'synth');
  assert.equal(project.tracks[0].drumKit.pads.length, 12);
  assert.doesNotThrow(() => M.validateProject(project));
});

test('supports flexible multi-track combinations up to 32 tracks', () => {
  const project = M.createDefaultProject();
  for (let i = 0; i < 5; i++) M.addSynthTrack(project, i % 6, `Synth ${i + 1}`);
  M.addDrumTrack(project, 'classic808', 'Drums 808');
  M.addDrumTrack(project, 'linn1982', 'LinnDrum 82');
  assert.equal(project.tracks.length, 9);
  assert.doesNotThrow(() => M.validateProject(project));

  while (project.tracks.length < M.MAX_TRACKS) {
    assert.ok(M.addSynthTrack(project, 2));
  }
  assert.equal(project.tracks.length, 32);
  assert.equal(M.addSynthTrack(project, 2), null);
});

test('drum pattern stores individual accent per pad and step independently', () => {
  const project = M.createDefaultProject();
  const drumClip = project.tracks[0].clips[0];
  const pat = project.drumPatterns[drumClip.patternID];
  pat.padSteps[0][4] = { active: true, velocity: 96, accent: false, flam: false };
  pat.padSteps[1][4] = { active: true, velocity: 120, accent: true, flam: true };
  assert.equal(pat.padSteps[0][4].accent, false);
  assert.equal(pat.padSteps[1][4].accent, true);
  assert.equal(pat.padSteps[1][4].flam, true);

  const roundtripped = M.validateProject(JSON.parse(JSON.stringify(project)));
  assert.deepEqual(roundtripped, project);
});

test('Web Studio Audio applies all 6 synth engines, filter slope, chorus, stereo width, and live parameter updates', async () => {
  const mockCtx = createMockAudioContext();
  globalThis.AudioContext = function () { return mockCtx; };

  const project = M.createDefaultProject();
  const audio = new StudioAudio(() => project, () => {});
  await audio.ready();

  // Test all 6 engines produce active nodes and respect extended controls
  for (let eng = 0; eng < 6; eng++) {
    const track = project.tracks[1];
    track.synth = M.makeSynthConfig(eng);
    track.synth.motion = 0.7;
    track.synth.spread = 0.6;
    track.synth.shape = 0.4;
    track.synth.filterSlope = eng % 2 === 0 ? 24 : 12;

    const beforeOsc = mockCtx.created.oscillators.length;
    const beforeFilter = mockCtx.created.filters.length;
    const beforeDelay = mockCtx.created.delays.length;
    audio.triggerSynthNote(track, 48, 0.9, true, 0, 0.3);

    assert.ok(mockCtx.created.oscillators.length > beforeOsc, `Engine ${eng} spawns oscillators`);
    const addedFilters = mockCtx.created.filters.length - beforeFilter;
    assert.equal(addedFilters, track.synth.filterSlope === 24 ? 2 : 1, `Engine ${eng} honors 12/24 dB filter slope`);
    if (eng === 2) {
      assert.equal(mockCtx.created.delays.length - beforeDelay, 2, 'Juno DCO motion enables stereo chorus delays');
    }
  }

  // Live update on held synth note changes filter cutoff & Q immediately
  const synthTrack = project.tracks[1];
  synthTrack.synth.cutoff = 0.2;
  await audio.liveNoteOn(synthTrack, 48);
  const lastFilter = mockCtx.created.filters.at(-1);
  const eventsBefore = lastFilter.frequency.events.length;
  synthTrack.synth.cutoff = 0.95;
  audio.updateLiveParams(synthTrack);
  assert.ok(lastFilter.frequency.events.length > eventsBefore, 'Live knob drag updates held voice filter immediately');
  audio.liveNoteOff(synthTrack, 48);
});

test('Web Studio Unified Drum Audio honors drive waveshaper, snappy, multimode filter, and individual accent', async () => {
  const mockCtx = createMockAudioContext();
  globalThis.AudioContext = function () { return mockCtx; };

  const project = M.createDefaultProject();
  const audio = new StudioAudio(() => project, () => {});
  await audio.ready();

  const drumTrack = project.tracks[0];
  const kickPad = drumTrack.drumKit.pads[0];
  kickPad.drive = 0.8;
  kickPad.snappy = 0.6;
  kickPad.filterMode = 2; // Highpass
  kickPad.filterCutoff = 0.5;
  kickPad.filterResonance = 0.7;

  const shapersBefore = mockCtx.created.shapers.length;
  const buffersBefore = mockCtx.created.buffers.length;
  const filtersBefore = mockCtx.created.filters.length;
  audio.triggerDrumPad(drumTrack, kickPad, 0.85, true, false, 0);

  assert.equal(mockCtx.created.shapers.length - shapersBefore, 1, 'Pad drive inserts a WaveShaperNode');
  assert.ok(mockCtx.created.buffers.length > buffersBefore, 'Pad snappy spawns a transient noise burst even on kick');
  const addedFilters = mockCtx.created.filters.slice(filtersBefore);
  assert.ok(addedFilters.some(f => f.type === 'highpass' && f.Q.value > 5), 'Pad multimode filter applies HP + resonance');
});

test('Web Studio Main Mixer & Master FX route per-track DIST/PCF/COMP inserts and Master Bus', async () => {
  const mockCtx = createMockAudioContext();
  globalThis.AudioContext = function () { return mockCtx; };

  const project = M.createDefaultProject();
  project.masterFX.distEnabled = true;
  project.masterFX.pcfEnabled = true;
  project.masterFX.pcfIsBP = true;
  project.masterFX.compEnabled = true;
  project.masterFX.masterCompOn = true;
  project.masterFX.delayEnabled = true;
  project.masterFX.delaySteps = 6;
  project.masterFX.delayIsTriplet = true;

  const synthTrack = project.tracks[1];
  synthTrack.mixer.distOn = true;
  synthTrack.mixer.distAmount = 0.8;
  synthTrack.mixer.pcfOn = true;
  synthTrack.mixer.pcfAmount = 0.7;
  synthTrack.mixer.compOn = true;
  synthTrack.mixer.compAmount = 0.9;

  const audio = new StudioAudio(() => project, () => {});
  await audio.ready();

  const shapersBefore = mockCtx.created.shapers.length;
  const filtersBefore = mockCtx.created.filters.length;
  audio.triggerSynthNote(synthTrack, 48, 0.9, false, 0, 0.25);

  assert.equal(mockCtx.created.shapers.length - shapersBefore, 1, 'Track DIST insert inserts a WaveShaperNode');
  const addedFilters = mockCtx.created.filters.slice(filtersBefore);
  assert.ok(addedFilters.some(f => f.type === 'bandpass'), 'Track PCF insert inserts a BP filter when pcfIsBP is true');
  assert.ok(audio.masterCompWet.gain.value > 1.0, 'Master Compressor routes wet output when masterCompOn is active');
  assert.equal(audio.masterPcfWet.gain.value, 1.0, 'Master PCF routes Main Mix wet when pcfEnabled & masterPcfOn are active');
  assert.equal(audio.masterPcfDry.gain.value, 0.0, 'Master PCF mutes dry bypass when active on Main Mix');
  assert.equal(audio.masterPcf.type, 'bandpass', 'Master PCF honors LP/BP mode on Main Mix');
  assert.ok(audio.masterDistWet.gain.value > 0.5, 'Master Distortion routes Main Mix wet when distEnabled & masterDistOn are active');

  // Disabling masterPcfOn cleanly bypasses Master PCF without affecting per-track inserts
  project.masterFX.masterPcfOn = false;
  audio.updateMasterFX();
  assert.equal(audio.masterPcfWet.gain.value, 0.0, 'Master PCF bypasses Main Mix when masterPcfOn is false');
  assert.equal(audio.masterPcfDry.gain.value, 1.0, 'Master PCF restores dry Main Mix when masterPcfOn is false');
});

test('Web Studio Piano Roll quantizes start and length of long notes cleanly', () => {
  const midi = {
    lengthBeats: 8,
    notes: [
      { id: 1, midiNote: 48, startBeat: 0.14, durationBeats: 1.88, velocity: 0.9, isAccent: false },
      { id: 2, midiNote: 55, startBeat: 2.38, durationBeats: 0.61, velocity: 0.85, isAccent: true }
    ]
  };
  M.quantizeMidiRegion(midi, 0.25, false);
  assert.equal(midi.notes[0].startBeat, 0.25, 'Start-only quantize snaps startBeat to 1/16 grid');
  assert.equal(midi.notes[0].durationBeats, 1.88, 'Start-only quantize preserves long custom note length');

  M.quantizeMidiRegion(midi, 0.5, true);
  assert.equal(midi.notes[0].startBeat, 0.5, 'Full quantize snaps startBeat to 1/8 grid');
  assert.equal(midi.notes[0].durationBeats, 2.0, 'Full quantize snaps long note duration to 1/2 note (2.0 beats)');
  assert.equal(midi.notes[1].startBeat, 2.5);
  assert.equal(midi.notes[1].durationBeats, 0.5);
});
