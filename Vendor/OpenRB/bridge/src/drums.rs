use std::sync::Arc;

use orb_engine::frame::{Block, ChannelDevice};
use orb_engine::process::{DrumCounters, ProcessState};
use orb_engine::samples::{COUNT, FIRST_ID, Retired, Sample, SampleSet};
use orb_engine::{tr808::Tr808, tr909::Tr909};

enum Device {
    Eight(Tr808),
    Nine(Tr909),
}

pub struct DrumBridge {
    device: Device,
    bank: Vec<Arc<Sample>>,
    process: ProcessState,
}

impl DrumBridge {
    pub(crate) fn new(machine: u8, samples: Arc<SampleSet>) -> Self {
        let process = ProcessState::new();
        let bank = (0..COUNT)
            .map(|i| samples.shared(FIRST_ID + i as u16))
            .collect();
        let device = if machine == 2 {
            Device::Eight(Tr808::new(samples, process.clone()))
        } else {
            Device::Nine(Tr909::new(samples, process.clone()))
        };
        Self {
            device,
            bank,
            process,
        }
    }

    fn device(&mut self) -> &mut dyn ChannelDevice {
        match &mut self.device {
            Device::Eight(device) => device,
            Device::Nine(device) => device,
        }
    }

    fn controls(&mut self, controls: &[u8; 30]) {
        match &mut self.device {
            Device::Eight(device) => device.live[..29].copy_from_slice(&controls[..29]),
            Device::Nine(device) => device.live[..30].copy_from_slice(controls),
        }
    }

    #[cfg(test)]
    pub(crate) fn control(&mut self, index: usize, value: u8) {
        match &mut self.device {
            Device::Eight(device) if index < 29 => device.live[index] = value,
            Device::Nine(device) => device.live[index] = value,
            _ => {}
        }
    }

    pub(crate) fn step(&mut self, row: &[u8; 12], flam: bool) {
        match &mut self.device {
            Device::Eight(device) => device.play_row(row),
            Device::Nine(device) => device.play_row(row, flam),
        }
    }

    pub(crate) fn render(&mut self, out: &mut [Block; 5]) {
        match &mut self.device {
            Device::Eight(device) => device.render_grouped(out),
            Device::Nine(device) => device.render_grouped(out),
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_drums_create(machine: u8) -> Box<DrumBridge> {
    let silent = Arc::new(Sample::from_audio(&[]));
    let samples = Arc::new(SampleSet::from_shared(vec![silent; COUNT]));
    Box::new(DrumBridge::new(machine, samples))
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_drums_destroy(_: Box<DrumBridge>) {}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_drums_reset(drums: &mut DrumBridge) {
    drums.device().silence();
    drums.process.set_drum_counters(DrumCounters::default());
}

// This is the host-side sample loading path. All owning allocations and drops
// happen here; the live SampleSet retains each Arc throughout rendering.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn redbird_openrb_drums_load(
    drums: &mut DrumBridge,
    id: u16,
    data: *const f32,
    count: u32,
    source_rate: f64,
) {
    let Some(index) = id
        .checked_sub(FIRST_ID)
        .map(usize::from)
        .filter(|&i| i < COUNT)
    else {
        return;
    };
    if data.is_null() || count == 0 {
        return;
    }
    // The C++ caller keeps the validated input buffer alive for this call.
    let input = unsafe { std::slice::from_raw_parts(data, count as usize) };
    let (pcm, scale) = prepare_pcm(input, source_rate);
    drums.bank[index] = Arc::new(Sample::from_scaled_audio(&pcm, scale));
    let bank = Arc::new(SampleSet::from_shared(drums.bank.clone()));
    drums.device().set_samples(&bank, &mut Retired::default());
}

fn prepare_pcm(input: &[f32], source_rate: f64) -> (Vec<i16>, f32) {
    // Preserve baked Float32 gain above unity without clipping the PCM source.
    let gain = input
        .iter()
        .filter(|sample| sample.is_finite())
        .fold(1.0_f32, |peak, sample| peak.max(sample.abs()));
    let quantize = |sample: f32| (sample / gain * 32768.0).round() as i16;
    const MAX_FRAMES: usize = 0xFF_0000; // Leave headroom for a pitched voice's final DSP block.
    if !source_rate.is_finite() || source_rate <= 0.0 || source_rate == 44100.0 {
        return (
            input
                .iter()
                .take(MAX_FRAMES)
                .copied()
                .map(quantize)
                .collect(),
            gain,
        );
    }
    // OpenRB reads its PCM at 44.1 kHz. Preserve the duration of imported
    // samples; factory samples already run at the original rate.
    let ratio = source_rate.clamp(1000.0, 768_000.0) / 44100.0;
    let count = ((input.len() as f64 / ratio).ceil() as usize).min(MAX_FRAMES);
    let pcm = (0..count)
        .map(|index| {
            let offset = index as f64 * ratio;
            let first = (offset as usize).min(input.len() - 1);
            let second = (first + 1).min(input.len() - 1);
            let frac = offset.fract() as f32;
            quantize(input[first] + frac * (input[second] - input[first]))
        })
        .collect();
    (pcm, gain)
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_drums_step(
    drums: &mut DrumBridge,
    controls: &[u8; 30],
    row: &[u8; 12],
    flam: bool,
) {
    drums.controls(controls);
    drums.step(row, flam);
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_drums_hit(
    drums: &mut DrumBridge,
    controls: &[u8; 30],
    instrument: u8,
    gain: f32,
) {
    if !(1..=11).contains(&instrument) || !gain.is_finite() || gain <= 0.0 {
        return;
    }
    drums.controls(controls);
    match &mut drums.device {
        Device::Eight(device) => device.hit_at_gain(usize::from(instrument), gain),
        Device::Nine(device) => device.hit_at_gain(usize::from(instrument), gain),
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_drums_choke(drums: &mut DrumBridge) {
    match &mut drums.device {
        Device::Eight(device) => device.choke_open_hat(),
        Device::Nine(device) => device.choke_open_hat(),
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_drums_render(drums: &mut DrumBridge, out: &mut [Block; 5]) {
    drums.render(out);
}
