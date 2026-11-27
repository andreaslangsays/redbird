use super::*;
use crate::drums::*;
use orb_engine::process::ProcessState;
use orb_engine::samples::{COUNT, Sample, SampleSet};
use orb_engine::{tr808::Tr808, tr909::Tr909};
use std::sync::Arc;

#[test]
fn bridge_matches_openrb_steps_with_retriggers_accent_and_choke() {
    for machine in [2, 3] {
        let assets: Vec<Vec<i16>> = (0..COUNT)
            .map(|id| {
                (0..6000)
                    .map(|i| ((i * (id + 11) * 937 + id * 197) % 20_019) as i16 - 10_009)
                    .collect()
            })
            .collect();
        let samples = Arc::new(SampleSet::from_samples(
            assets.iter().map(|pcm| Sample::from_audio(pcm)).collect(),
        ));
        let mut bridge = DrumBridge::new(machine, samples.clone());
        let mut expected: Box<dyn ChannelDevice> = if machine == 2 {
            Box::new(Tr808::new(samples, ProcessState::new()))
        } else {
            Box::new(Tr909::new(samples, ProcessState::new()))
        };
        expected.start(0);
        let source = expected.live().to_vec();
        let mut controls = [0; 30];
        controls[..source.len().min(30)].copy_from_slice(&source[..source.len().min(30)]);
        for (index, value) in controls.iter().copied().enumerate() {
            bridge.control(index, value);
        }
        let mut pattern = [0; 12];
        for (row, instruments) in [
            (0, &[1, 2, 3, 6, 7, 9, 10][..]),
            (1, &[1, 2, 8, 9, 10, 11][..]),
            (2, &[2, 4, 5, 6, 7, 8, 11][..]),
        ] {
            pattern.fill(0);
            pattern[0] = row as u8 % 2;
            for &instrument in instruments {
                pattern[instrument] = if machine == 3 && instrument == 2 {
                    2
                } else {
                    1
                };
            }
            let at = 2 + 12 * row;
            expected.patterns_mut().unwrap()[at..at + 12].copy_from_slice(&pattern);
            expected.step((row * 48) as i32, (row * 48) as i32, 120_000);
            bridge.step(&pattern, false);
            for _ in 0..5 {
                let mut reference = [0.0; 64];
                let mut output = [[0.0; 64]; 5];
                expected.process(
                    &mut reference,
                    &BlockContext {
                        tables: TABLES.get_or_init(Tables::new),
                        meter_index: 0,
                        tempo: 120_000,
                        tick: 0,
                        stack_word: None,
                    },
                );
                bridge.render(&mut output);
                assert_eq!(reference, output[0], "TR-{machine}, step {row}");
                assert!(reference.iter().zip(0..64).all(|(sample, i)| {
                    let sum = output[1..].iter().map(|channel| channel[i]).sum::<f32>();
                    (sample - sum).abs() < 2e-6
                }));
            }
        }
    }
}
