/* Redbird Web Studio Mode UI Controller (4-Zone DAW Layout + Mode Switch to Classic). */
(function (root) {
  'use strict';

  const M = root.RedbirdStudioModel;
  const AudioClass = root.RedbirdStudioAudio;
  if (!M || !AudioClass) return;

  const STORAGE_KEY = 'redbird-web-studio-v1';
  const COLOR_MAP = {
    crimson: '#e6454a', amber: '#f79d2e', gold: '#ecc838', emerald: '#38c77f',
    cyan: '#38c9ec', cobalt: '#558ff5', violet: '#a870f5', magenta: '#e65cb8'
  };
  const PX_PER_BEAT = 24;
  const NOTE_NAMES = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
  const BLACK_KEYS = new Set([1, 3, 6, 8, 10]);

  function loadProject() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (raw) return M.validateProject(JSON.parse(raw));
    } catch (_) {}
    return M.createDefaultProject();
  }

  let project = loadProject();
  let drumBrush = 'normal'; // normal | accent | ghost | flam
  let bottomDockMode = 'arrangement'; // arrangement | mixer | effects | mixfx
  let prSnapBeats = 0.25; // 0 = Free, 1 = 1/4, 0.5 = 1/8, 0.25 = 1/16, 1/6 = 1/16T, 0.125 = 1/32
  let prDrawLenBeats = 0; // 0 = match grid, or explicit 0.25, 0.5, 1, 2, 4
  let prPxPerBeat = 96;
  let selectedNoteId = null;
  let recording = false;
  let activeRecNote = null;
  let saveTimer = null;
  let rootEl = null;
  let onSwitchToClassic = null;

  const audio = new AudioClass(() => project, beat => updatePlayheadUI(beat));

  function scheduleSave() {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(() => {
      try { localStorage.setItem(STORAGE_KEY, JSON.stringify(project)); } catch (_) {}
    }, 250);
  }

  function selectedTrack() {
    return project.tracks.find(t => t.id === project.selectedTrackID) || project.tracks[0] || null;
  }

  function selectedClip(track) {
    if (!track) return null;
    return track.clips.find(c => c.id === project.selectedClipID) || track.clips[0] || null;
  }

  function formatPos(beat) {
    const bpb = project.beatsPerBar || 4;
    const total16 = Math.floor(Math.max(0, beat * 4));
    const bar = Math.floor(total16 / (bpb * 4)) + 1;
    const bt = Math.floor(total16 / 4) % bpb + 1;
    const s16 = (total16 % 4) + 1;
    return `${String(bar).padStart(3, '0')}.${bt}.${s16}`;
  }

  function updatePlayheadUI(beat) {
    if (!rootEl) return;
    const posEl = rootEl.querySelector('#st-pos');
    if (posEl) posEl.textContent = formatPos(beat);
    rootEl.querySelectorAll('.st-playhead-bar').forEach(el => {
      el.style.left = `${beat * PX_PER_BEAT}px`;
    });
  }

  function esc(str) {
    return String(str).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  }

  function render() {
    if (!rootEl) return;
    const track = selectedTrack();
    const clip = selectedClip(track);
    const fx = project.masterFX || {};

    rootEl.innerHTML = `
      <header class="st-topbar">
        <div class="st-brand">
          <span class="st-brand-dot"></span>
          <span class="st-brand-red">RED</span><span class="st-brand-bird">BIRD</span>
          <span class="st-ver-badge">v2.0.3</span>
        </div>
        <div class="st-mode-group">
          <button class="st-btn sm active" type="button">STUDIO</button>
          ${onSwitchToClassic ? '<button class="st-btn sm" id="st-to-classic">CLASSIC</button>' : '<a class="st-btn sm" href="index.html" style="text-decoration:none">CLASSIC</a>'}
        </div>
        <button class="st-btn" id="st-rew" title="Zum Anfang">↤</button>
        <button class="st-btn ${audio.playing ? 'active' : ''}" id="st-play">${audio.playing ? '■ Stop' : '▶ Play'}</button>
        <button class="st-btn danger ${recording ? 'active' : ''}" id="st-rec" title="Freie Aufnahme auf scharfgeschaltete Spur">● REC</button>
        <div class="st-led-box">
          <span class="st-led-label">POS</span>
          <span class="st-pos" id="st-pos">${formatPos(audio.playheadBeat)}</span>
          <span class="st-led-label">BPM</span>
          <input class="st-bpm-input" id="st-bpm" type="number" min="20" max="240" value="${project.tempo}">
          <button class="st-btn sm ${project.metronomeEnabled ? 'active' : ''}" id="st-click">CLICK</button>
          <button class="st-btn sm ${project.cycleEnabled ? 'active' : ''}" id="st-cycle">CYCLE</button>
        </div>
        <div style="flex:1"></div>
        <button class="st-btn sm" id="st-new">Neu</button>
        <button class="st-btn sm" id="st-save">Speichern</button>
        <button class="st-btn sm" id="st-open">Öffnen</button>
        <input type="file" id="st-file-in" accept=".redbirdstudio,.json,application/json" hidden>
        <button class="st-btn sm ${bottomDockMode === 'mixer' || bottomDockMode === 'mixfx' ? 'active' : ''}" id="st-toggle-mixer">MIXER</button>
        <button class="st-btn sm ${bottomDockMode === 'effects' || bottomDockMode === 'mixfx' ? 'active' : ''}" id="st-toggle-fx">FX</button>
      </header>
      <div class="st-main-grid">
        <aside class="st-sidebar">
          <div class="st-sidebar-head">
            <span>SPUREN (${project.tracks.length}/${M.MAX_TRACKS})</span>
          </div>
          <div class="st-add-row">
            <select class="st-select" id="st-add-kind" style="flex:1">
              <optgroup label="Synthesizer">
                ${M.SYNTH_ENGINES.map(e => `<option value="synth:${e.id}">+ Synth: ${esc(e.name)}</option>`).join('')}
              </optgroup>
              <optgroup label="Drum Machine (Unified)">
                <option value="drum:classic909">+ Drums: Classic 909</option>
                <option value="drum:classic808">+ Drums: Classic 808</option>
                <option value="drum:linn1982">+ Drums: LinnDrum 1982</option>
              </optgroup>
            </select>
            <button class="st-btn primary" id="st-add-btn">+ Spur</button>
          </div>
          <div class="st-track-list" id="st-track-list">
            ${project.tracks.map(t => renderTrackCard(t, t.id === track?.id)).join('')}
          </div>
        </aside>
        <section class="st-right-col">
          <div class="st-inspector" id="st-inspector">
            ${track ? renderInspector(track) : '<span style="color:var(--st-text-muted)">Füge links eine Spur hinzu.</span>'}
          </div>
          <div class="st-editor" id="st-editor">
            ${track ? (track.kind === 'drums' ? renderDrumEditor(track, clip) : renderPianoRoll(track, clip)) : ''}
          </div>
          <div class="st-arrangement st-dock-${bottomDockMode}" id="st-arrangement">
            <div class="st-dock-tabs">
              <button class="st-btn sm ${bottomDockMode === 'arrangement' ? 'active' : ''}" data-dock-mode="arrangement">Track Area</button>
              <button class="st-btn sm ${bottomDockMode === 'mixer' ? 'active' : ''}" data-dock-mode="mixer">Main Mixer</button>
              <button class="st-btn sm ${bottomDockMode === 'effects' ? 'active' : ''}" data-dock-mode="effects">Effekte</button>
              <button class="st-btn sm ${bottomDockMode === 'mixfx' ? 'active' : ''}" data-dock-mode="mixfx">Mixer + Effekte</button>
              <span class="st-dock-fx-pills">
                <span class="st-led-label">FX BUS:</span>
                <button class="st-btn sm ${fx.distEnabled ? 'active' : ''}" data-mfx-toggle="distEnabled"><span class="st-hw-led ${fx.distEnabled ? 'on' : ''}"></span>DIST</button>
                <button class="st-btn sm ${fx.pcfEnabled ? 'active' : ''}" data-mfx-toggle="pcfEnabled"><span class="st-hw-led ${fx.pcfEnabled ? 'on' : ''}"></span>PCF</button>
                <button class="st-btn sm ${fx.delayEnabled ? 'active' : ''}" data-mfx-toggle="delayEnabled"><span class="st-hw-led ${fx.delayEnabled ? 'on' : ''}"></span>DELAY</button>
                <button class="st-btn sm ${fx.compEnabled ? 'active' : ''}" data-mfx-toggle="compEnabled"><span class="st-hw-led ${fx.compEnabled ? 'on' : ''}"></span>COMP</button>
              </span>
            </div>
            <div class="st-dock-body">
              ${bottomDockMode === 'arrangement' ? renderTrackArea(track, clip) : ''}
              ${bottomDockMode === 'mixer' ? renderMainMixer(track) : ''}
              ${bottomDockMode === 'effects' ? renderMasterFX() : ''}
              ${bottomDockMode === 'mixfx' ? `${renderMainMixer(track)}${renderMasterFX()}` : ''}
            </div>
          </div>
        </section>
      </div>
    `;
    bindEvents();
  }

  function renderTrackCard(t, isSel) {
    const col = COLOR_MAP[t.color] || COLOR_MAP.amber;
    const sub = t.kind === 'drums' ? `${t.drumKit.name} · ${t.drumKit.pads.length} Pads` : (M.SYNTH_ENGINES[t.synth.engine]?.name || 'Synth');
    return `
      <div class="st-track-card ${isSel ? 'selected' : ''}" data-select-track="${t.id}">
        <div class="st-track-top">
          <span class="st-color-bar" style="background:${col}"></span>
          <div class="st-track-info">
            <div class="st-track-name">${esc(t.name)}</div>
            <div class="st-track-sub">${esc(sub)}</div>
          </div>
          <div class="st-track-btns">
            <button class="st-btn sm ${t.mixer.muted ? 'active' : ''}" data-track-mute="${t.id}">M</button>
            <button class="st-btn sm ${t.mixer.soloed ? 'active' : ''}" data-track-solo="${t.id}">S</button>
            <button class="st-btn sm danger ${t.mixer.recordArmed ? 'active' : ''}" data-track-rec="${t.id}">R</button>
            <button class="st-btn sm" data-track-del="${t.id}" title="Spur löschen">×</button>
          </div>
        </div>
        <input class="st-track-vol" type="range" min="0" max="1" step="0.01" value="${t.mixer.volume}" data-track-vol="${t.id}">
      </div>
    `;
  }

  function sliderCtrl(label, value, min, max, step, dataAttr, fmt, defaultVal, tintColor) {
    const num = Number(value);
    const norm = Math.max(0, Math.min(1, (num - min) / Math.max(1e-6, max - min)));
    const angle = (-135 + norm * 270).toFixed(1);
    const arc = (norm * 270).toFixed(1);
    const def = defaultVal !== undefined ? defaultVal : ((min < 0 && max > 0) ? 0 : 0.5 * (min + max));
    const shown = fmt ? fmt(num) : `${Math.round(norm * 100)}%`;
    const tintStyle = tintColor ? `--tint:${tintColor};` : '';
    return `<div class="st-ctrl">
      <label>${label}</label>
      <button type="button" class="st-knob" ${dataAttr} data-min="${min}" data-max="${max}" data-step="${step}" data-def="${def}" data-val="${num}" style="${tintStyle}--angle:${angle}deg;--arc:${arc}deg" aria-label="${label}" title="${label}: ziehen, Mausrad oder Pfeiltasten · Shift: fein · Doppelklick: Standard"></button>
      <span>${shown}</span>
    </div>`;
  }

  function wireStudioKnobs(selector, onChange) {
    rootEl.querySelectorAll(selector).forEach(btn => {
      const min = Number(btn.dataset.min), max = Number(btn.dataset.max);
      const def = Number(btn.dataset.def);
      const step = Number(btn.dataset.step) || ((max - min) / 100);
      const applyVal = next => {
        const clamped = Math.max(min, Math.min(max, next));
        btn.dataset.val = String(clamped);
        const norm = (clamped - min) / Math.max(1e-6, max - min);
        btn.style.setProperty('--angle', `${(-135 + norm * 270).toFixed(1)}deg`);
        btn.style.setProperty('--arc', `${(norm * 270).toFixed(1)}deg`);
        const span = btn.parentElement.querySelector('span');
        const label = onChange(btn, clamped);
        if (span && label !== undefined) span.textContent = label;
      };
      btn.addEventListener('pointerdown', e => {
        e.preventDefault();
        btn.focus();
        btn.setPointerCapture?.(e.pointerId);
        btn.classList.add('dragging');
        btn.parentElement?.classList.add('dragging');
        const startY = e.clientY, startX = e.clientX;
        const startVal = Number(btn.dataset.val);
        const onMove = ev => {
          const sens = ev.shiftKey ? 450 : 140;
          const dy = startY - ev.clientY;
          const dx = ev.clientX - startX;
          const delta = ((dy + dx * 0.35) / sens) * (max - min);
          applyVal(startVal + delta);
        };
        const onUp = () => {
          btn.classList.remove('dragging');
          btn.parentElement?.classList.remove('dragging');
          window.removeEventListener('pointermove', onMove);
          window.removeEventListener('pointerup', onUp);
        };
        window.addEventListener('pointermove', onMove);
        window.addEventListener('pointerup', onUp);
      });
      btn.addEventListener('wheel', e => {
        e.preventDefault();
        const factor = e.shiftKey ? 0.25 : 1.0;
        const dir = e.deltaY < 0 ? 1 : -1;
        applyVal(Number(btn.dataset.val) + dir * Math.max(step, (max - min) * 0.03) * factor);
      }, { passive: false });
      btn.addEventListener('keydown', e => {
        if (['ArrowUp', 'ArrowRight', 'ArrowDown', 'ArrowLeft'].includes(e.key)) {
          e.preventDefault();
          const dir = (e.key === 'ArrowUp' || e.key === 'ArrowRight') ? 1 : -1;
          const inc = (e.shiftKey ? 0.01 : 0.03) * (max - min);
          applyVal(Number(btn.dataset.val) + dir * inc);
        }
      });
      btn.addEventListener('dblclick', () => applyVal(def));
    });
  }

  function renderInspector(track) {
    const trackTint = COLOR_MAP[track.color] || COLOR_MAP.amber;
    if (track.kind === 'synth') {
      const s = track.synth;
      const eng = M.SYNTH_ENGINES[s.engine] || M.SYNTH_ENGINES[0];
      return `
        <div class="st-insp-group">
          <div class="st-insp-title">${esc(track.name.toUpperCase())} · ENGINE</div>
          <div class="st-insp-controls">
            <select class="st-select" id="st-synth-engine">
              ${M.SYNTH_ENGINES.map(e => `<option value="${e.id}" ${e.id === s.engine ? 'selected' : ''}>${esc(e.name)}</option>`).join('')}
            </select>
            ${eng.compact ? `
              <button class="st-btn sm ${s.waveform === 0 ? 'active' : ''}" data-synth-wave="0">SAW</button>
              <button class="st-btn sm ${s.waveform === 1 ? 'active' : ''}" data-synth-wave="1">SQR</button>
            ` : `
              <button class="st-btn sm ${(s.filterSlope ?? 24) >= 18 ? 'active' : ''}" id="st-synth-slope">${(s.filterSlope ?? 24) >= 18 ? '24 dB' : '12 dB'}</button>
            `}
            <button class="st-btn sm" id="st-synth-test" title="Testnote spielen">Test</button>
          </div>
        </div>
        <div class="st-insp-group">
          <div class="st-insp-title">OSZILLATOR &amp; FILTER</div>
          <div class="st-insp-controls">
            ${sliderCtrl('TUNE', s.tune, 0, 1, 0.01, 'data-sp="tune"', v => `${((v - 0.5) * 24).toFixed(1)}st`, 0.5, trackTint)}
            ${sliderCtrl('CUTOFF', s.cutoff, 0, 1, 0.01, 'data-sp="cutoff"', null, 0.55, trackTint)}
            ${sliderCtrl('RESO', s.resonance, 0, 1, 0.01, 'data-sp="resonance"', null, 0.4, trackTint)}
            ${sliderCtrl('ENV MOD', s.envMod, 0, 1, 0.01, 'data-sp="envMod"', null, 0.5, trackTint)}
            ${sliderCtrl('DECAY', s.decay, 0, 1, 0.01, 'data-sp="decay"', null, 0.55, trackTint)}
            ${sliderCtrl(eng.compact ? 'ACCENT' : 'LEVEL', s.accent, 0, 1, 0.01, 'data-sp="accent"', null, 0.8, trackTint)}
            ${sliderCtrl('RESO %', s.resonanceScale ?? 1, 0, 1.5, 0.01, 'data-sp="resonanceScale"', v => `${Math.round(v * 100)}%`, 1.0, trackTint)}
          </div>
        </div>
        ${!eng.compact ? `
          <div class="st-insp-group">
            <div class="st-insp-title">${esc(eng.name.toUpperCase())} ERWEITERT &amp; ADSR</div>
            <div class="st-insp-controls">
              ${sliderCtrl(eng.shape.toUpperCase(), s.shape, 0, 1, 0.01, 'data-sp="shape"', null, 0.5, trackTint)}
              ${sliderCtrl(eng.spread.toUpperCase(), s.spread, 0, 1, 0.01, 'data-sp="spread"', null, 0.35, trackTint)}
              ${sliderCtrl(eng.motion.toUpperCase(), s.motion, 0, 1, 0.01, 'data-sp="motion"', null, 0.35, trackTint)}
              ${sliderCtrl('DRIFT', s.analogDrift ?? 0, 0, 1, 0.01, 'data-sp="analogDrift"', null, 0, trackTint)}
              ${sliderCtrl('ATTACK', s.attack, 0, 1, 0.01, 'data-sp="attack"', null, 0.01, trackTint)}
              ${sliderCtrl('SUSTAIN', s.sustain, 0, 1, 0.01, 'data-sp="sustain"', null, 0.75, trackTint)}
              ${sliderCtrl('RELEASE', s.release, 0, 1, 0.01, 'data-sp="release"', null, 0.22, trackTint)}
              ${(s.engine === 2 || s.engine === 5) ? sliderCtrl('LFO', s.lfoRate ?? 1, 0.25, 4, 0.05, 'data-sp="lfoRate"', v => `${v.toFixed(1)}x`, 1.0, trackTint) : ''}
            </div>
          </div>
        ` : ''}
      `;
    }

    // Unified Drum Machine Inspector (Kit + Selected Pad Sound Designer!)
    const kit = track.drumKit;
    const pIdx = Math.min(Math.max(0, track.selectedPadIndex || 0), kit.pads.length - 1);
    const pad = kit.pads[pIdx];
    const padTint = COLOR_MAP[pad.color] || COLOR_MAP.amber;
    const iconGlyph = M.PAD_ICONS[pad.icon] || '◈';
    const fMode = pad.filterMode ?? 1;
    return `
      <div class="st-insp-group">
        <div class="st-insp-title">KIT · ${esc(track.name.toUpperCase())}</div>
        <div class="st-insp-controls">
          <select class="st-select" id="st-drum-kit-preset">
            <option value="classic909" ${kit.preset === 'classic909' ? 'selected' : ''}>Classic 909</option>
            <option value="classic808" ${kit.preset === 'classic808' ? 'selected' : ''}>Classic 808</option>
            <option value="linn1982" ${kit.preset === 'linn1982' ? 'selected' : ''}>LinnDrum 1982</option>
          </select>
          ${sliderCtrl('ACC DEPTH', kit.globalAccentDepth, 0, 1, 0.01, 'data-dk="globalAccentDepth"', null, 0.65, trackTint)}
          ${sliderCtrl('FLAM', kit.flamTime, 0, 1, 0.01, 'data-dk="flamTime"', v => `${Math.round(10 + v * 55)}ms`, 0.4, trackTint)}
        </div>
      </div>
      <div class="st-insp-group">
        <div class="st-insp-title">${iconGlyph} PAD ${pIdx + 1}: ${esc(pad.name.toUpperCase())} — SOUND DESIGN</div>
        <div class="st-insp-controls">
          <div style="display:flex;flex-direction:column;gap:4px">
            <div style="display:flex;gap:3px">
              <button class="st-btn sm" id="st-pad-test">Test</button>
              <button class="st-btn sm active" id="st-pad-test-acc">Acc</button>
            </div>
            <div style="display:flex;gap:2px">
              ${[['OFF', 0], ['LP', 1], ['HP', 2], ['BP', 3]].map(([lbl, m]) => `<button class="st-btn sm ${fMode === m ? 'active' : ''}" data-pad-fmode="${m}">${lbl}</button>`).join('')}
            </div>
          </div>
          ${sliderCtrl('TUNE', pad.tuneSemitones, -24, 24, 0.5, 'data-pp="tuneSemitones"', v => `${v >= 0 ? '+' : ''}${Number(v).toFixed(1)}st`, 0, padTint)}
          ${sliderCtrl('ATTACK', pad.attack, 0, 1, 0.01, 'data-pp="attack"', null, 0, padTint)}
          ${sliderCtrl('DECAY', pad.decay, 0, 1, 0.01, 'data-pp="decay"', null, 0.82, padTint)}
          ${sliderCtrl('CUTOFF', pad.filterCutoff, 0, 1, 0.01, 'data-pp="filterCutoff"', null, 1.0, padTint)}
          ${sliderCtrl('RESO', pad.filterResonance, 0, 1, 0.01, 'data-pp="filterResonance"', null, 0, padTint)}
          ${sliderCtrl('DRIVE', pad.drive, 0, 1, 0.01, 'data-pp="drive"', null, 0, padTint)}
          ${sliderCtrl('SNAPPY', pad.snappy, 0, 1, 0.01, 'data-pp="snappy"', null, 0, padTint)}
          ${sliderCtrl('ACCENT', pad.accentAmount, 0, 1, 0.01, 'data-pp="accentAmount"', null, 0.65, COLOR_MAP.amber)}
          ${sliderCtrl('LEVEL', pad.level, 0, 1, 0.01, 'data-pp="level"', null, 0.82, padTint)}
          ${sliderCtrl('PAN', pad.pan, 0, 1, 0.01, 'data-pp="pan"', v => v < 0.48 ? `L${Math.round((0.5 - v) * 200)}` : (v > 0.52 ? `R${Math.round((v - 0.5) * 200)}` : 'C'), 0.5, padTint)}
          ${sliderCtrl('DELAY', pad.delaySend ?? 0, 0, 1, 0.01, 'data-pp="delaySend"', null, 0, COLOR_MAP.cyan)}
          <div style="display:flex;flex-direction:column;gap:3px;align-items:center">
            <label style="font-size:8px;font-family:ui-monospace,monospace;color:#d8d8d8;font-weight:700">CHOKE</label>
            <select class="st-select" id="st-pad-choke" style="font-size:10px;padding:2px 4px">
              <option value="0" ${(pad.chokeGroup || 0) === 0 ? 'selected' : ''}>Aus</option>
              ${[1, 2, 3, 4].map(g => `<option value="${g}" ${pad.chokeGroup === g ? 'selected' : ''}>Grp ${g}</option>`).join('')}
            </select>
          </div>
        </div>
      </div>
    `;
  }

  function renderDrumEditor(track, clip) {
    const pat = clip && clip.kind === 'drumPattern' ? project.drumPatterns[clip.patternID] : null;
    if (!pat) return '<div style="padding:20px;color:var(--st-text-muted)">Kein Drum-Pattern ausgewählt. Doppelklicke unten in die Spur.</div>';
    const pads = track.drumKit.pads;
    return `
      <div class="st-editor-bar">
        <strong style="font-size:11px;font-family:ui-monospace,monospace">DRUM EDITOR · ${esc(clip.name)}</strong>
        <span style="font-size:10px;color:var(--st-text-muted)">Pinsel:</span>
        ${['normal', 'accent', 'ghost', 'flam'].map(b => `<button class="st-btn sm ${drumBrush === b ? 'active' : ''}" data-brush="${b}">${b.toUpperCase()}</button>`).join('')}
        <select class="st-select" id="st-drum-len">
          ${[8, 12, 16, 24, 32, 64].map(n => `<option value="${n}" ${pat.stepCount === n ? 'selected' : ''}>${n} Steps</option>`).join('')}
        </select>
        <span style="font-size:10px;color:var(--st-text-muted);margin-left:auto">⇧-Klick: Indiv. Accent pro Pad &amp; Step · Klick links: Pad-Controls oben</span>
        <button class="st-btn sm" id="st-drum-clear">Leeren</button>
      </div>
      <div class="st-editor-body">
        <div class="st-drum-wrap">
          ${pads.map((pad, pIdx) => {
            const col = COLOR_MAP[pad.color] || COLOR_MAP.amber;
            const icon = M.PAD_ICONS[pad.icon] || '◈';
            const sel = pIdx === (track.selectedPadIndex || 0);
            return `
              <div class="st-drum-row ${sel ? 'selected' : ''}">
                <div class="st-pad-head" data-select-pad="${pIdx}">
                  <span class="st-pad-icon" style="color:${col}">${icon}</span>
                  <span class="st-pad-label">${esc(pad.name)}</span>
                  <button class="st-btn sm ${pad.muted ? 'active' : ''}" data-pad-mute="${pIdx}">M</button>
                  <button class="st-btn sm ${pad.soloed ? 'active' : ''}" data-pad-solo="${pIdx}">S</button>
                </div>
                <div class="st-drum-steps">
                  ${Array.from({ length: pat.stepCount }, (_, s) => {
                    const cell = pat.padSteps[pIdx][s];
                    const cls = [
                      'st-step-cell',
                      Math.floor(s / 4) % 2 === 1 ? 'beat-alt' : '',
                      cell.active ? 'on' : '',
                      cell.active && cell.accent ? 'accent' : '',
                      cell.active && cell.flam ? 'flam' : ''
                    ].filter(Boolean).join(' ');
                    const h = cell.active ? Math.max(20, Math.round((cell.velocity / 127) * 100)) : 0;
                    return `<div class="${cls}" data-dcell="${pat.id}:${pIdx}:${s}" title="${esc(pad.name)} Step ${s + 1}${cell.accent ? ' (Accent)' : ''}">
                      ${cell.active ? `<div class="st-step-fill" style="height:${h}%"></div>` : ''}
                      ${cell.active && cell.accent ? '<span class="st-acc-badge">A</span>' : ''}
                    </div>`;
                  }).join('')}
                </div>
              </div>
            `;
          }).join('')}
        </div>
      </div>
    `;
  }

  const PR_HIGH_MIDI = 72; // C5
  const PR_LOW_MIDI = 24;  // C1
  const PR_ROW_H = 16;

  function formatBeatLen(beats) {
    if (Math.abs(beats - 4) < 0.02) return '1 Takt';
    if (Math.abs(beats - 2) < 0.02) return '1/2';
    if (Math.abs(beats - 1) < 0.02) return '1/4';
    if (Math.abs(beats - 0.5) < 0.02) return '1/8';
    if (Math.abs(beats - 0.25) < 0.02) return '1/16';
    if (Math.abs(beats - 0.125) < 0.02) return '1/32';
    if (Math.abs(beats - (1 / 6)) < 0.015) return '1/16T';
    return `${beats.toFixed(2)} B`;
  }

  function renderPianoRoll(track, clip) {
    if (!clip || clip.kind !== 'midi' || !clip.midi) {
      return '<div style="padding:20px;color:var(--st-text-muted)">Keine MIDI-Region ausgewählt. Doppelklicke unten in die Spur oder drücke REC.</div>';
    }
    const midi = clip.midi;
    const lenBeats = Math.max(4, midi.lengthBeats || 4);
    const gridW = Math.max(640, Math.round(lenBeats * prPxPerBeat));
    const pitches = [];
    for (let p = PR_HIGH_MIDI; p >= PR_LOW_MIDI; p--) pitches.push(p);
    const gridH = pitches.length * PR_ROW_H;
    const selNote = selectedNoteId != null ? midi.notes.find(n => n.id === selectedNoteId) : null;
    const subStep = prSnapBeats > 0 ? prSnapBeats : 0.25;
    const subPx = Math.max(8, subStep * prPxPerBeat);
    const beatPx = prPxPerBeat;
    const barPx = prPxPerBeat * 4;
    const col = COLOR_MAP[track.color] || COLOR_MAP.amber;

    return `
      <div class="st-editor-bar">
        <strong style="font-size:10.5px;font-family:ui-monospace,monospace">PIANO ROLL · ${esc(clip.name)}</strong>
        <label class="st-pr-tool">Raster
          <select class="st-select" id="st-pr-snap">
            <option value="0" ${prSnapBeats === 0 ? 'selected' : ''}>Frei</option>
            <option value="1" ${Math.abs(prSnapBeats - 1) < 1e-4 ? 'selected' : ''}>1/4</option>
            <option value="0.5" ${Math.abs(prSnapBeats - 0.5) < 1e-4 ? 'selected' : ''}>1/8</option>
            <option value="0.25" ${Math.abs(prSnapBeats - 0.25) < 1e-4 ? 'selected' : ''}>1/16</option>
            <option value="0.1666667" ${Math.abs(prSnapBeats - 1 / 6) < 1e-3 ? 'selected' : ''}>1/16T</option>
            <option value="0.125" ${Math.abs(prSnapBeats - 0.125) < 1e-4 ? 'selected' : ''}>1/32</option>
          </select>
        </label>
        <label class="st-pr-tool">Länge
          <select class="st-select" id="st-pr-drawlen">
            <option value="0" ${prDrawLenBeats === 0 ? 'selected' : ''}>Raster</option>
            <option value="0.25" ${prDrawLenBeats === 0.25 ? 'selected' : ''}>1/16</option>
            <option value="0.5" ${prDrawLenBeats === 0.5 ? 'selected' : ''}>1/8</option>
            <option value="1" ${prDrawLenBeats === 1 ? 'selected' : ''}>1/4</option>
            <option value="2" ${prDrawLenBeats === 2 ? 'selected' : ''}>1/2</option>
            <option value="4" ${prDrawLenBeats === 4 ? 'selected' : ''}>1 Takt</option>
          </select>
        </label>
        <button class="st-btn sm" id="st-pr-quant" title="Start &amp; Länge auf Raster quantisieren (Q)">Quantisieren</button>
        <button class="st-btn sm" id="st-pr-quant-start" title="Nur Noten-Start auf Raster quantisieren">Q-Start</button>
        <select class="st-select" id="st-midi-bars">
          ${[1, 2, 4, 8].map(bars => `<option value="${bars * 4}" ${Math.round(lenBeats) === bars * 4 ? 'selected' : ''}>${bars} Takte</option>`).join('')}
        </select>
        ${selNote ? `
          <span class="st-pr-sel-tools">
            <span class="st-led-label">${NOTE_NAMES[selNote.midiNote % 12]}${Math.floor(selNote.midiNote / 12) - 1} · ${formatBeatLen(selNote.durationBeats)}</span>
            <button class="st-btn sm" id="st-note-shorter" title="Note verkürzen">L−</button>
            <button class="st-btn sm" id="st-note-longer" title="Note verlängern">L+</button>
            <button class="st-btn sm ${selNote.isAccent ? 'active' : ''}" id="st-note-acc">ACC</button>
            <button class="st-btn sm danger" id="st-note-del">×</button>
          </span>
        ` : ''}
        <span style="font-size:9.5px;color:var(--st-text-muted);margin-left:auto">Ziehen: lange Note zeichnen · Rechter Rand: verlängern · Doppelklick: löschen</span>
        <button class="st-btn sm" id="st-pr-zoom-out">−</button>
        <button class="st-btn sm" id="st-pr-zoom-in">+</button>
        <button class="st-btn sm" id="st-midi-clear">Leeren</button>
      </div>
      <div class="st-editor-body" id="st-pr-scroll">
        <div class="st-pr-shell">
          <div class="st-pr-keys-col">
            <div class="st-pr-ruler-corner">NOTE</div>
            ${pitches.map(p => {
              const isBlack = BLACK_KEYS.has(p % 12);
              const isC = p % 12 === 0;
              const label = isC ? `${NOTE_NAMES[0]}${Math.floor(p / 12) - 1}` : '';
              return `<div class="st-pr-key ${isBlack ? 'black' : 'white'} ${isC ? 'is-c' : ''}" data-audition-pitch="${p}">${label}</div>`;
            }).join('')}
          </div>
          <div class="st-pr-grid-col" style="width:${gridW}px">
            <div class="st-pr-ruler" style="width:${gridW}px">
              ${Array.from({ length: Math.ceil(lenBeats / 4) }, (_, bar) =>
                `<span class="st-pr-bar-lbl" style="left:${bar * barPx}px">Takt ${bar + 1}</span>`
              ).join('')}
            </div>
            <div class="st-pr-canvas" id="st-pr-canvas" style="width:${gridW}px;height:${gridH}px;--pr-sub:${subPx}px;--pr-beat:${beatPx}px;--pr-bar:${barPx}px;--pr-row:${PR_ROW_H}px">
              ${pitches.map((p, rowIdx) => {
                const isBlack = BLACK_KEYS.has(p % 12);
                const isC = p % 12 === 0;
                return `<div class="st-pr-lane ${isBlack ? 'black' : 'white'} ${isC ? 'is-c' : ''}" style="top:${rowIdx * PR_ROW_H}px;height:${PR_ROW_H}px"></div>`;
              }).join('')}
              ${midi.notes.map(n => {
                if (n.midiNote < PR_LOW_MIDI || n.midiNote > PR_HIGH_MIDI) return '';
                const rowIdx = PR_HIGH_MIDI - n.midiNote;
                const left = (n.startBeat || 0) * prPxPerBeat;
                const width = Math.max(12, (n.durationBeats || 0.25) * prPxPerBeat - 1);
                const isSel = n.id === selectedNoteId;
                const bg = n.isAccent ? '#ffb331' : col;
                const name = `${NOTE_NAMES[n.midiNote % 12]}${Math.floor(n.midiNote / 12) - 1}`;
                return `
                  <div class="st-pr-note ${n.isAccent ? 'accent' : ''} ${isSel ? 'selected' : ''}"
                       data-note-id="${n.id}"
                       style="left:${left}px;top:${rowIdx * PR_ROW_H + 1}px;width:${width}px;height:${PR_ROW_H - 2}px;background:${bg}">
                    <span class="st-pr-note-lbl">${width >= 26 ? name : ''}</span>
                    <span class="st-pr-resize" data-resize-note="${n.id}" title="Ziehen zum Verlängern/Verkürzen"></span>
                  </div>
                `;
              }).join('')}
            </div>
          </div>
        </div>
      </div>
    `;
  }

  function renderTrackArea(selTrack, selClip) {
    const laneWidth = Math.max(960, 64 * PX_PER_BEAT);
    return `
      <div class="st-editor-bar">
        <strong style="font-size:10.5px;font-family:ui-monospace,monospace">TRACK AREA · ARRANGEMENT (OHNE BÄNKE)</strong>
        ${selTrack ? `<button class="st-btn sm" id="st-add-region">+ Region auf ${esc(selTrack.name)}</button>` : ''}
        <span style="font-size:10px;color:var(--st-text-muted);margin-left:auto">Doppelklick in Spur: Neue Region · ◀/▶ verschiebt · −/+ ändert Loop-Länge</span>
      </div>
      <div class="st-arr-body">
        ${project.tracks.map(t => {
          const col = COLOR_MAP[t.color] || COLOR_MAP.amber;
          const isSel = t.id === selTrack?.id;
          return `
            <div class="st-arr-row">
              <div class="st-arr-lane-head ${isSel ? 'selected' : ''}" data-select-track="${t.id}">
                <span class="st-color-bar" style="background:${col};height:22px"></span>
                <span style="flex:1;font-size:10.5px;font-weight:700;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(t.name)}</span>
                <button class="st-btn sm ${t.mixer.muted ? 'active' : ''}" data-track-mute="${t.id}">M</button>
                <button class="st-btn sm ${t.mixer.soloed ? 'active' : ''}" data-track-solo="${t.id}">S</button>
              </div>
              <div class="st-arr-lane" style="width:${laneWidth}px" data-lane-track="${t.id}">
                <div class="st-playhead-bar" style="left:${audio.playheadBeat * PX_PER_BEAT}px"></div>
                ${t.clips.map(c => {
                  const left = c.startBeat * PX_PER_BEAT;
                  const width = Math.max(44, c.durationBeats * PX_PER_BEAT - 2);
                  const cSel = c.id === selClip?.id && isSel;
                  return `
                    <div class="st-region ${cSel ? 'selected' : ''}" style="left:${left}px;width:${width}px;border-color:${col}" data-select-clip="${t.id}:${c.id}">
                      <span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap">${esc(c.name)}</span>
                      <span class="st-region-actions">
                        <button class="st-btn sm" data-clip-move="${t.id}:${c.id}:-4" title="1 Takt links">◀</button>
                        <button class="st-btn sm" data-clip-move="${t.id}:${c.id}:4" title="1 Takt rechts">▶</button>
                        <button class="st-btn sm" data-clip-len="${t.id}:${c.id}:4" title="1 Takt länger">+</button>
                        <button class="st-btn sm" data-clip-del="${t.id}:${c.id}" title="Löschen">×</button>
                      </span>
                    </div>
                  `;
                }).join('')}
              </div>
            </div>
          `;
        }).join('')}
      </div>
    `;
  }

  function renderMainMixer(selTrack) {
    const fx = project.masterFX || {};
    const amber = '#ffb331';
    return `
      <div class="st-mixer-rack">
        <div class="st-rack-subhead">
          <span>MAIN MIXER (${project.tracks.length} KANÄLE · INSERTS &amp; SENDS)</span>
          <span style="margin-left:auto;display:flex;gap:5px">
            <button class="st-btn sm" id="st-clear-mutes">Alle Stumm aus</button>
            <button class="st-btn sm" id="st-clear-solos">Alle Solo aus</button>
          </span>
        </div>
        <div class="st-mixer-row">
          <div class="st-mixer-channels">
            ${project.tracks.map((t, idx) => {
              const col = COLOR_MAP[t.color] || amber;
              const isSel = t.id === selTrack?.id;
              return `
                <div class="st-mix-ch ${isSel ? 'selected' : ''}" data-select-track="${t.id}">
                  <div class="st-mix-ch-head">
                    <span class="st-color-bar" style="background:${col};height:14px"></span>
                    <span class="st-mix-ch-title">${idx + 1}. ${esc(t.name)}</span>
                  </div>
                  <div class="st-mix-main">
                    <div class="st-mix-fader-col">
                      ${sliderCtrl('VOL', t.mixer.volume ?? 0.8, 0, 1, 0.01, `data-mix-knob="${t.id}:volume"`, null, 0.8, amber)}
                    </div>
                    <div class="st-mix-side">
                      ${sliderCtrl('PAN', t.mixer.pan ?? 0.5, 0, 1, 0.01, `data-mix-knob="${t.id}:pan"`, v => v < 0.48 ? `L${Math.round((0.5 - v) * 200)}` : (v > 0.52 ? `R${Math.round((v - 0.5) * 200)}` : 'C'), 0.5, amber)}
                      <div class="st-mix-ms">
                        <button class="st-btn sm danger ${t.mixer.muted ? 'active' : ''}" data-track-mute="${t.id}">MUTE</button>
                        <button class="st-btn sm ${t.mixer.soloed ? 'active' : ''}" data-track-solo="${t.id}">SOLO</button>
                      </div>
                    </div>
                  </div>
                  <div class="st-mix-sends">
                    ${sliderCtrl('DLY', t.mixer.delaySend ?? 0, 0, 1, 0.01, `data-mix-knob="${t.id}:delaySend"`, null, 0, fx.delayEnabled ? amber : '#666')}
                    ${sliderCtrl('PCF', t.mixer.pcfAmount ?? 1, 0, 1, 0.01, `data-mix-knob="${t.id}:pcfAmount"`, null, 1, (t.mixer.pcfOn && fx.pcfEnabled) ? amber : '#666')}
                    ${sliderCtrl('DST', t.mixer.distAmount ?? 1, 0, 1, 0.01, `data-mix-knob="${t.id}:distAmount"`, null, 1, (t.mixer.distOn && fx.distEnabled) ? amber : '#666')}
                    ${sliderCtrl('CMP', t.mixer.compAmount ?? 1, 0, 1, 0.01, `data-mix-knob="${t.id}:compAmount"`, null, 1, (t.mixer.compOn && fx.compEnabled) ? amber : '#666')}
                  </div>
                  <div class="st-mix-inserts">
                    <span class="st-led-label" style="width:100%;text-align:center">KANAL-EFFEKTE</span>
                    <button class="st-btn sm ${t.mixer.distOn ? 'active' : ''}" data-track-fx="${t.id}:distOn">DIST</button>
                    <button class="st-btn sm ${t.mixer.pcfOn ? 'active' : ''}" data-track-fx="${t.id}:pcfOn">PCF</button>
                    <button class="st-btn sm ${t.mixer.compOn ? 'active' : ''}" data-track-fx="${t.id}:compOn">COMP</button>
                  </div>
                </div>
              `;
            }).join('')}
          </div>
          <div class="st-mix-master">
            <div class="st-mix-ch-head">
              <span style="color:var(--st-amber);font-weight:800">MASTER</span>
            </div>
            <div class="st-mix-master-knobs">
              ${sliderCtrl('MASTER', fx.masterVolume ?? 0.82, 0, 1, 0.01, 'data-mfx-knob="masterVolume"', null, 0.82, amber)}
              ${sliderCtrl('PEAK', fx.peakProtection ?? 0.5, 0, 1, 0.01, 'data-mfx-knob="peakProtection"', null, 0.5, amber)}
            </div>
            <div class="st-mix-inserts" style="border-top:1px solid rgba(255,255,255,0.08);padding-top:4px">
              <span class="st-led-label" style="width:100%;text-align:center">MAIN-MIX INSERTS</span>
              <button class="st-btn sm ${(fx.masterDistOn ?? true) ? 'active' : ''}" data-mfx-toggle="masterDistOn" title="Distortion auf Main Mix">DIST</button>
              <button class="st-btn sm ${(fx.masterPcfOn ?? true) ? 'active' : ''}" data-mfx-toggle="masterPcfOn" title="PCF Filter auf Main Mix">PCF</button>
              <button class="st-btn sm ${fx.masterCompOn ? 'active' : ''}" data-mfx-toggle="masterCompOn" title="Kompressor auf Main Mix">COMP</button>
            </div>
            <div class="st-mix-power">
              <span class="st-led-label">GLOBAL FX POWER</span>
              <div class="st-mix-power-grid">
                <button class="st-btn sm ${fx.distEnabled ? 'active' : ''}" data-mfx-toggle="distEnabled">DIST</button>
                <button class="st-btn sm ${fx.pcfEnabled ? 'active' : ''}" data-mfx-toggle="pcfEnabled">PCF</button>
                <button class="st-btn sm ${fx.delayEnabled ? 'active' : ''}" data-mfx-toggle="delayEnabled">DELAY</button>
                <button class="st-btn sm ${fx.compEnabled ? 'active' : ''}" data-mfx-toggle="compEnabled">COMP</button>
              </div>
            </div>
          </div>
        </div>
      </div>
    `;
  }

  function renderMasterFX() {
    const fx = project.masterFX || {};
    const amber = '#ffb331';
    const routeChips = (prop, isSend) => `
      <div class="st-fx-route">
        <span class="st-led-label">${isSend ? 'SEND' : 'INSERT'}</span>
        ${project.tracks.map((t, i) => {
          const on = isSend ? (t.mixer.delaySend || 0) > 0.01 : !!t.mixer[prop];
          const tag = `${t.kind === 'drums' ? 'D' : 'S'}${i + 1}`;
          return `<button class="st-btn sm ${on ? 'active' : ''}" data-track-fx="${t.id}:${prop}" title="${esc(t.name)}">${tag}</button>`;
        }).join('')}
      </div>
    `;
    return `
      <div class="st-fx-rack">
        <div class="st-rack-subhead">
          <span>MASTER-EFFEKTE · DISTORTION · PCF · TEMPO DELAY · COMPRESSOR</span>
        </div>
        <div class="st-fx-grid">
          <div class="st-fx-unit">
            <div class="st-fx-head">
              <button class="st-btn sm ${fx.distEnabled ? 'active' : ''}" data-mfx-toggle="distEnabled"><span class="st-hw-led ${fx.distEnabled ? 'on' : ''}"></span>DISTORTION</button>
              <button class="st-btn sm ${(fx.masterDistOn ?? true) ? 'active' : ''}" style="margin-left:auto" data-mfx-toggle="masterDistOn" title="Distortion auf den Main Mix schalten">MASTER</button>
            </div>
            <div class="st-fx-knobs">
              ${sliderCtrl('AMOUNT', fx.distAmount ?? 0.45, 0, 1, 0.01, 'data-mfx-knob="distAmount"', null, 0.45, amber)}
              ${sliderCtrl('SHAPE', fx.distShape ?? 0.5, 0, 1, 0.01, 'data-mfx-knob="distShape"', null, 0.5, amber)}
            </div>
            ${routeChips('distOn', false)}
          </div>

          <div class="st-fx-unit wide">
            <div class="st-fx-head">
              <button class="st-btn sm ${fx.pcfEnabled ? 'active' : ''}" data-mfx-toggle="pcfEnabled"><span class="st-hw-led ${fx.pcfEnabled ? 'on' : ''}"></span>PCF</button>
              <button class="st-btn sm ${(fx.masterPcfOn ?? true) ? 'active' : ''}" data-mfx-toggle="masterPcfOn" title="PCF Filter auf den Main Mix schalten">MASTER</button>
              <div class="st-fx-stepper">
                <button class="st-btn sm" data-mfx-step="pcfPattern:-1">◀</button>
                <span class="st-led-num">${String((fx.pcfPattern || 0) + 1).padStart(2, '0')}</span>
                <button class="st-btn sm" data-mfx-step="pcfPattern:1">▶</button>
              </div>
              <button class="st-btn sm ${!fx.pcfIsBP ? 'active' : ''}" data-mfx-set="pcfIsBP:false">LP</button>
              <button class="st-btn sm ${fx.pcfIsBP ? 'active' : ''}" data-mfx-set="pcfIsBP:true">BP</button>
            </div>
            <div class="st-fx-knobs">
              ${sliderCtrl('FREQ', fx.pcfFreq ?? 0.5, 0, 1, 0.01, 'data-mfx-knob="pcfFreq"', null, 0.5, amber)}
              ${sliderCtrl('RESO', fx.pcfQ ?? 0.5, 0, 1, 0.01, 'data-mfx-knob="pcfQ"', null, 0.5, amber)}
              ${sliderCtrl('AMT', fx.pcfAmt ?? 0.55, 0, 1, 0.01, 'data-mfx-knob="pcfAmt"', null, 0.55, amber)}
              ${sliderCtrl('DEC', fx.pcfDec ?? 0.5, 0, 1, 0.01, 'data-mfx-knob="pcfDec"', null, 0.5, amber)}
            </div>
            ${routeChips('pcfOn', false)}
          </div>

          <div class="st-fx-unit">
            <div class="st-fx-head">
              <button class="st-btn sm ${fx.delayEnabled ? 'active' : ''}" data-mfx-toggle="delayEnabled"><span class="st-hw-led ${fx.delayEnabled ? 'on' : ''}"></span>DELAY</button>
              <div class="st-fx-stepper">
                <button class="st-btn sm" data-mfx-step="delaySteps:-1">◀</button>
                <span class="st-led-num">${String(fx.delaySteps || 3).padStart(2, '0')}</span>
                <button class="st-btn sm" data-mfx-step="delaySteps:1">▶</button>
              </div>
              <button class="st-btn sm ${fx.delayIsTriplet ? 'active' : ''}" data-mfx-toggle="delayIsTriplet">3-LET</button>
            </div>
            <div class="st-fx-knobs">
              ${sliderCtrl('PAN', fx.delayPan ?? 0.5, 0, 1, 0.01, 'data-mfx-knob="delayPan"', null, 0.5, amber)}
              ${sliderCtrl('F.BACK', fx.delayFeedback ?? 0.35, 0, 1, 0.01, 'data-mfx-knob="delayFeedback"', null, 0.35, amber)}
            </div>
            ${routeChips('delaySend', true)}
          </div>

          <div class="st-fx-unit">
            <div class="st-fx-head">
              <button class="st-btn sm ${fx.compEnabled ? 'active' : ''}" data-mfx-toggle="compEnabled"><span class="st-hw-led ${fx.compEnabled ? 'on' : ''}"></span>COMP</button>
              <button class="st-btn sm ${fx.masterCompOn ? 'active' : ''}" style="margin-left:auto" data-mfx-toggle="masterCompOn">MASTER</button>
            </div>
            <div class="st-fx-knobs">
              ${sliderCtrl('RATIO', fx.compRatio ?? 0.5, 0, 1, 0.01, 'data-mfx-knob="compRatio"', null, 0.5, amber)}
              ${sliderCtrl('THRESH', fx.compThreshold ?? 0.5, 0, 1, 0.01, 'data-mfx-knob="compThreshold"', null, 0.5, amber)}
            </div>
            ${routeChips('compOn', false)}
          </div>
        </div>
      </div>
    `;
  }

  function bindEvents() {
    if (!rootEl) return;
    const track = selectedTrack();
    const clip = selectedClip(track);

    rootEl.querySelector('#st-to-classic')?.addEventListener('click', () => {
      audio.stop();
      if (onSwitchToClassic) onSwitchToClassic();
    });
    rootEl.querySelector('#st-play')?.addEventListener('click', async () => {
      if (audio.playing) audio.stop(); else await audio.start();
      render();
    });
    rootEl.querySelector('#st-rew')?.addEventListener('click', () => audio.seek(project.cycleEnabled ? project.cycleStartBeat : 0));
    rootEl.querySelector('#st-rec')?.addEventListener('click', async () => {
      recording = !recording;
      if (recording && !audio.playing) await audio.start();
      render();
    });
    rootEl.querySelector('#st-bpm')?.addEventListener('change', e => {
      project.tempo = Math.max(20, Math.min(240, Number(e.target.value) || 124));
      scheduleSave();
    });
    rootEl.querySelector('#st-click')?.addEventListener('click', () => {
      project.metronomeEnabled = !project.metronomeEnabled; scheduleSave(); render();
    });
    rootEl.querySelector('#st-cycle')?.addEventListener('click', () => {
      project.cycleEnabled = !project.cycleEnabled; scheduleSave(); render();
    });
    rootEl.querySelector('#st-new')?.addEventListener('click', () => {
      audio.stop(); project = M.createDefaultProject(); scheduleSave(); render();
    });
    rootEl.querySelector('#st-save')?.addEventListener('click', () => {
      const blob = new Blob([JSON.stringify(project, null, 2)], { type: 'application/json' });
      const a = document.createElement('a');
      a.href = URL.createObjectURL(blob);
      a.download = `${project.title.replace(/[^\w\-]+/g, '_') || 'redbird'}.redbirdstudio`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    });
    rootEl.querySelector('#st-open')?.addEventListener('click', () => rootEl.querySelector('#st-file-in')?.click());
    rootEl.querySelector('#st-file-in')?.addEventListener('change', async e => {
      const file = e.target.files?.[0];
      if (!file) return;
      try {
        const parsed = M.validateProject(JSON.parse(await file.text()));
        audio.stop(); project = parsed; scheduleSave(); render();
      } catch (err) {
        alert(err.message);
      }
    });

    // Add Track
    rootEl.querySelector('#st-add-btn')?.addEventListener('click', () => {
      const val = rootEl.querySelector('#st-add-kind')?.value || 'synth:1';
      const [kind, arg] = val.split(':');
      if (kind === 'synth') M.addSynthTrack(project, Number(arg));
      else M.addDrumTrack(project, arg);
      scheduleSave(); render();
    });

    // Track selection / mute / solo / rec / vol / delete
    rootEl.querySelectorAll('[data-select-track]').forEach(el => {
      el.addEventListener('click', e => {
        if (e.target.closest('button, input')) return;
        project.selectedTrackID = el.dataset.selectTrack;
        const tr = selectedTrack();
        if (tr) project.selectedClipID = tr.clips[0]?.id || null;
        render();
      });
    });
    rootEl.querySelectorAll('[data-track-mute]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      const t = project.tracks.find(x => x.id === btn.dataset.trackMute);
      if (t) { t.mixer.muted = !t.mixer.muted; scheduleSave(); render(); }
    }));
    rootEl.querySelectorAll('[data-track-solo]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      const t = project.tracks.find(x => x.id === btn.dataset.trackSolo);
      if (t) { t.mixer.soloed = !t.mixer.soloed; scheduleSave(); render(); }
    }));
    rootEl.querySelectorAll('[data-track-rec]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      const t = project.tracks.find(x => x.id === btn.dataset.trackRec);
      if (t) { t.mixer.recordArmed = !t.mixer.recordArmed; scheduleSave(); render(); }
    }));
    rootEl.querySelectorAll('[data-track-del]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      project.tracks = project.tracks.filter(x => x.id !== btn.dataset.trackDel);
      if (!project.tracks.some(x => x.id === project.selectedTrackID)) project.selectedTrackID = project.tracks[0]?.id || null;
      scheduleSave(); render();
    }));
    rootEl.querySelectorAll('[data-track-vol]').forEach(inp => inp.addEventListener('input', () => {
      const t = project.tracks.find(x => x.id === inp.dataset.trackVol);
      if (t) { t.mixer.volume = Number(inp.value); scheduleSave(); }
    }));

    // Inspector bindings
    if (track && track.kind === 'synth') {
      rootEl.querySelector('#st-synth-engine')?.addEventListener('change', e => {
        track.synth.engine = Number(e.target.value); scheduleSave(); render();
      });
      rootEl.querySelectorAll('[data-synth-wave]').forEach(btn => btn.addEventListener('click', () => {
        track.synth.waveform = Number(btn.dataset.synthWave); scheduleSave(); render();
      }));
      rootEl.querySelector('#st-synth-slope')?.addEventListener('click', () => {
        track.synth.filterSlope = (track.synth.filterSlope ?? 24) >= 18 ? 12 : 24; scheduleSave(); render();
      });
      rootEl.querySelector('#st-synth-test')?.addEventListener('click', () => {
        audio.auditionSynthNote(track, 48, false, 0.45);
      });
      wireStudioKnobs('[data-sp]', (btn, val) => {
        const key = btn.dataset.sp;
        track.synth[key] = val;
        audio.updateLiveParams(track);
        scheduleSave();
        if (key === 'tune') return `${((val - 0.5) * 24).toFixed(1)}st`;
        if (key === 'lfoRate') return `${val.toFixed(1)}x`;
        return `${Math.round(val * 100)}%`;
      });
    } else if (track && track.kind === 'drums') {
      const pIdx = Math.min(Math.max(0, track.selectedPadIndex || 0), track.drumKit.pads.length - 1);
      const pad = track.drumKit.pads[pIdx];
      rootEl.querySelector('#st-drum-kit-preset')?.addEventListener('change', e => {
        track.drumKit = M.makeDrumKit(e.target.value); scheduleSave(); render();
      });
      rootEl.querySelectorAll('[data-pad-fmode]').forEach(btn => btn.addEventListener('click', () => {
        pad.filterMode = Number(btn.dataset.padFmode);
        scheduleSave();
        render();
        audio.auditionDrumPad(track, pad, false, false);
      }));
      rootEl.querySelector('#st-pad-choke')?.addEventListener('change', e => {
        pad.chokeGroup = Number(e.target.value); scheduleSave();
      });
      wireStudioKnobs('[data-dk]', (btn, val) => {
        const key = btn.dataset.dk;
        track.drumKit[key] = val;
        scheduleSave();
        return key === 'flamTime' ? `${Math.round(10 + val * 55)}ms` : `${Math.round(val * 100)}%`;
      });
      wireStudioKnobs('[data-pp]', (btn, val) => {
        const key = btn.dataset.pp;
        pad[key] = val;
        scheduleSave();
        if (key === 'tuneSemitones') return `${val >= 0 ? '+' : ''}${val.toFixed(1)}st`;
        if (key === 'pan') return val < 0.48 ? `L${Math.round((0.5 - val) * 200)}` : (val > 0.52 ? `R${Math.round((val - 0.5) * 200)}` : 'C');
        return `${Math.round(val * 100)}%`;
      });
      rootEl.querySelector('#st-pad-test')?.addEventListener('click', () => audio.auditionDrumPad(track, pad, false, false));
      rootEl.querySelector('#st-pad-test-acc')?.addEventListener('click', () => audio.auditionDrumPad(track, pad, true, false));
    }

    // Drum Editor bindings
    rootEl.querySelectorAll('[data-brush]').forEach(btn => btn.addEventListener('click', () => {
      drumBrush = btn.dataset.brush; render();
    }));
    rootEl.querySelector('#st-drum-len')?.addEventListener('change', e => {
      if (clip && clip.kind === 'drumPattern' && project.drumPatterns[clip.patternID]) {
        project.drumPatterns[clip.patternID].stepCount = Number(e.target.value);
        scheduleSave(); render();
      }
    });
    rootEl.querySelector('#st-drum-clear')?.addEventListener('click', () => {
      if (clip && clip.kind === 'drumPattern' && project.drumPatterns[clip.patternID]) {
        const pat = project.drumPatterns[clip.patternID];
        pat.padSteps.forEach(row => row.forEach(c => { c.active = false; c.accent = false; c.flam = false; }));
        scheduleSave(); render();
      }
    });
    rootEl.querySelectorAll('[data-select-pad]').forEach(el => el.addEventListener('click', e => {
      if (e.target.closest('button')) return;
      if (track && track.kind === 'drums') {
        track.selectedPadIndex = Number(el.dataset.selectPad);
        audio.auditionDrumPad(track, track.drumKit.pads[track.selectedPadIndex], false, false);
        render();
      }
    }));
    rootEl.querySelectorAll('[data-pad-mute]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      const pad = track?.drumKit?.pads[Number(btn.dataset.padMute)];
      if (pad) { pad.muted = !pad.muted; scheduleSave(); render(); }
    }));
    rootEl.querySelectorAll('[data-pad-solo]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      const pad = track?.drumKit?.pads[Number(btn.dataset.padSolo)];
      if (pad) { pad.soloed = !pad.soloed; scheduleSave(); render(); }
    }));
    rootEl.querySelectorAll('[data-dcell]').forEach(el => el.addEventListener('click', e => {
      const [patId, pStr, sStr] = el.dataset.dcell.split(':');
      const pat = project.drumPatterns[patId];
      const pIdx = Number(pStr), sIdx = Number(sStr);
      if (!pat || !track) return;
      track.selectedPadIndex = pIdx;
      const cell = pat.padSteps[pIdx][sIdx];
      if (e.shiftKey) {
        if (!cell.active) { cell.active = true; cell.velocity = 120; cell.accent = true; }
        else { cell.accent = !cell.accent; }
      } else if (cell.active && ((drumBrush === 'accent') === cell.accent) && ((drumBrush === 'flam') === cell.flam)) {
        cell.active = false;
      } else {
        cell.active = true;
        cell.velocity = drumBrush === 'accent' ? 120 : (drumBrush === 'ghost' ? 58 : 102);
        cell.accent = drumBrush === 'accent';
        cell.flam = drumBrush === 'flam';
        audio.auditionDrumPad(track, track.drumKit.pads[pIdx], cell.accent, cell.flam);
      }
      scheduleSave(); render();
    }));

    // Piano Roll bindings (Draw long notes, Resize, Move, Quantize)
    rootEl.querySelector('#st-pr-snap')?.addEventListener('change', e => {
      prSnapBeats = Number(e.target.value);
      render();
    });
    rootEl.querySelector('#st-pr-drawlen')?.addEventListener('change', e => {
      prDrawLenBeats = Number(e.target.value);
      render();
    });
    rootEl.querySelector('#st-pr-quant')?.addEventListener('click', () => {
      if (!clip || clip.kind !== 'midi') return;
      M.quantizeMidiRegion(clip.midi, prSnapBeats > 0 ? prSnapBeats : 0.25, true);
      scheduleSave(); render();
    });
    rootEl.querySelector('#st-pr-quant-start')?.addEventListener('click', () => {
      if (!clip || clip.kind !== 'midi') return;
      M.quantizeMidiRegion(clip.midi, prSnapBeats > 0 ? prSnapBeats : 0.25, false);
      scheduleSave(); render();
    });
    rootEl.querySelector('#st-pr-zoom-out')?.addEventListener('click', () => {
      prPxPerBeat = Math.max(48, prPxPerBeat - 16); render();
    });
    rootEl.querySelector('#st-pr-zoom-in')?.addEventListener('click', () => {
      prPxPerBeat = Math.min(208, prPxPerBeat + 16); render();
    });
    rootEl.querySelector('#st-note-shorter')?.addEventListener('click', () => {
      if (!clip || clip.kind !== 'midi' || selectedNoteId == null) return;
      const n = clip.midi.notes.find(x => x.id === selectedNoteId);
      const step = prSnapBeats > 0 ? prSnapBeats : 0.25;
      if (n) { n.durationBeats = Math.max(step, n.durationBeats - step); scheduleSave(); render(); }
    });
    rootEl.querySelector('#st-note-longer')?.addEventListener('click', () => {
      if (!clip || clip.kind !== 'midi' || selectedNoteId == null) return;
      const n = clip.midi.notes.find(x => x.id === selectedNoteId);
      const step = prSnapBeats > 0 ? prSnapBeats : 0.25;
      if (n) { n.durationBeats = Math.min((clip.midi.lengthBeats || 4) - n.startBeat, n.durationBeats + step); scheduleSave(); render(); }
    });
    rootEl.querySelector('#st-note-acc')?.addEventListener('click', () => {
      if (!clip || clip.kind !== 'midi' || selectedNoteId == null) return;
      const n = clip.midi.notes.find(x => x.id === selectedNoteId);
      if (n) { n.isAccent = !n.isAccent; scheduleSave(); render(); }
    });
    rootEl.querySelector('#st-note-del')?.addEventListener('click', () => {
      if (!clip || clip.kind !== 'midi' || selectedNoteId == null) return;
      clip.midi.notes = clip.midi.notes.filter(x => x.id !== selectedNoteId);
      selectedNoteId = null;
      scheduleSave(); render();
    });
    rootEl.querySelector('#st-midi-bars')?.addEventListener('change', e => {
      if (clip && clip.kind === 'midi') {
        clip.midi.lengthBeats = Number(e.target.value);
        clip.midi.notes = clip.midi.notes.filter(n => n.startBeat < clip.midi.lengthBeats);
        scheduleSave(); render();
      }
    });
    rootEl.querySelector('#st-midi-clear')?.addEventListener('click', () => {
      if (clip && clip.kind === 'midi') { clip.midi.notes = []; selectedNoteId = null; scheduleSave(); render(); }
    });
    rootEl.querySelectorAll('[data-audition-pitch]').forEach(el => el.addEventListener('click', () => {
      if (track) audio.auditionSynthNote(track, Number(el.dataset.auditionPitch));
    }));

    const prCanvas = rootEl.querySelector('#st-pr-canvas');
    if (prCanvas && clip && clip.kind === 'midi' && track) {
      const midi = clip.midi;
      const lenBeats = Math.max(4, midi.lengthBeats || 4);
      const snapFloor = b => prSnapBeats > 0 ? Math.max(0, Math.floor(b / prSnapBeats) * prSnapBeats) : Math.max(0, b);
      const snapRound = b => prSnapBeats > 0 ? Math.max(0, Math.round(b / prSnapBeats) * prSnapBeats) : Math.max(0, b);

      prCanvas.addEventListener('dblclick', e => {
        const noteEl = e.target.closest('[data-note-id]');
        if (!noteEl) return;
        const id = Number(noteEl.dataset.noteId);
        midi.notes = midi.notes.filter(n => n.id !== id);
        if (selectedNoteId === id) selectedNoteId = null;
        scheduleSave(); render();
      });

      prCanvas.addEventListener('pointerdown', e => {
        if (e.button !== 0) return;
        const rect = prCanvas.getBoundingClientRect();
        const resizeEl = e.target.closest('[data-resize-note]');
        const noteEl = e.target.closest('[data-note-id]');

        if (resizeEl) {
          e.preventDefault();
          const id = Number(resizeEl.dataset.resizeNote);
          const note = midi.notes.find(n => n.id === id);
          if (!note) return;
          selectedNoteId = id;
          const startX = e.clientX;
          const initDur = note.durationBeats || 0.25;
          const minDur = prSnapBeats > 0 ? prSnapBeats : 0.0625;
          const hostNote = prCanvas.querySelector(`[data-note-id="${id}"]`);
          const onMove = ev => {
            const dxBeats = (ev.clientX - startX) / prPxPerBeat;
            const rawDur = initDur + dxBeats;
            const nextDur = prSnapBeats > 0 ? Math.max(minDur, Math.round(rawDur / prSnapBeats) * prSnapBeats) : Math.max(minDur, rawDur);
            note.durationBeats = Math.min(lenBeats - note.startBeat, nextDur);
            if (hostNote) hostNote.style.width = `${Math.max(12, note.durationBeats * prPxPerBeat - 1)}px`;
          };
          const onUp = () => {
            window.removeEventListener('pointermove', onMove);
            window.removeEventListener('pointerup', onUp);
            scheduleSave(); render();
          };
          window.addEventListener('pointermove', onMove);
          window.addEventListener('pointerup', onUp);
          return;
        }

        if (noteEl) {
          e.preventDefault();
          const id = Number(noteEl.dataset.noteId);
          const note = midi.notes.find(n => n.id === id);
          if (!note) return;
          selectedNoteId = id;
          if (e.shiftKey) {
            note.isAccent = !note.isAccent;
            scheduleSave(); render();
            return;
          }
          const startX = e.clientX;
          const startY = e.clientY;
          const initStart = note.startBeat || 0;
          const initPitch = note.midiNote;
          let moved = false;
          const onMove = ev => {
            const dx = ev.clientX - startX;
            const dy = ev.clientY - startY;
            if (!moved && Math.hypot(dx, dy) < 4) return;
            moved = true;
            const targetStart = snapRound(initStart + dx / prPxPerBeat);
            note.startBeat = Math.max(0, Math.min(lenBeats - (note.durationBeats || 0.25), targetStart));
            const nextPitch = Math.max(PR_LOW_MIDI, Math.min(PR_HIGH_MIDI, initPitch - Math.round(dy / PR_ROW_H)));
            if (nextPitch !== note.midiNote) {
              note.midiNote = nextPitch;
              audio.auditionSynthNote(track, nextPitch, note.isAccent, 0.16);
            }
            noteEl.style.left = `${note.startBeat * prPxPerBeat}px`;
            noteEl.style.top = `${(PR_HIGH_MIDI - note.midiNote) * PR_ROW_H + 1}px`;
          };
          const onUp = () => {
            window.removeEventListener('pointermove', onMove);
            window.removeEventListener('pointerup', onUp);
            if (moved) scheduleSave();
            render();
          };
          window.addEventListener('pointermove', onMove);
          window.addEventListener('pointerup', onUp);
          return;
        }

        // Empty canvas click/drag -> Draw new note (drag right to create longer notes!)
        e.preventDefault();
        const x = Math.max(0, e.clientX - rect.left);
        const y = Math.max(0, e.clientY - rect.top);
        const row = Math.max(0, Math.min(PR_HIGH_MIDI - PR_LOW_MIDI, Math.floor(y / PR_ROW_H)));
        const pitch = PR_HIGH_MIDI - row;
        const startBeat = Math.min(lenBeats - 0.125, snapFloor(x / prPxPerBeat));
        const stepUnit = prSnapBeats > 0 ? prSnapBeats : 0.25;
        const defaultDur = Math.min(lenBeats - startBeat, prDrawLenBeats > 0 ? prDrawLenBeats : stepUnit);
        const nextId = midi.notes.reduce((m, n) => Math.max(m, n.id || 0), 0) + 1;
        const newNote = {
          id: nextId, midiNote: pitch, startBeat, durationBeats: defaultDur,
          velocity: e.shiftKey ? 0.96 : 0.85, isAccent: e.shiftKey
        };
        midi.notes.push(newNote);
        selectedNoteId = nextId;
        audio.auditionSynthNote(track, pitch, newNote.isAccent, Math.min(0.45, Math.max(0.16, defaultDur * 0.4)));

        // Live preview DOM bar while dragging to extend note length
        const preview = document.createElement('div');
        preview.className = `st-pr-note selected ${newNote.isAccent ? 'accent' : ''}`;
        preview.style.left = `${startBeat * prPxPerBeat}px`;
        preview.style.top = `${row * PR_ROW_H + 1}px`;
        preview.style.width = `${Math.max(12, defaultDur * prPxPerBeat - 1)}px`;
        preview.style.height = `${PR_ROW_H - 2}px`;
        preview.style.background = newNote.isAccent ? '#ffb331' : (COLOR_MAP[track.color] || COLOR_MAP.amber);
        prCanvas.appendChild(preview);

        const onMove = ev => {
          const curBeat = (ev.clientX - rect.left) / prPxPerBeat;
          const rawLen = curBeat - startBeat;
          if (rawLen > stepUnit * 0.6) {
            const snappedLen = prSnapBeats > 0
              ? Math.max(stepUnit, Math.ceil(rawLen / prSnapBeats) * prSnapBeats)
              : Math.max(0.125, rawLen);
            newNote.durationBeats = Math.min(lenBeats - startBeat, snappedLen);
            preview.style.width = `${Math.max(12, newNote.durationBeats * prPxPerBeat - 1)}px`;
          }
        };
        const onUp = () => {
          window.removeEventListener('pointermove', onMove);
          window.removeEventListener('pointerup', onUp);
          scheduleSave(); render();
        };
        window.addEventListener('pointermove', onMove);
        window.addEventListener('pointerup', onUp);
      });
    }

    // Track Area bindings
    rootEl.querySelector('#st-add-region')?.addEventListener('click', () => {
      if (!track) return;
      const nextStart = track.clips.reduce((m, c) => Math.max(m, c.startBeat + c.durationBeats), 0);
      addRegionToTrack(track, nextStart, 4);
    });
    rootEl.querySelectorAll('[data-lane-track]').forEach(lane => lane.addEventListener('dblclick', e => {
      if (e.target.closest('.st-region')) return;
      const t = project.tracks.find(x => x.id === lane.dataset.laneTrack);
      if (!t) return;
      const rect = lane.getBoundingClientRect();
      const beat = Math.floor(Math.max(0, (e.clientX - rect.left) / PX_PER_BEAT) / 4) * 4;
      addRegionToTrack(t, beat, 4);
    }));
    rootEl.querySelectorAll('[data-select-clip]').forEach(el => el.addEventListener('click', e => {
      if (e.target.closest('button')) return;
      const [tid, cid] = el.dataset.selectClip.split(':');
      project.selectedTrackID = tid;
      project.selectedClipID = cid;
      render();
    }));
    rootEl.querySelectorAll('[data-clip-move]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      const [tid, cid, dStr] = btn.dataset.clipMove.split(':');
      const t = project.tracks.find(x => x.id === tid);
      const c = t?.clips.find(x => x.id === cid);
      if (c) { c.startBeat = Math.max(0, c.startBeat + Number(dStr)); scheduleSave(); render(); }
    }));
    rootEl.querySelectorAll('[data-clip-len]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      const [tid, cid, dStr] = btn.dataset.clipLen.split(':');
      const t = project.tracks.find(x => x.id === tid);
      const c = t?.clips.find(x => x.id === cid);
      if (c) { c.durationBeats = Math.max(4, c.durationBeats + Number(dStr)); scheduleSave(); render(); }
    }));
    rootEl.querySelectorAll('[data-clip-del]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      const [tid, cid] = btn.dataset.clipDel.split(':');
      const t = project.tracks.find(x => x.id === tid);
      if (t) { t.clips = t.clips.filter(x => x.id !== cid); scheduleSave(); render(); }
    }));

    // Bottom Dock Mode Tabs & Top-Bar Mixer / FX quick buttons
    rootEl.querySelectorAll('[data-dock-mode]').forEach(btn => btn.addEventListener('click', () => {
      bottomDockMode = btn.dataset.dockMode;
      render();
    }));
    rootEl.querySelector('#st-toggle-mixer')?.addEventListener('click', () => {
      bottomDockMode = (bottomDockMode === 'mixer' || bottomDockMode === 'mixfx') ? 'arrangement' : 'mixer';
      render();
    });
    rootEl.querySelector('#st-toggle-fx')?.addEventListener('click', () => {
      bottomDockMode = (bottomDockMode === 'effects' || bottomDockMode === 'mixfx') ? 'arrangement' : 'effects';
      render();
    });
    rootEl.querySelector('#st-clear-mutes')?.addEventListener('click', () => {
      project.tracks.forEach(t => { t.mixer.muted = false; });
      scheduleSave(); render();
    });
    rootEl.querySelector('#st-clear-solos')?.addEventListener('click', () => {
      project.tracks.forEach(t => { t.mixer.soloed = false; });
      scheduleSave(); render();
    });

    // Per-Track Insert & Send routing buttons ("Einschleifen")
    rootEl.querySelectorAll('[data-track-fx]').forEach(btn => btn.addEventListener('click', e => {
      e.stopPropagation();
      const [tid, key] = btn.dataset.trackFx.split(':');
      const t = project.tracks.find(x => x.id === tid);
      if (!t) return;
      if (key === 'delaySend') t.mixer.delaySend = (t.mixer.delaySend || 0) > 0.01 ? 0 : 0.35;
      else t.mixer[key] = !t.mixer[key];
      scheduleSave(); render();
    }));

    // Main Mixer Channel Knobs
    wireStudioKnobs('[data-mix-knob]', (btn, val) => {
      const [tid, key] = btn.dataset.mixKnob.split(':');
      const t = project.tracks.find(x => x.id === tid);
      if (t) { t.mixer[key] = val; scheduleSave(); }
      if (key === 'pan') return val < 0.48 ? `L${Math.round((0.5 - val) * 200)}` : (val > 0.52 ? `R${Math.round((val - 0.5) * 200)}` : 'C');
      return `${Math.round(val * 100)}%`;
    });

    // Global Master FX Toggles, Steppers & Knobs
    rootEl.querySelectorAll('[data-mfx-toggle]').forEach(btn => btn.addEventListener('click', () => {
      const key = btn.dataset.mfxToggle;
      project.masterFX[key] = !project.masterFX[key];
      audio.updateMasterFX();
      scheduleSave(); render();
    }));
    rootEl.querySelectorAll('[data-mfx-set]').forEach(btn => btn.addEventListener('click', () => {
      const [key, raw] = btn.dataset.mfxSet.split(':');
      project.masterFX[key] = raw === 'true';
      audio.updateMasterFX();
      scheduleSave(); render();
    }));
    rootEl.querySelectorAll('[data-mfx-step]').forEach(btn => btn.addEventListener('click', () => {
      const [key, deltaStr] = btn.dataset.mfxStep.split(':');
      const delta = Number(deltaStr);
      if (key === 'pcfPattern') project.masterFX.pcfPattern = Math.max(0, Math.min(54, (project.masterFX.pcfPattern || 0) + delta));
      else if (key === 'delaySteps') project.masterFX.delaySteps = Math.max(1, Math.min(16, (project.masterFX.delaySteps || 3) + delta));
      audio.updateMasterFX();
      scheduleSave(); render();
    }));
    wireStudioKnobs('[data-mfx-knob]', (btn, val) => {
      const key = btn.dataset.mfxKnob;
      project.masterFX[key] = val;
      audio.updateMasterFX();
      scheduleSave();
      return `${Math.round(val * 100)}%`;
    });
  }

  function addRegionToTrack(track, startBeat, durationBeats) {
    let clip;
    if (track.kind === 'drums') {
      const dp = M.makeDrumPattern(`${track.name} ${Object.keys(project.drumPatterns).length + 1}`, 16);
      project.drumPatterns[dp.id] = dp;
      clip = { id: M.uid('cl'), name: dp.name, startBeat, durationBeats, contentOffsetBeats: 0, loopEnabled: true, kind: 'drumPattern', patternID: dp.id };
    } else {
      clip = { id: M.uid('cl'), name: `${track.name} MIDI`, startBeat, durationBeats, contentOffsetBeats: 0, loopEnabled: true, kind: 'midi', midi: { lengthBeats: durationBeats, notes: [] } };
    }
    track.clips.push(clip);
    project.selectedTrackID = track.id;
    project.selectedClipID = clip.id;
    scheduleSave(); render();
  }

  // Keyboard live playing & free recording for Studio Mode
  const KEY_SEMI = { a: 0, w: 1, s: 2, e: 3, d: 4, f: 5, t: 6, g: 7, z: 8, h: 9, u: 10, j: 11, k: 12, o: 13, l: 14, p: 15 };
  window.addEventListener('keydown', async e => {
    // Strictly only handle shortcuts when Studio Mode is the currently visible view
    if (!rootEl || rootEl.classList.contains('hidden') || rootEl.offsetParent === null) return;
    if (e.target && ['INPUT', 'SELECT', 'TEXTAREA'].includes(e.target.tagName)) return;
    if (e.target?.closest?.('dialog')) return;
    if (e.code === 'Space') {
      e.preventDefault();
      e.stopImmediatePropagation();
      if (e.repeat) return;
      if (audio.playing) audio.stop(); else await audio.start();
      render();
      return;
    }
    if ((e.key === 'Backspace' || e.key === 'Delete') && selectedNoteId != null) {
      const tr = selectedTrack();
      const cl = selectedClip(tr);
      if (cl && cl.kind === 'midi') {
        e.preventDefault();
        cl.midi.notes = cl.midi.notes.filter(n => n.id !== selectedNoteId);
        selectedNoteId = null;
        scheduleSave(); render();
        return;
      }
    }
    if (e.key.toLowerCase() === 'q' && !e.metaKey && !e.ctrlKey) {
      const tr = selectedTrack();
      const cl = selectedClip(tr);
      if (cl && cl.kind === 'midi') {
        e.preventDefault();
        M.quantizeMidiRegion(cl.midi, prSnapBeats > 0 ? prSnapBeats : 0.25, true);
        scheduleSave(); render();
        return;
      }
    }
    if (e.repeat) return;
    const semi = KEY_SEMI[e.key.toLowerCase()];
    if (semi === undefined) return;
    const target = project.tracks.find(t => t.mixer.recordArmed && t.kind === 'synth') || selectedTrack();
    if (!target || target.kind !== 'synth') return;
    const midi = 48 + semi;
    await audio.liveNoteOn(target, midi);
    if (recording && audio.playing) {
      let clip = target.clips.find(c => c.kind === 'midi' && audio.playheadBeat >= c.startBeat && audio.playheadBeat < c.startBeat + c.durationBeats);
      if (!clip) {
        const barStart = Math.floor(audio.playheadBeat / 4) * 4;
        clip = { id: M.uid('cl'), name: 'Aufnahme', startBeat: barStart, durationBeats: 4, contentOffsetBeats: 0, loopEnabled: false, kind: 'midi', midi: { lengthBeats: 4, notes: [] } };
        target.clips.push(clip);
        project.selectedClipID = clip.id;
      }
      const localStart = Math.max(0, audio.playheadBeat - clip.startBeat);
      const nextId = clip.midi.notes.reduce((m, n) => Math.max(m, n.id || 0), 0) + 1;
      const noteObj = { id: nextId, midiNote: midi, startBeat: localStart, durationBeats: 0.25, velocity: 0.9, isAccent: false };
      clip.midi.notes.push(noteObj);
      activeRecNote = { key: e.key.toLowerCase(), noteObj, startBeat: audio.playheadBeat, clip };
      scheduleSave();
    }
  });

  window.addEventListener('keyup', e => {
    if (!rootEl || rootEl.classList.contains('hidden')) return;
    const semi = KEY_SEMI[e.key.toLowerCase()];
    if (semi === undefined) return;
    const target = project.tracks.find(t => t.mixer.recordArmed && t.kind === 'synth') || selectedTrack();
    if (target && target.kind === 'synth') audio.liveNoteOff(target, 48 + semi);
    if (activeRecNote && activeRecNote.key === e.key.toLowerCase()) {
      activeRecNote.noteObj.durationBeats = Math.max(0.125, audio.playheadBeat - activeRecNote.startBeat);
      activeRecNote = null;
      scheduleSave();
      render();
    }
  });

  root.RedbirdStudioApp = {
    mount(container, opts = {}) {
      rootEl = container;
      onSwitchToClassic = opts.onSwitchToClassic || null;
      render();
    },
    stop() { audio.stop(); }
  };

  // Auto-mount if standalone studio.html container is present
  document.addEventListener('DOMContentLoaded', () => {
    const standalone = document.getElementById('studio-standalone-root');
    if (standalone) {
      root.RedbirdStudioApp.mount(standalone);
    }
    const classicSwitchBtn = document.getElementById('open-studio-mode');
    const inlineRoot = document.getElementById('studio-inline-root');
    const classicMain = document.querySelector('main.studio');
    if (classicSwitchBtn && inlineRoot && classicMain) {
      classicSwitchBtn.addEventListener('click', () => {
        document.getElementById('stop')?.click();
        classicMain.style.display = 'none';
        inlineRoot.classList.remove('hidden');
        root.RedbirdStudioApp.mount(inlineRoot, {
          onSwitchToClassic: () => {
            inlineRoot.classList.add('hidden');
            classicMain.style.display = '';
          }
        });
      });
    }
  });
})(typeof globalThis !== 'undefined' ? globalThis : window);
