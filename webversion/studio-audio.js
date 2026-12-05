/* Redbird Studio Mode Web Audio Engine: full multi-track Synths (6 engines) + Unified Drum Machine + Clip Scheduler. */
(function (root) {
  'use strict';

  const TAU = 2 * Math.PI;
  const hz = note => 440 * Math.pow(2, (note - 69) / 12);

  function makeDriveCurve(driveAmount) {
    const samples = 512;
    const curve = new Float32Array(samples);
    const k = 1 + driveAmount * 14;
    const norm = Math.tanh(k);
    for (let i = 0; i < samples; i++) {
      const x = (i * 2) / (samples - 1) - 1;
      curve[i] = Math.tanh(x * k) / norm;
    }
    return curve;
  }

  function makePeriodicWave(ctx, layers) {
    const real = new Float32Array(48);
    const imag = new Float32Array(48);
    for (const { type, mix, width = 0.5 } of layers) {
      if (Math.abs(mix) < 1e-4) continue;
      for (let h = 1; h < real.length; h++) {
        if (type === 'sine') {
          if (h === 1) imag[h] += mix;
        } else if (type === 'triangle') {
          if (h % 2 === 1) imag[h] += mix * 8 * (h % 4 === 1 ? 1 : -1) / (Math.PI * h) ** 2;
        } else if (type === 'sawtooth') {
          imag[h] -= mix * 2 / (Math.PI * h);
        } else {
          real[h] += mix * 2 * Math.sin(TAU * h * width) / (Math.PI * h);
          imag[h] += mix * 2 * (1 - Math.cos(TAU * h * width)) / (Math.PI * h);
        }
      }
    }
    return ctx.createPeriodicWave(real, imag);
  }

  class RedbirdStudioAudio {
    constructor(getProject, onTick) {
      this.getProject = getProject;
      this.onTick = onTick;
      this.ctx = null;
      this.playing = false;
      this.playheadBeat = 0;
      this.lastTickTime = 0;
      this.timer = null;
      this.chokeVoices = new Map();
      this.liveVoices = new Map();
      this.driveCurveCache = new Map();
    }

    driveCurve(amount) {
      const key = Math.round(Math.max(0, Math.min(1, amount)) * 40);
      if (!this.driveCurveCache.has(key)) {
        this.driveCurveCache.set(key, makeDriveCurve(key / 40));
      }
      return this.driveCurveCache.get(key);
    }

    async ready() {
      if (!this.ctx) {
        const AC = root.AudioContext || root.webkitAudioContext;
        if (!AC) throw new Error('Web Audio wird von diesem Browser nicht unterstützt.');
        this.ctx = new AC();
        this.noiseBuffer = this.ctx.createBuffer(1, this.ctx.sampleRate * 1.5, this.ctx.sampleRate);
        const ch = this.noiseBuffer.getChannelData(0);
        for (let i = 0; i < ch.length; i++) ch[i] = Math.random() * 2 - 1;

        this.masterBusIn = this.ctx.createGain();
        this.masterBusIn.gain.value = 1.0;

        // Master Distortion stage on Main Mix (bypassable via masterDistDry / masterDistWet)
        this.masterDistOut = this.ctx.createGain();
        this.masterDistDry = this.ctx.createGain();
        this.masterDistDry.gain.value = 1.0;
        this.masterDistWet = this.ctx.createGain();
        this.masterDistWet.gain.value = 0.0;
        this.masterDist = this.ctx.createWaveShaper();
        this.masterDist.curve = this.driveCurve(0.45);
        this.masterDist.oversample = '2x';

        // Master PCF (Pattern Controlled Filter) stage on Main Mix (live sweep + rhythmic steps!)
        this.masterPcfOut = this.ctx.createGain();
        this.masterPcfDry = this.ctx.createGain();
        this.masterPcfDry.gain.value = 1.0;
        this.masterPcfWet = this.ctx.createGain();
        this.masterPcfWet.gain.value = 0.0;
        this.masterPcf = this.ctx.createBiquadFilter();
        this.masterPcf.type = 'lowpass';
        this.masterPcf.frequency.value = 18000;
        this.masterPcf.Q.value = 1.0;
        this.lastPcfStep = -1;

        this.masterGain = this.ctx.createGain();
        this.masterGain.gain.value = 0.92;
        this.comp = this.ctx.createDynamicsCompressor();
        this.comp.threshold.value = -10;
        this.comp.knee.value = 10;
        this.comp.ratio.value = 3.5;
        this.masterDry = this.ctx.createGain();
        this.masterDry.gain.value = 1.0;
        this.masterCompWet = this.ctx.createGain();
        this.masterCompWet.gain.value = 0.0;

        this.delay = this.ctx.createDelay(2.0);
        this.delayFeedback = this.ctx.createGain();
        this.delayFeedback.gain.value = 0.35;
        this.delayTone = this.ctx.createBiquadFilter();
        this.delayTone.type = 'lowpass';
        this.delayTone.frequency.value = 5200;
        this.delayPanner = this.ctx.createStereoPanner();
        this.delayPanner.pan.value = 0;
        this.delayWet = this.ctx.createGain();
        this.delayWet.gain.value = 0.42;

        // Tempo Delay returns into Master Bus so Master PCF / Master Comp also shape the full Main Mix
        this.delay.connect(this.delayTone);
        this.delayTone.connect(this.delayFeedback);
        this.delayFeedback.connect(this.delay);
        this.delayTone.connect(this.delayPanner);
        this.delayPanner.connect(this.delayWet);
        this.delayWet.connect(this.masterBusIn);

        // Main Mix chain: masterBusIn -> Master Dist -> Master PCF -> Master Comp -> masterGain -> destination
        this.masterBusIn.connect(this.masterDistDry);
        this.masterDistDry.connect(this.masterDistOut);
        this.masterBusIn.connect(this.masterDist);
        this.masterDist.connect(this.masterDistWet);
        this.masterDistWet.connect(this.masterDistOut);

        this.masterDistOut.connect(this.masterPcfDry);
        this.masterPcfDry.connect(this.masterPcfOut);
        this.masterDistOut.connect(this.masterPcf);
        this.masterPcf.connect(this.masterPcfWet);
        this.masterPcfWet.connect(this.masterPcfOut);

        this.masterPcfOut.connect(this.masterDry);
        this.masterDry.connect(this.masterGain);
        this.masterPcfOut.connect(this.comp);
        this.comp.connect(this.masterCompWet);
        this.masterCompWet.connect(this.masterGain);

        this.masterGain.connect(this.ctx.destination);
        this.updateMasterFX();
      }
      if (this.ctx.state === 'suspended') await this.ctx.resume();
    }

    updateMasterFX(triggerPcfStep = null) {
      if (!this.ctx) return;
      const project = this.getProject();
      const fx = project?.masterFX || {};
      const now = this.ctx.currentTime;
      if (this.masterGain) {
        this.masterGain.gain.setTargetAtTime((fx.masterVolume ?? 0.82) * 1.08, now, 0.015);
      }
      if (this.masterDist && this.masterDistDry && this.masterDistWet) {
        const useMasterDist = !!(fx.distEnabled && (fx.masterDistOn ?? true));
        const amt = Math.max(0.05, Math.min(1, (fx.distAmount ?? 0.45) * 0.8 + (fx.distShape ?? 0.5) * 0.35));
        this.masterDist.curve = this.driveCurve(amt);
        this.masterDistDry.gain.setTargetAtTime(useMasterDist ? 0.0 : 1.0, now, 0.015);
        this.masterDistWet.gain.setTargetAtTime(useMasterDist ? 0.92 : 0.0, now, 0.015);
      }
      if (this.masterPcf && this.masterPcfDry && this.masterPcfWet) {
        const useMasterPcf = !!(fx.pcfEnabled && (fx.masterPcfOn ?? true));
        this.masterPcf.type = fx.pcfIsBP ? 'bandpass' : 'lowpass';
        this.masterPcf.Q.setTargetAtTime(0.75 + (fx.pcfQ ?? 0.5) * 14.5, now, 0.015);
        const baseHz = Math.min(18000, Math.max(55, 70 * Math.pow(210, Math.max(0, Math.min(1, fx.pcfFreq ?? 0.5)))));
        if (useMasterPcf && triggerPcfStep !== null) {
          const pat = (fx.pcfPattern || 0) + 1;
          const patPulse = ((triggerPcfStep * pat + pat * 3) % 7) / 6;
          const modHz = Math.min(18500, Math.max(60, baseHz * Math.pow(2, (fx.pcfAmt ?? 0.55) * 4.4 * patPulse)));
          const decSec = 0.04 + (fx.pcfDec ?? 0.5) * 0.45;
          this.masterPcf.frequency.cancelScheduledValues(now);
          this.masterPcf.frequency.setValueAtTime(modHz, now);
          this.masterPcf.frequency.exponentialRampToValueAtTime(baseHz, now + decSec);
        } else if (useMasterPcf) {
          this.masterPcf.frequency.setTargetAtTime(baseHz, now, 0.015);
        } else {
          this.masterPcf.frequency.setTargetAtTime(18500, now, 0.015);
        }
        this.masterPcfDry.gain.setTargetAtTime(useMasterPcf ? 0.0 : 1.0, now, 0.015);
        this.masterPcfWet.gain.setTargetAtTime(useMasterPcf ? 1.0 : 0.0, now, 0.015);
      }
      if (this.delay) {
        const stepSec = (fx.delayIsTriplet ? (10 / Math.max(20, project?.tempo || 124)) : (15 / Math.max(20, project?.tempo || 124)));
        this.delay.delayTime.setTargetAtTime(Math.min(1.9, stepSec * (fx.delaySteps || 3)), now, 0.02);
        this.delayFeedback.gain.setTargetAtTime(fx.delayEnabled ? Math.min(0.88, fx.delayFeedback ?? 0.35) : 0, now, 0.02);
        this.delayWet.gain.setTargetAtTime(fx.delayEnabled ? 0.55 : 0, now, 0.02);
        if (this.delayPanner) this.delayPanner.pan.setTargetAtTime(((fx.delayPan ?? 0.5) - 0.5) * 2, now, 0.02);
      }
      if (this.comp && this.masterDry && this.masterCompWet) {
        const useMasterComp = !!(fx.compEnabled && fx.masterCompOn);
        const threshDb = -36 + (1 - (fx.compThreshold ?? 0.5)) * 30;
        const ratio = 1.5 + (fx.compRatio ?? 0.5) * 14;
        this.comp.threshold.setTargetAtTime(threshDb, now, 0.02);
        this.comp.ratio.setTargetAtTime(ratio, now, 0.02);
        this.masterDry.gain.setTargetAtTime(useMasterComp ? 0.0 : 1.0, now, 0.02);
        this.masterCompWet.gain.setTargetAtTime(useMasterComp ? 1.15 : 0.0, now, 0.02);
      }
    }

    /// Routes a voice output through the track's active Insert Effects (DIST -> PCF -> COMP) with wet/dry mix.
    routeTrackOutput(track, sourceNode, when) {
      const c = this.ctx;
      const fx = this.getProject()?.masterFX || {};
      const m = track?.mixer || {};
      let node = sourceNode;

      // 1. Distortion Insert
      if (fx.distEnabled && m.distOn && (m.distAmount ?? 1) > 0.01) {
        const mix = Math.max(0, Math.min(1, m.distAmount ?? 1));
        const amt = Math.max(0.05, Math.min(1, (fx.distAmount ?? 0.45) * 0.8 + (fx.distShape ?? 0.5) * 0.35));
        const shaper = c.createWaveShaper();
        shaper.curve = this.driveCurve(amt);
        shaper.oversample = '2x';
        const out = c.createGain();
        const dry = c.createGain(); dry.gain.setValueAtTime(1 - mix, when);
        const wet = c.createGain(); wet.gain.setValueAtTime(mix, when);
        node.connect(dry); dry.connect(out);
        node.connect(shaper); shaper.connect(wet); wet.connect(out);
        node = out;
      }

      // 2. Pattern Controlled Filter (PCF) Insert
      if (fx.pcfEnabled && m.pcfOn && (m.pcfAmount ?? 1) > 0.01) {
        const mix = Math.max(0, Math.min(1, m.pcfAmount ?? 1));
        const pcf = c.createBiquadFilter();
        pcf.type = fx.pcfIsBP ? 'bandpass' : 'lowpass';
        const stepIdx = Math.floor(Math.max(0, this.playheadBeat) * 4) % 16;
        const pat = (fx.pcfPattern || 0) + 1;
        // Rhythmic pattern accent modulation deterministic per pattern 1..55 & step 0..15
        const patPulse = ((stepIdx * pat + pat * 3) % 7) / 6;
        const baseHz = 90 * Math.pow(160, Math.max(0, Math.min(1, fx.pcfFreq ?? 0.5)));
        const modHz = Math.min(18500, baseHz * Math.pow(2, (fx.pcfAmt ?? 0.5) * 4.2 * patPulse));
        const decSec = 0.04 + (fx.pcfDec ?? 0.5) * 0.42;
        pcf.Q.setValueAtTime(0.8 + (fx.pcfQ ?? 0.5) * 14, when);
        pcf.frequency.setValueAtTime(modHz, when);
        pcf.frequency.exponentialRampToValueAtTime(Math.max(60, baseHz), when + decSec);
        const out = c.createGain();
        const dry = c.createGain(); dry.gain.setValueAtTime(1 - mix, when);
        const wet = c.createGain(); wet.gain.setValueAtTime(mix, when);
        node.connect(dry); dry.connect(out);
        node.connect(pcf); pcf.connect(wet); wet.connect(out);
        node = out;
      }

      // 3. Channel Compressor Insert
      if (fx.compEnabled && m.compOn && (m.compAmount ?? 1) > 0.01) {
        const mix = Math.max(0, Math.min(1, m.compAmount ?? 1));
        const cmp = c.createDynamicsCompressor();
        cmp.threshold.setValueAtTime(-36 + (1 - (fx.compThreshold ?? 0.5)) * 30, when);
        cmp.ratio.setValueAtTime(1.5 + (fx.compRatio ?? 0.5) * 14, when);
        const out = c.createGain();
        const dry = c.createGain(); dry.gain.setValueAtTime(1 - mix, when);
        const wet = c.createGain(); wet.gain.setValueAtTime(mix * 1.12, when);
        node.connect(dry); dry.connect(out);
        node.connect(cmp); cmp.connect(wet); wet.connect(out);
        node = out;
      }

      node.connect(this.masterBusIn || this.masterGain);
    }

    async start() {
      await this.ready();
      if (this.playing) return;
      this.playing = true;
      this.lastTickTime = this.ctx.currentTime;
      this.prevBeat = this.playheadBeat - 1e-5;
      this.timer = setInterval(() => this.tick(), 22);
    }

    stop() {
      this.playing = false;
      if (this.timer) { clearInterval(this.timer); this.timer = null; }
      this.stopAllLive();
    }

    seek(beat) {
      this.playheadBeat = Math.max(0, beat);
      this.prevBeat = this.playheadBeat - 1e-5;
      if (this.onTick) this.onTick(this.playheadBeat);
    }

    /// Immediately updates sounding live synth voices when user moves knobs.
    updateLiveParams(track) {
      if (!this.ctx || !track || track.kind !== 'synth' || !track.synth) return;
      const now = this.ctx.currentTime;
      const s = track.synth;
      const baseCut = Math.min(18000, 60 * Math.pow(260, Math.max(0, Math.min(1, s.cutoff))));
      const q = 0.7 + s.resonance * 15 * (s.resonanceScale ?? 1);
      for (const [key, voice] of this.liveVoices) {
        if (!key.startsWith(`${track.id}:`)) continue;
        voice.filters.forEach(f => {
          f.frequency.setTargetAtTime(baseCut, now, 0.015);
          f.Q.setTargetAtTime(q, now, 0.015);
        });
        const baseFreq = hz(voice.midiNote + (s.tune - 0.5) * 24);
        voice.pitchedOscs.forEach(({ osc, ratio }) => {
          osc.frequency.setTargetAtTime(baseFreq * ratio, now, 0.015);
        });
      }
    }

    tick() {
      if (!this.playing || !this.ctx) return;
      const project = this.getProject();
      const now = this.ctx.currentTime;
      const dt = Math.min(0.12, Math.max(0, now - this.lastTickTime));
      this.lastTickTime = now;
      const beatsPerSec = (project.tempo || 124) / 60;
      const deltaBeats = dt * beatsPerSec;

      const step16 = Math.floor(Math.max(0, this.playheadBeat) * 4) % 16;
      if (step16 !== this.lastPcfStep) {
        this.lastPcfStep = step16;
        this.updateMasterFX(step16);
      } else {
        this.updateMasterFX();
      }

      const startBeat = this.playheadBeat;
      const endBeat = startBeat + deltaBeats;

      if (project.cycleEnabled && startBeat < project.cycleEndBeat && endBeat >= project.cycleEndBeat) {
        this.scheduleWindow(project, this.prevBeat, project.cycleEndBeat, now, beatsPerSec);
        const rem = endBeat - project.cycleEndBeat;
        this.playheadBeat = project.cycleStartBeat + rem;
        this.prevBeat = project.cycleStartBeat - 1e-5;
        if (rem > 0) {
          this.scheduleWindow(project, this.prevBeat, this.playheadBeat, now + (project.cycleEndBeat - startBeat) / beatsPerSec, beatsPerSec);
          this.prevBeat = this.playheadBeat;
        }
      } else {
        this.scheduleWindow(project, this.prevBeat, endBeat, now, beatsPerSec);
        this.playheadBeat = endBeat;
        this.prevBeat = endBeat;
      }

      if (this.onTick) this.onTick(this.playheadBeat);
    }

    scheduleWindow(project, prevBeat, currBeat, baseTime, beatsPerSec) {
      if (project.metronomeEnabled) {
        const pIdx = Math.floor(prevBeat), cIdx = Math.floor(currBeat);
        if (cIdx > pIdx && cIdx >= 0) {
          const when = baseTime + Math.max(0, (cIdx - prevBeat) / beatsPerSec);
          this.triggerMetronome(when, cIdx % (project.beatsPerBar || 4) === 0);
        }
      }

      const anySolo = project.tracks.some(t => t.mixer?.soloed);
      for (const track of project.tracks) {
        const audible = anySolo ? Boolean(track.mixer?.soloed) : !track.mixer?.muted;
        if (!audible) continue;
        for (const clip of track.clips) {
          const clipEnd = clip.startBeat + clip.durationBeats;
          if (clipEnd <= prevBeat || clip.startBeat > currBeat) continue;
          const winStart = Math.max(prevBeat, clip.startBeat - 1e-6);
          const winEnd = Math.min(currBeat, clipEnd);
          if (winEnd <= winStart) continue;

          if (clip.kind === 'drumPattern') {
            const pat = project.drumPatterns[clip.patternID];
            if (pat) this.scheduleDrumClip(track, clip, pat, winStart, winEnd, baseTime, beatsPerSec, project.shuffle || 0);
          } else if (clip.kind === 'midi' && clip.midi) {
            this.scheduleMidiClip(track, clip, clip.midi, winStart, winEnd, baseTime, beatsPerSec);
          }
        }
      }
    }

    scheduleDrumClip(track, clip, pat, winStart, winEnd, baseTime, beatsPerSec, shuffle) {
      const stepDur = pat.isTriplet ? (1 / 6) : 0.25;
      const loopLen = Math.max(stepDur, pat.stepCount * stepDur);
      const relStart = Math.max(-1e-6, winStart - clip.startBeat) + (clip.contentOffsetBeats || 0);
      const relEnd = Math.max(0, winEnd - clip.startBeat) + (clip.contentOffsetBeats || 0);
      const firstIter = Math.max(0, Math.floor(Math.max(0, relStart) / loopLen));
      const lastIter = clip.loopEnabled ? Math.floor(relEnd / loopLen) : 0;

      for (let iter = firstIter; iter <= Math.max(firstIter, lastIter); iter++) {
        const iterBase = iter * loopLen;
        for (let s = 0; s < pat.stepCount; s++) {
          const shufOff = (!pat.isTriplet && shuffle > 0.001 && (s & 1) === 1) ? shuffle * stepDur * 0.33 : 0;
          const pos = iterBase + s * stepDur + shufOff;
          if (pos > relStart && pos <= relEnd) {
            const absBeat = clip.startBeat + (pos - (clip.contentOffsetBeats || 0));
            if (absBeat >= clip.startBeat + clip.durationBeats) continue;
            const when = baseTime + Math.max(0, (absBeat - winStart) / beatsPerSec);
            const pads = track.drumKit?.pads || [];
            const anyPadSolo = pads.some(p => p.soloed);
            for (let p = 0; p < pads.length; p++) {
              const cell = pat.padSteps[p]?.[s];
              if (!cell || !cell.active) continue;
              const pad = pads[p];
              if (anyPadSolo ? !pad.soloed : pad.muted) continue;
              this.triggerDrumPad(track, pad, cell.velocity / 127, Boolean(cell.accent), Boolean(cell.flam), when);
            }
          }
        }
      }
    }

    scheduleMidiClip(track, clip, midi, winStart, winEnd, baseTime, beatsPerSec) {
      const loopLen = Math.max(0.25, midi.lengthBeats || 4);
      const relStart = Math.max(-1e-6, winStart - clip.startBeat) + (clip.contentOffsetBeats || 0);
      const relEnd = Math.max(0, winEnd - clip.startBeat) + (clip.contentOffsetBeats || 0);
      const firstIter = Math.max(0, Math.floor(Math.max(0, relStart) / loopLen));
      const lastIter = clip.loopEnabled ? Math.floor(relEnd / loopLen) : 0;

      for (let iter = firstIter; iter <= Math.max(firstIter, lastIter); iter++) {
        const iterBase = iter * loopLen;
        for (const note of midi.notes) {
          const onset = iterBase + note.startBeat;
          if (onset > relStart && onset <= relEnd) {
            const absBeat = clip.startBeat + (onset - (clip.contentOffsetBeats || 0));
            if (absBeat >= clip.startBeat + clip.durationBeats) continue;
            const when = baseTime + Math.max(0, (absBeat - winStart) / beatsPerSec);
            const durSec = Math.max(0.03, (note.durationBeats || 0.25) / beatsPerSec);
            this.triggerSynthNote(track, note.midiNote, note.velocity ?? 0.85, Boolean(note.isAccent), when, durSec);
          }
        }
      }
    }

    triggerMetronome(when, downbeat) {
      if (!this.ctx) return;
      const osc = this.ctx.createOscillator();
      const g = this.ctx.createGain();
      osc.type = 'sine';
      osc.frequency.setValueAtTime(downbeat ? 1760 : 1175, when);
      g.gain.setValueAtTime(downbeat ? 0.3 : 0.2, when);
      g.gain.exponentialRampToValueAtTime(0.0001, when + 0.04);
      osc.connect(g); g.connect(this.masterGain);
      osc.start(when); osc.stop(when + 0.045);
    }

    async auditionDrumPad(track, pad, accent = false, flam = false) {
      await this.ready();
      this.triggerDrumPad(track, pad, 0.92, accent, flam, this.ctx.currentTime);
    }

    async auditionSynthNote(track, midiNote, accent = false, durationSec = 0.30) {
      await this.ready();
      this.triggerSynthNote(track, midiNote, 0.90, accent, this.ctx.currentTime, durationSec);
    }

    async liveNoteOn(track, midiNote) {
      await this.ready();
      const key = `${track.id}:${midiNote}`;
      if (this.liveVoices.has(key)) return;
      const voice = this.triggerSynthNote(track, midiNote, 0.90, false, this.ctx.currentTime, null);
      if (voice) this.liveVoices.set(key, voice);
    }

    liveNoteOff(track, midiNote) {
      const key = `${track.id}:${midiNote}`;
      const voice = this.liveVoices.get(key);
      if (!voice || !this.ctx) return;
      this.liveVoices.delete(key);
      const now = this.ctx.currentTime;
      const rel = Math.max(0.02, 0.01 + (track.synth?.release ?? 0.2) * 0.7);
      voice.amp.gain.cancelScheduledValues(now);
      voice.amp.gain.setTargetAtTime(0.0001, now, rel * 0.32);
      voice.oscs.forEach(o => { try { o.stop(now + rel + 0.06); } catch (_) {} });
    }

    stopAllLive() {
      for (const [, voice] of this.liveVoices) {
        voice.oscs.forEach(o => { try { o.stop(); } catch (_) {} });
      }
      this.liveVoices.clear();
    }

    triggerSynthNote(track, midiNote, velocity, accent, when, durationSec) {
      if (!this.ctx || !track.synth) return null;
      const c = this.ctx;
      const s = track.synth;
      const engineLevel = s.engine === 0 ? 0.88 : s.accent;
      const level = engineLevel * (track.mixer?.volume ?? 0.8) * 0.52;
      if (level <= 0.0005) return null;

      // Subtle analog drift per note
      const driftCents = (s.analogDrift || 0) * (Math.random() * 2 - 1) * 16;
      const baseFreq = hz(midiNote + (s.tune - 0.5) * 24) * Math.pow(2, driftCents / 1200);

      // 12 dB (1 stage) or 24 dB (2 cascaded stages) resonant lowpass filter
      const use24dB = (s.filterSlope ?? 24) >= 18;
      const filter1 = c.createBiquadFilter();
      filter1.type = 'lowpass';
      const filters = [filter1];
      let filterOut = filter1;
      if (use24dB) {
        const filter2 = c.createBiquadFilter();
        filter2.type = 'lowpass';
        filter1.connect(filter2);
        filters.push(filter2);
        filterOut = filter2;
      }

      const accBoost = accent ? (s.engine === 0 ? (0.30 + s.accent * 0.50) : 0.28) : 0;
      const baseCut = Math.min(18000, 60 * Math.pow(260, Math.min(1, s.cutoff + accBoost * 0.25)));
      const envSpan = (s.envMod + accBoost * 0.8) * 4.8;
      const peakCut = Math.min(19000, Math.max(baseCut, baseCut * Math.pow(2, envSpan)));
      const qVal = (0.7 + s.resonance * 15 * (s.resonanceScale ?? 1)) * (use24dB ? 0.72 : 1.0);
      const envDecaySec = 0.035 + s.decay * s.decay * 1.1;

      filters.forEach(f => {
        f.Q.setValueAtTime(qVal, when);
        f.frequency.setValueAtTime(peakCut, when);
        f.frequency.exponentialRampToValueAtTime(Math.max(40, baseCut), when + envDecaySec);
      });

      const amp = c.createGain();
      const atk = s.engine === 0 ? 0.003 : (0.002 + s.attack * s.attack * 0.75);
      const dec = 0.03 + s.decay * s.decay * 0.95;
      const sus = s.engine === 0 ? 0.45 : Math.max(0.02, s.sustain);
      const peakGain = level * velocity * (accent ? 1.32 : 1.0);
      amp.gain.setValueAtTime(0.0001, when);
      amp.gain.linearRampToValueAtTime(peakGain, when + atk);
      amp.gain.exponentialRampToValueAtTime(Math.max(0.0002, peakGain * sus), when + atk + dec);

      const panner = c.createStereoPanner();
      panner.pan.setValueAtTime(((track.mixer?.pan ?? 0.5) - 0.5) * 2, when);

      filterOut.connect(amp);
      amp.connect(panner);
      this.routeTrackOutput(track, panner, when);

      // Juno DCO stereo modulated chorus (controlled by s.motion & s.lfoRate)
      const oscs = [];
      const pitchedOscs = [];
      if (s.engine === 2 && (s.motion || 0) > 0.02) {
        const wet = c.createGain();
        wet.gain.setValueAtTime(s.motion * 0.55, when);
        this.routeTrackOutput(track, wet, when);
        const lfo = c.createOscillator();
        lfo.type = 'triangle';
        lfo.frequency.setValueAtTime((0.2 + s.motion * 1.5) * (s.lfoRate || 1), when);
        lfo.start(when);
        oscs.push(lfo);
        for (const side of [-1, 1]) {
          const dly = c.createDelay(0.03);
          const depth = c.createGain();
          const cPan = c.createStereoPanner();
          dly.delayTime.setValueAtTime(0.009, when);
          depth.gain.setValueAtTime(side * 0.0028, when);
          cPan.pan.setValueAtTime(side * 0.85, when);
          lfo.connect(depth);
          depth.connect(dly.delayTime);
          amp.connect(dly);
          dly.connect(cPan);
          cPan.connect(wet);
        }
      }

      if ((track.mixer?.delaySend ?? 0) > 0.01) {
        const send = c.createGain();
        send.gain.value = track.mixer.delaySend * 0.75;
        panner.connect(send);
        send.connect(this.delay);
      }

      const addOsc = (wave, ratio = 1, detune = 0, gainVal = 1, oscPan = 0) => {
        const osc = c.createOscillator();
        const g = c.createGain();
        if (typeof wave === 'string') osc.type = wave;
        else osc.setPeriodicWave(wave);
        osc.frequency.setValueAtTime(baseFreq * ratio, when);
        osc.detune.setValueAtTime(detune, when);
        g.gain.setValueAtTime(gainVal, when);
        osc.connect(g);
        if (Math.abs(oscPan) > 0.01) {
          const op = c.createStereoPanner();
          op.pan.setValueAtTime(Math.max(-1, Math.min(1, oscPan)), when);
          g.connect(op);
          op.connect(filter1);
        } else {
          g.connect(filter1);
        }
        osc.start(when);
        oscs.push(osc);
        pitchedOscs.push({ osc, ratio });
        return osc;
      };

      if (s.engine === 0) {
        addOsc(s.waveform === 1 ? 'square' : 'sawtooth', 1, 0, 1.0);
      } else if (s.engine === 1) { // Mini-3: smooth saw/pulse mix + detune + osc3 sub
        const wave = makePeriodicWave(c, [
          { type: 'sawtooth', mix: 1 - s.shape },
          { type: 'pulse', mix: s.shape, width: 0.22 }
        ]);
        const detune = s.spread * 26;
        addOsc(wave, 1, -detune, 0.52);
        addOsc(wave, 1, detune, 0.52);
        addOsc(wave, 0.5, detune * 0.2, 0.1 + s.motion * 0.75);
      } else if (s.engine === 2) { // Juno DCO: PWM pulse + saw + sub + stereo chorus
        const wave = makePeriodicWave(c, [
          { type: 'sawtooth', mix: 0.5 },
          { type: 'pulse', mix: 0.5, width: 0.1 + 0.8 * s.shape }
        ]);
        addOsc(wave, 1, 0, 0.85);
        addOsc('square', 0.5, 0, s.spread * 0.72);
      } else if (s.engine === 3) { // Supersaw: 7 saws with center mix (shape), detune (spread) & stereo width (motion)
        const offsets = [0, -0.18, 0.19, -0.58, 0.57, -1, 1];
        const spread = 6 + s.spread * 42;
        const centerGain = 0.22 + s.shape * 0.48;
        const sideGain = 0.34 - s.shape * 0.16;
        offsets.forEach(off => {
          addOsc('sawtooth', 1, off * spread, off === 0 ? centerGain : sideGain, off * (s.motion || 0) * 0.9);
        });
      } else if (s.engine === 4) { // FM 2: ratio (shape), index (spread), harmonics (motion)
        const carrier = addOsc('sine', 1, 0, 0.95);
        const ratio = 1 + Math.min(7, Math.floor(s.shape * 8));
        const mod = c.createOscillator();
        const modGain = c.createGain();
        mod.type = s.motion > 0.35 ? 'triangle' : 'sine';
        mod.frequency.setValueAtTime(baseFreq * ratio, when);
        const idxPeak = baseFreq * s.spread * (2.5 + s.motion * 3.5);
        modGain.gain.setValueAtTime(Math.max(0.5, idxPeak), when);
        modGain.gain.exponentialRampToValueAtTime(Math.max(0.5, idxPeak * 0.18), when + envDecaySec);
        mod.connect(modGain);
        modGain.connect(carrier.frequency);
        mod.start(when);
        oscs.push(mod);
        if (s.motion > 0.05) {
          addOsc('sine', 2, 0, s.motion * 0.32);
        }
      } else { // Wavetable: continuous morph Sine->Tri->Square->Saw + Sub + LFO timbre scan
        const pos = Math.max(0, Math.min(1, s.shape)) * 3;
        const idx = Math.min(2, Math.floor(pos));
        const frac = pos - idx;
        const types = ['sine', 'triangle', 'pulse', 'sawtooth'];
        const wave = makePeriodicWave(c, [
          { type: types[idx], mix: 1 - frac, width: 0.5 },
          { type: types[idx + 1], mix: frac, width: 0.5 }
        ]);
        addOsc(wave, 1, 0, 0.85);
        addOsc('sine', 0.5, 0, s.spread * 0.65);
        if ((s.motion || 0) > 0.02) {
          const lfo = c.createOscillator();
          const lfoGain = c.createGain();
          lfo.type = 'sine';
          lfo.frequency.setValueAtTime((0.35 + s.motion * 2.5) * (s.lfoRate || 1), when);
          lfoGain.gain.setValueAtTime(baseCut * s.motion * 0.9, when);
          lfo.connect(lfoGain);
          lfoGain.connect(filter1.frequency);
          lfo.start(when);
          oscs.push(lfo);
        }
      }

      if (durationSec !== null) {
        const rel = s.engine === 0 ? 0.045 : (0.015 + s.release * s.release * 1.1);
        const end = when + durationSec;
        amp.gain.setTargetAtTime(0.0001, end, rel * 0.32);
        oscs.forEach(o => o.stop(end + rel + 0.08));
      }
      return { oscs, pitchedOscs, filters, amp, midiNote };
    }

    triggerDrumPad(track, pad, velocity, accent, flam, when) {
      if (!this.ctx) return;
      this.spawnDrumVoice(track, pad, velocity, accent, when);
      if (flam) {
        const flamSec = 0.012 + (track.drumKit?.flamTime ?? 0.4) * 0.052;
        this.spawnDrumVoice(track, pad, Math.max(0.1, velocity * 0.78), accent, when + flamSec);
      }
    }

    spawnDrumVoice(track, pad, velocity, accent, when) {
      const c = this.ctx;
      // Choke group handling
      if (pad.chokeGroup > 0) {
        const key = `${track.id}:${pad.chokeGroup}`;
        const activeSet = this.chokeVoices.get(key);
        if (activeSet) {
          for (const v of activeSet) {
            try {
              v.gain.cancelScheduledValues(when);
              v.gain.setTargetAtTime(0.0001, when, 0.003);
            } catch (_) {}
          }
          activeSet.clear();
        }
      }

      const accEff = accent ? (pad.accentAmount ?? 0.65) * (track.drumKit?.globalAccentDepth ?? 0.65) : 0;
      const pitchMul = Math.pow(2, ((pad.tuneSemitones || 0) + accEff * 0.45) / 12);
      const gainLevel = velocity * (1 + accEff * 0.85) * (pad.level ?? 0.82) * (track.mixer?.volume ?? 0.8) * 0.78;
      if (gainLevel <= 0.0005) return;

      // Unified per-pad signal chain: Voice -> VCA (Attack/Decay) -> Multimode Filter -> Drive WaveShaper -> Pan -> Master/Delay
      const voiceBus = c.createGain();
      const vca = c.createGain();
      const atkSec = 0.001 + (pad.attack || 0) * (pad.attack || 0) * 0.08;
      const decNorm = Math.max(0.02, Math.min(1, pad.decay ?? 0.82));
      const decSec = 0.04 + decNorm * decNorm * 1.15;

      vca.gain.setValueAtTime(0.0001, when);
      vca.gain.linearRampToValueAtTime(gainLevel, when + atkSec);
      vca.gain.exponentialRampToValueAtTime(0.0001, when + atkSec + decSec);

      let chainNode = vca;
      voiceBus.connect(vca);

      // Per-pad Multimode Filter (0=Off, 1=LP, 2=HP, 3=BP)
      const fMode = pad.filterMode ?? 1;
      const effCut = Math.max(0, Math.min(1, (pad.filterCutoff ?? 1.0) + accEff * 0.22));
      const fRes = Math.max(0, Math.min(1, pad.filterResonance || 0));
      const filterBypassed = (fMode === 0) || (fMode === 1 && effCut >= 0.985 && fRes <= 0.01);
      if (!filterBypassed) {
        const filter = c.createBiquadFilter();
        filter.type = fMode === 2 ? 'highpass' : (fMode === 3 ? 'bandpass' : 'lowpass');
        const cutHz = Math.min(18500, Math.max(40, 40 * Math.pow(450, effCut)));
        filter.frequency.setValueAtTime(cutHz, when);
        filter.Q.setValueAtTime(0.7 + fRes * 13, when);
        chainNode.connect(filter);
        chainNode = filter;
      }

      // Per-pad real WaveShaper Drive saturation (active on EVERY pad!)
      const effDrive = Math.max(0, Math.min(1, (pad.drive || 0) + accEff * 0.2));
      if (effDrive > 0.01) {
        const shaper = c.createWaveShaper();
        shaper.curve = this.driveCurve(effDrive);
        shaper.oversample = '2x';
        chainNode.connect(shaper);
        chainNode = shaper;
      }

      const panner = c.createStereoPanner();
      panner.pan.setValueAtTime(((pad.pan ?? 0.5) - 0.5) * 2, when);
      chainNode.connect(panner);
      this.routeTrackOutput(track, panner, when);

      const totalDelaySend = Math.min(1, (pad.delaySend || 0) + (track.mixer?.delaySend || 0));
      if (totalDelaySend > 0.01) {
        const send = c.createGain();
        send.gain.value = totalDelaySend * 0.7;
        panner.connect(send);
        send.connect(this.delay);
      }

      if (pad.chokeGroup > 0) {
        const key = `${track.id}:${pad.chokeGroup}`;
        if (!this.chokeVoices.has(key)) this.chokeVoices.set(key, new Set());
        this.chokeVoices.get(key).add({ gain: vca.gain });
      }

      const stopAt = when + atkSec + decSec + 0.06;

      // Per-pad universal Snappy transient burst (works on EVERY pad!)
      const effSnappy = Math.max(0, Math.min(1, (pad.snappy || 0) + accEff * 0.15 * (pad.snappy || 0)));
      if (effSnappy > 0.01) {
        const snapNoise = c.createBufferSource();
        snapNoise.buffer = this.noiseBuffer;
        const hp = c.createBiquadFilter();
        hp.type = 'highpass';
        hp.frequency.setValueAtTime(2200 * pitchMul, when);
        const sg = c.createGain();
        sg.gain.setValueAtTime(effSnappy * 0.85, when);
        sg.gain.exponentialRampToValueAtTime(0.0001, when + 0.045 + decNorm * 0.09);
        snapNoise.connect(hp); hp.connect(sg); sg.connect(voiceBus);
        snapNoise.start(when); snapNoise.stop(Math.min(stopAt, when + 0.16));
      }

      // Pad voice core synthesis
      const vt = pad.voiceType || 'kick909';
      if (vt.startsWith('kick')) {
        const osc = c.createOscillator();
        osc.type = 'sine';
        const fStart = (vt === 'kick808' ? 135 : (vt === 'kickLinn' ? 165 : 195)) * pitchMul;
        const fEnd = (vt === 'kick808' ? 42 : 49) * pitchMul;
        osc.frequency.setValueAtTime(fStart, when);
        osc.frequency.exponentialRampToValueAtTime(Math.max(24, fEnd), when + 0.05);
        osc.connect(voiceBus);
        osc.start(when); osc.stop(stopAt);
      } else if (vt.startsWith('snare') || vt === 'clap') {
        const noise = c.createBufferSource();
        noise.buffer = this.noiseBuffer;
        const bp = c.createBiquadFilter();
        bp.type = vt === 'clap' ? 'bandpass' : 'highpass';
        bp.frequency.setValueAtTime((vt === 'clap' ? 1350 : 1100) * pitchMul, when);
        const ng = c.createGain();
        ng.gain.setValueAtTime(0.75, when);
        noise.connect(bp); bp.connect(ng); ng.connect(voiceBus);
        noise.start(when); noise.stop(stopAt);

        if (vt.startsWith('snare')) {
          const body = c.createOscillator();
          body.type = 'triangle';
          body.frequency.setValueAtTime(205 * pitchMul, when);
          body.frequency.exponentialRampToValueAtTime(125 * pitchMul, when + 0.045);
          const bg = c.createGain();
          bg.gain.setValueAtTime(0.85, when);
          bg.gain.exponentialRampToValueAtTime(0.001, when + 0.11);
          body.connect(bg); bg.connect(voiceBus);
          body.start(when); body.stop(stopAt);
        }
      } else if (vt.startsWith('hat') || vt === 'crash' || vt === 'ride') {
        const noise = c.createBufferSource();
        noise.buffer = this.noiseBuffer;
        const hp = c.createBiquadFilter();
        hp.type = 'highpass';
        hp.frequency.setValueAtTime((vt === 'ride' ? 5000 : (vt === 'crash' ? 3600 : 6500)) * pitchMul, when);
        const g = c.createGain();
        g.gain.setValueAtTime(0.72, when);
        noise.connect(hp); hp.connect(g); g.connect(voiceBus);
        noise.start(when); noise.stop(stopAt);
      } else if (vt.startsWith('tom')) {
        const osc = c.createOscillator();
        osc.type = 'sine';
        const base = (vt === 'tomLow' ? 95 : (vt === 'tomMid' ? 142 : 198)) * pitchMul;
        osc.frequency.setValueAtTime(base * 1.5, when);
        osc.frequency.exponentialRampToValueAtTime(base, when + 0.055);
        osc.connect(voiceBus);
        osc.start(when); osc.stop(stopAt);
      } else if (vt === 'cowbell') {
        // Authentic TR-808 dual-square cowbell (540 Hz + 800 Hz) through resonant bandpass
        const osc1 = c.createOscillator();
        const osc2 = c.createOscillator();
        osc1.type = 'square';
        osc2.type = 'square';
        osc1.frequency.setValueAtTime(540 * pitchMul, when);
        osc2.frequency.setValueAtTime(800 * pitchMul, when);
        const bp = c.createBiquadFilter();
        bp.type = 'bandpass';
        bp.frequency.setValueAtTime(920 * pitchMul, when);
        bp.Q.setValueAtTime(2.4, when);
        const cbGain = c.createGain();
        cbGain.gain.setValueAtTime(1.15, when);
        osc1.connect(bp);
        osc2.connect(bp);
        bp.connect(cbGain);
        cbGain.connect(voiceBus);
        osc1.start(when); osc1.stop(stopAt);
        osc2.start(when); osc2.stop(stopAt);
      } else {
        const osc = c.createOscillator();
        osc.type = 'triangle';
        osc.frequency.setValueAtTime((vt === 'rim' ? 1650 : 420) * pitchMul, when);
        osc.connect(voiceBus);
        osc.start(when); osc.stop(stopAt);
      }
    }
  }

  root.RedbirdStudioAudio = RedbirdStudioAudio;
})(typeof globalThis !== 'undefined' ? globalThis : window);
