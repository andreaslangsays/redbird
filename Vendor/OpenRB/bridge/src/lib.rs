mod drums;

use std::sync::OnceLock;

use orb_engine::frame::{Block, BlockContext, ChannelDevice, SongDevice};
use orb_engine::tables::Tables;
use orb_engine::tb303::{MIDI_C, TUNE, Tb303};

static TABLES: OnceLock<Tables> = OnceLock::new();

pub struct Voice {
    device: Tb303,
    tables: &'static Tables,
    note: Option<u8>,
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_create() -> Box<Voice> {
    Box::new(Voice {
        device: Tb303::new(),
        tables: TABLES.get_or_init(Tables::new),
        note: None,
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_destroy(_: Box<Voice>) {}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_reset(voice: &mut Voice) {
    voice.device.reset();
    voice.note = None;
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_control(voice: &mut Voice, control: u8, value: u8) {
    let value = value.min(127);
    let retune = control as usize == TUNE && value != voice.device.live[TUNE];
    voice.device.set_param(control, value);
    if let Some(note) = voice.note.filter(|_| retune) {
        let (semitone, tune) = pitch(voice, note);
        let target = ((64 * (semitone + tune) + 3072) * 16) as u32;
        if voice.device.pitch == voice.device.pitch_target {
            voice.device.pitch = target;
        }
        voice.device.pitch_target = target;
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_note(
    voice: &mut Voice,
    note: u8,
    accent: bool,
    legato: bool,
    rest: bool,
    retrigger: bool,
) {
    let (semitone, _) = pitch(voice, note);
    let down = ((-semitone).max(0) + 11) / 12;
    let key = (semitone + down * 12) as u8;
    voice.device.slide = legato && !rest;
    if rest {
        voice.device.note_off();
    }
    voice
        .device
        .note_on([key, 0, accent as u8, 0, down as u8, rest as u8]);
    if retrigger {
        // Redbird releases the gate on a sliding rest, then starts a new
        // envelope on the following note while keeping the pitch glide.
        voice.device.env = 1.0;
        voice.device.retrig = true;
    }
    voice.note = Some(note);
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_release(voice: &mut Voice) {
    voice.device.note_off();
}

#[unsafe(no_mangle)]
pub extern "C" fn redbird_openrb_render_block(voice: &mut Voice, out: &mut Block) {
    let context = BlockContext {
        tables: voice.tables,
        meter_index: 0,
        tempo: 120_000,
        tick: 0,
        stack_word: None,
    };
    voice.device.process(out, &context);
}

// Match the tuning table used by OpenRB’s own note-on calculation.
fn pitch(voice: &Voice, note: u8) -> (i32, i32) {
    let tune = i32::from(orb_engine::tb303::TUNE_TABLE[(voice.device.live[TUNE] >> 2) as usize]);
    let semitone = i32::from(note.min(127)) - MIDI_C;
    (semitone, tune)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn native_blocks_match_direct_openrb_step_rendering() {
        let mut reference = redbird_openrb_create();
        let mut bridged = redbird_openrb_create();
        let mut expected = [0.0; 64];
        let mut actual = [0.0; 64];
        for (note, accent, legato) in [(36, false, false), (49, true, true), (33, false, false)] {
            let (key, down) = if note < 36 {
                (note - 24, 1)
            } else {
                (note - 36, 0)
            };
            reference.device.slide = legato;
            reference.device.note_on([key, 0, accent as u8, 0, down, 0]);
            redbird_openrb_note(&mut bridged, note, accent, legato, false, false);
            for _ in 0..8 {
                redbird_openrb_render_block(&mut reference, &mut expected);
                redbird_openrb_render_block(&mut bridged, &mut actual);
                assert_eq!(actual, expected);
            }
        }
    }

    #[test]
    fn tuning_and_midi_extremes_stay_inside_the_pitch_table() {
        let mut voice = redbird_openrb_create();
        for note in [0, 36, 83, 84, 126, 127] {
            for tune in [0, 64, 127] {
                redbird_openrb_control(&mut voice, TUNE as u8, tune);
                redbird_openrb_note(&mut voice, note, true, true, false, false);
                let mut out = [0.0; 64];
                redbird_openrb_render_block(&mut voice, &mut out);
                assert!(out.into_iter().all(f32::is_finite));
            }
        }
    }
}

#[cfg(test)]
mod drum_tests;
