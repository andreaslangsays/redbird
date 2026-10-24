# PCF bus insertion decisions

The four PCF route flags are independent in application, preset/state validation,
AU parameter storage, telemetry, ReferenceEngine, legacy RenderKernel and native
C++. Compressor routing remains exclusive.

Every backend processes one stereo PCF insert per sample, regardless of the
number of selected devices. When no audible route is selected, all backends
process silent input and discard the output so the filter integrators naturally
decay through a mute instead of replaying stored ringing after unmute. Legacy
also advances its envelope this way; reference/native envelopes advance
independently of the audio filter.

The single audible source case retains its previous insert position. In legacy,
source generation includes the source fader/pan, followed by distortion, PCF,
source compressor and delay send. Reference/native use distortion, pan/headroom,
PCF, source compressor, source fader and delay send. Muted or zero-fader selected
sources do not excite PCF or select the multi-source path.

For multiple audible selected sources, distortion and any assigned source
compressor remain per-source, followed by each source's fader/pan where applicable.
Individual delay sends are taken here, before the common PCF insert. Selected
signals are summed without normalization and processed once; unselected signals
join the master directly. Thus enabling a second audible PCF source moves the
assigned source compressor and the sends before the PCF. This prevents arbitrary
splitting of one filtered signal back into individual device outputs or sends.
Master compressor and delay return positions are preserved.

Native AU multi-output routing preserves dry full-device/stem outputs when
multiple sources select PCF. Only the source residual that remains assigned to
the master enters the common master PCF return: selected full outputs are excluded,
and selected drum stems are subtracted using the existing dry-stem convention.
This prevents a source assigned to a separate output being duplicated on the
master. A combined nonlinear/shared PCF result cannot be represented as separate
wet source stems. Single-source AU output behavior remains unchanged.

The static preview reads the legacy PCFFilter factory data or the original
variable-period/grid data used by ReferenceEngine and verified against native
C++ tables. It shares legacy decay/cutoff calculations and reference decay/cutoff
calculations. The native amount scale is 1, the reference scale is 0.5. It shows
one steady repeated cycle, including decay from the previous cycle before the
first trigger. It is independent of playback and effect power. Q and LP/BP do
not alter cutoff motion. Calculations and Canvas drawing stay on the UI thread.
