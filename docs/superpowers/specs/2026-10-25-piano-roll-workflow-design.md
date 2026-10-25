# Safe, modeless piano rolls

Approved by the user in chat on 2026-10-25, including release to origin/main and installer generation.

Empty-space click inserts using the last edited duration. Horizontal drawing sets a new duration. Note bodies select/move; right edges resize. Pointer gestures never delete. Only Command-Backspace deletes the selected note in the focused roll, with no repeat and no interception of text editing. Remove destructive roll buttons and tool modes. Selected-note velocity remains editable numerically/by slider; Option-drag adjusts velocity directly in the free roll. Snap Off allows arbitrary lengths. Drawing previews commit on release and cancel on Escape, scroll, viewport or pattern changes. Remember actual edited duration, including non-preset values.

Classic 303 keeps its one-note-per-step/gate semantics and binary Accent dynamics. Drawing and resizing stay within one step, horizontal movement must not overwrite occupied steps. Free notes retain continuous MIDI velocity and arbitrary lengths. Existing pattern representations, audio behavior and backward compatibility remain intact.

## Approaches

Chosen: context-sensitive pointer actions in both existing editors, sharing a focus-aware native input surface. Preserve separate step and free models. Alternative: consolidate into the free-note model, rejected because it changes classic 303 sequencing. Alternative: retain tool modes and add shortcuts, rejected because it does not meet the requested workflow.

Release: increment app, AU and installer metadata together after verification; commit and push main without force; build the existing installer with the embedded AUv3.
