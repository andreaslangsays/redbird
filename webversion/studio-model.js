/* Redbird Studio Mode (DAW) data model for Web & Desktop exchange. No DOM/Audio dependencies. */
(function (root) {
  'use strict';

  const MAX_TRACKS = 32;
  const MAX_PADS = 16;
  const STEP_CAPACITY = 64;
  const TRACK_COLORS = ['crimson', 'amber', 'gold', 'emerald', 'cyan', 'cobalt', 'violet', 'magenta'];
  const SYNTH_ENGINES = [
    { id: 0, name: 'Acid Bass', shape: 'Shape', spread: 'Spread', motion: 'Motion', compact: true },
    { id: 1, name: 'Mini-3', shape: 'Osc Mix', spread: 'Detune', motion: 'Osc 3', compact: false },
    { id: 2, name: 'Juno DCO', shape: 'Pulse W', spread: 'Sub Lvl', motion: 'Chorus', compact: false },
    { id: 3, name: 'Supersaw', shape: 'Center', spread: 'Detune', motion: 'Width', compact: false },
    { id: 4, name: 'FM 2', shape: 'Ratio', spread: 'Index', motion: 'Harm.', compact: false },
    { id: 5, name: 'Wavetable', shape: 'Position', spread: 'Sub Lvl', motion: 'Scan', compact: false }
  ];

  const PAD_ICONS = {
    kick: '◉', snare: '⊕', rimshot: '╱', clap: '✦',
    lowTom: '●', midTom: '◉', hiTom: '○',
    closedHat: '⊖', openHat: '◎', crash: '✹', ride: '☀',
    cowbell: '⬠', conga: '▮', shaker: '≋', tambourine: '◌', perc: '◈'
  };

  let idSeq = 1;
  function uid(prefix = 'id') {
    if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') return crypto.randomUUID();
    return `${prefix}_${Date.now().toString(36)}_${(idSeq++).toString(36)}_${Math.random().toString(36).slice(2, 7)}`;
  }

  function makePad(id, name, shortLabel, icon, color, voiceType, overrides = {}) {
    return Object.assign({
      id, name, shortLabel, icon, color, voiceType,
      level: 0.82, pan: 0.5, tuneSemitones: 0,
      attack: 0.0, decay: 0.82,
      filterMode: 1, // 0=Off, 1=LP, 2=HP, 3=BP
      filterCutoff: 1.0, filterResonance: 0.0,
      drive: 0.0, snappy: 0.0,
      accentAmount: 0.65, delaySend: 0.0,
      chokeGroup: 0, muted: false, soloed: false
    }, overrides);
  }

  function makeDrumKit(preset = 'classic909') {
    const is808 = preset === 'classic808';
    const isLinn = preset === 'linn1982';
    const name = is808 ? 'Classic 808' : (isLinn ? 'LinnDrum 1982' : 'Classic 909');
    return {
      name,
      preset,
      globalAccentDepth: 0.65,
      flamTime: 0.4,
      pads: [
        makePad(0, 'Bass Drum', 'BD', 'kick', 'crimson', is808 ? 'kick808' : (isLinn ? 'kickLinn' : 'kick909'), { level: 0.88, decay: is808 ? 0.88 : 0.78, drive: is808 ? 0.08 : 0.14 }),
        makePad(1, 'Snare Drum', 'SD', 'snare', 'amber', is808 ? 'snare808' : (isLinn ? 'snareLinn' : 'snare909'), { level: 0.84, snappy: 0.45 }),
        makePad(2, 'Rimshot', 'RS', 'rimshot', 'gold', 'rim', { level: 0.76, pan: 0.44 }),
        makePad(3, 'Hand Clap', 'CP', 'clap', 'gold', 'clap', { level: 0.78, pan: 0.56 }),
        makePad(4, 'Low Tom', 'LT', 'lowTom', 'emerald', 'tomLow', { level: 0.76, pan: 0.35 }),
        makePad(5, 'Mid Tom', 'MT', 'midTom', 'emerald', 'tomMid', { level: 0.76, pan: 0.50 }),
        makePad(6, 'Hi Tom', 'HT', 'hiTom', 'emerald', 'tomHi', { level: 0.76, pan: 0.65 }),
        makePad(7, 'Closed Hat', 'CH', 'closedHat', 'cyan', 'hatClosed', { level: 0.78, pan: 0.56, decay: 0.32, chokeGroup: 1 }),
        makePad(8, 'Open Hat', 'OH', 'openHat', 'cyan', 'hatOpen', { level: 0.76, pan: 0.56, decay: 0.72, chokeGroup: 1 }),
        makePad(9, 'Crash', 'CR', 'crash', 'cobalt', 'crash', { level: 0.72, pan: 0.34, decay: 0.90 }),
        makePad(10, 'Ride', 'RD', 'ride', 'cobalt', 'ride', { level: 0.72, pan: 0.66, decay: 0.88 }),
        makePad(11, is808 ? 'Cowbell' : 'Perc / Bell', 'CB', 'cowbell', 'violet', 'cowbell', { level: 0.70, pan: 0.42 })
      ]
    };
  }

  function makeSynthConfig(engine = 1) {
    return {
      engine,
      waveform: 0,
      tune: 0.5, cutoff: engine === 0 ? 0.48 : 0.60, resonance: engine === 0 ? 0.62 : 0.32,
      envMod: 0.48, decay: 0.55, accent: engine === 0 ? 0.68 : 0.82,
      attack: 0.01, sustain: 0.74, release: 0.24,
      shape: 0.45, spread: 0.38, motion: 0.42,
      filterSlope: 24, resonanceScale: 1.0, waveSkew: 0.0, analogDrift: 0.0,
      filterAfterVCA: false, lfoRate: 1.0, octaveOffset: 0
    };
  }

  function makeTrackMixer(overrides = {}) {
    return Object.assign({
      volume: 0.80, pan: 0.5, muted: false, soloed: false, recordArmed: false,
      delaySend: 0.0, distOn: false, distAmount: 1.0, pcfOn: false, pcfAmount: 1.0, compOn: false, compAmount: 1.0
    }, overrides);
  }

  function blankDrumCell() {
    return { active: false, velocity: 100, accent: false, flam: false };
  }

  function makeDrumPattern(name = 'Drum Pattern', stepCount = 16) {
    return {
      id: uid('dp'),
      name,
      stepCount: Math.max(1, Math.min(STEP_CAPACITY, stepCount)),
      isTriplet: false,
      padSteps: Array.from({ length: MAX_PADS }, () => Array.from({ length: STEP_CAPACITY }, blankDrumCell))
    };
  }

  function starterDrumPattern() {
    const p = makeDrumPattern('Main Groove', 16);
    [0, 4, 8, 12].forEach(s => { p.padSteps[0][s] = { active: true, velocity: s === 0 ? 120 : 102, accent: s === 0, flam: false }; });
    p.padSteps[1][4] = { active: true, velocity: 100, accent: false, flam: false };
    p.padSteps[1][12] = { active: true, velocity: 120, accent: true, flam: false };
    p.padSteps[3][12] = { active: true, velocity: 90, accent: false, flam: false };
    for (let s = 0; s < 16; s += 2) {
      const off = s % 4 === 2;
      p.padSteps[7][s] = { active: true, velocity: off ? 112 : 76, accent: off, flam: false };
    }
    p.padSteps[8][14] = { active: true, velocity: 98, accent: false, flam: false };
    return p;
  }

  function starterMidiRegion() {
    return {
      lengthBeats: 4,
      notes: [
        { id: 1, midiNote: 36, startBeat: 0.0, durationBeats: 0.45, velocity: 0.92, isAccent: true },
        { id: 2, midiNote: 36, startBeat: 0.75, durationBeats: 0.22, velocity: 0.78, isAccent: false },
        { id: 3, midiNote: 39, startBeat: 1.0, durationBeats: 0.40, velocity: 0.85, isAccent: false },
        { id: 4, midiNote: 43, startBeat: 1.75, durationBeats: 0.22, velocity: 0.90, isAccent: true },
        { id: 5, midiNote: 36, startBeat: 2.0, durationBeats: 0.45, velocity: 0.84, isAccent: false },
        { id: 6, midiNote: 46, startBeat: 2.75, durationBeats: 0.45, velocity: 0.94, isAccent: true },
        { id: 7, midiNote: 43, startBeat: 3.5, durationBeats: 0.40, velocity: 0.80, isAccent: false }
      ]
    };
  }

  function createDefaultProject() {
    const dp = starterDrumPattern();
    const drumTrackId = uid('tr');
    const synthTrackId = uid('tr');
    const drumClipId = uid('cl');
    const synthClipId = uid('cl');
    return {
      format: 'Redbird.studio',
      version: 1,
      title: 'Neues Studio-Projekt',
      tempo: 124,
      shuffle: 0,
      beatsPerBar: 4,
      cycleEnabled: true,
      cycleStartBeat: 0,
      cycleEndBeat: 16,
      metronomeEnabled: false,
      selectedTrackID: drumTrackId,
      selectedClipID: drumClipId,
      drumPatterns: { [dp.id]: dp },
      tracks: [
        {
          id: drumTrackId,
          name: 'Drums 909',
          color: 'amber',
          kind: 'drums',
          selectedPadIndex: 0,
          drumKit: makeDrumKit('classic909'),
          mixer: makeTrackMixer({ volume: 0.82 }),
          clips: [
            { id: drumClipId, name: dp.name, startBeat: 0, durationBeats: 16, contentOffsetBeats: 0, loopEnabled: true, kind: 'drumPattern', patternID: dp.id }
          ]
        },
        {
          id: synthTrackId,
          name: 'Mini-3 Bass',
          color: 'cyan',
          kind: 'synth',
          selectedPadIndex: 0,
          synth: makeSynthConfig(1),
          mixer: makeTrackMixer({ volume: 0.78, recordArmed: true }),
          clips: [
            { id: synthClipId, name: 'Bassline', startBeat: 0, durationBeats: 16, contentOffsetBeats: 0, loopEnabled: true, kind: 'midi', midi: starterMidiRegion() }
          ]
        }
      ],
      masterFX: makeMasterFX()
    };
  }

  function makeMasterFX(overrides = {}) {
    return Object.assign({
      masterVolume: 0.82,
      masterDistOn: true,
      masterPcfOn: true,
      masterCompOn: false,
      peakProtection: 0.5,
      distEnabled: false,
      distAmount: 0.45,
      distShape: 0.5,
      pcfEnabled: false,
      pcfPattern: 0,
      pcfIsBP: false,
      pcfFreq: 0.5,
      pcfQ: 0.5,
      pcfAmt: 0.55,
      pcfDec: 0.5,
      delayEnabled: true,
      delaySteps: 3,
      delayIsTriplet: false,
      delayFeedback: 0.35,
      delayPan: 0.5,
      compEnabled: true,
      compRatio: 0.5,
      compThreshold: 0.5
    }, overrides);
  }

  function addSynthTrack(project, engine = 0, name) {
    if (project.tracks.length >= MAX_TRACKS) return null;
    const engInfo = SYNTH_ENGINES[engine] || SYNTH_ENGINES[0];
    const color = TRACK_COLORS[(project.tracks.length + 3) % TRACK_COLORS.length];
    const count = project.tracks.filter(t => t.kind === 'synth').length + 1;
    const clip = {
      id: uid('cl'), name: `${engInfo.name} MIDI`, startBeat: 0, durationBeats: 16,
      contentOffsetBeats: 0, loopEnabled: true, kind: 'midi', midi: { lengthBeats: 4, notes: [] }
    };
    const track = {
      id: uid('tr'), name: name || `${engInfo.name} ${count}`, color, kind: 'synth',
      selectedPadIndex: 0, synth: makeSynthConfig(engine), mixer: makeTrackMixer({ volume: 0.78 }), clips: [clip]
    };
    project.tracks.push(track);
    project.selectedTrackID = track.id;
    project.selectedClipID = clip.id;
    return track;
  }

  function addDrumTrack(project, preset = 'classic909', name) {
    if (project.tracks.length >= MAX_TRACKS) return null;
    const kit = makeDrumKit(preset);
    const dp = makeDrumPattern(`${kit.name} Pattern`, 16);
    project.drumPatterns[dp.id] = dp;
    const color = TRACK_COLORS[project.tracks.length % TRACK_COLORS.length];
    const clip = {
      id: uid('cl'), name: dp.name, startBeat: 0, durationBeats: 16,
      contentOffsetBeats: 0, loopEnabled: true, kind: 'drumPattern', patternID: dp.id
    };
    const track = {
      id: uid('tr'), name: name || kit.name, color, kind: 'drums',
      selectedPadIndex: 0, drumKit: kit, mixer: makeTrackMixer({ volume: 0.82 }), clips: [clip]
    };
    project.tracks.push(track);
    project.selectedTrackID = track.id;
    project.selectedClipID = clip.id;
    return track;
  }

  function validateProject(project) {
    if (!project || typeof project !== 'object') throw new Error('Ungültiges Studio-Projekt.');
    if (project.format !== 'Redbird.studio' || project.version !== 1) throw new Error('Unbekanntes Studio-Projektformat.');
    if (!Number.isFinite(project.tempo) || project.tempo < 20 || project.tempo > 240) throw new Error('Ungültiges Tempo.');
    if (!Array.isArray(project.tracks) || project.tracks.length > MAX_TRACKS) throw new Error('Ungültige Spuranzahl (max. 32).');
    for (const t of project.tracks) {
      if (!t || !['synth', 'drums'].includes(t.kind)) throw new Error('Ungültiger Spurtyp.');
      if (!Array.isArray(t.clips)) throw new Error('Ungültige Clips.');
      if (t.kind === 'drums') {
        if (!t.drumKit || !Array.isArray(t.drumKit.pads) || t.drumKit.pads.length < 1 || t.drumKit.pads.length > MAX_PADS) {
          throw new Error('Ungültiges Drum-Kit.');
        }
      }
      for (const c of t.clips) {
        if (!Number.isFinite(c.startBeat) || c.startBeat < 0 || !Number.isFinite(c.durationBeats) || c.durationBeats <= 0) {
          throw new Error('Ungültige Clip-Position oder Dauer.');
        }
        if (c.kind === 'drumPattern' && (!project.drumPatterns || !project.drumPatterns[c.patternID])) {
          throw new Error('Fehlendes Drum-Pattern.');
        }
      }
    }
    project.masterFX = makeMasterFX(project.masterFX || {});
    return project;
  }

  function quantizeMidiRegion(midi, gridBeats = 0.25, quantizeLength = true, noteIds = null) {
    if (!midi || !Array.isArray(midi.notes) || !Number.isFinite(gridBeats) || gridBeats <= 0) return midi;
    const len = Math.max(0.25, midi.lengthBeats || 4);
    const idSet = Array.isArray(noteIds) && noteIds.length ? new Set(noteIds) : null;
    for (const n of midi.notes) {
      if (idSet && !idSet.has(n.id)) continue;
      const qStart = Math.round((n.startBeat || 0) / gridBeats) * gridBeats;
      n.startBeat = Math.max(0, Math.min(Math.max(0, len - gridBeats), qStart));
      if (quantizeLength) {
        const qDur = Math.max(gridBeats, Math.round((n.durationBeats || gridBeats) / gridBeats) * gridBeats);
        n.durationBeats = Math.max(0.0625, Math.min(len - n.startBeat, qDur));
      } else {
        n.durationBeats = Math.max(0.0625, Math.min(len - n.startBeat, n.durationBeats || gridBeats));
      }
    }
    midi.notes.sort((a, b) => (a.startBeat - b.startBeat) || ((a.id || 0) - (b.id || 0)));
    return midi;
  }

  const api = {
    MAX_TRACKS, MAX_PADS, STEP_CAPACITY, TRACK_COLORS, SYNTH_ENGINES, PAD_ICONS,
    uid, makeDrumKit, makeSynthConfig, makeDrumPattern, createDefaultProject,
    addSynthTrack, addDrumTrack, quantizeMidiRegion, validateProject
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  root.RedbirdStudioModel = api;
})(typeof globalThis !== 'undefined' ? globalThis : window);
