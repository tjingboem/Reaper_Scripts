# Reaper_Scripts — manual

A collection of small, standalone JSFX effects and ReaScripts — each one
a single-purpose utility, not a full tool with its own repo (those live
separately: MidiCloud, ReaSamp, MidiLog, etc., each in their own
`~/Downloads/<Name>` repo with a direct GitHub remote). If something
here grows past single-script weight — gains a companion file, its own
manual, ongoing feature work — it graduates out into its own repo
rather than staying here (MidiLog did exactly that, 7 Aug 2026).

## JSFX

Each effect has a full manual in `JSFX/doc/`, named after the script.
The entries below are one-paragraph summaries; the manuals carry the
setup detail, the reasoning, and the known bugs.

**MIDI CC+ Remapper** — remaps MIDI expression messages into different
CC numbers, channels, and value ranges. Four independent remap
sections, each with its own input/output scaling: CC → CC (with an
input channel filter), Polyphonic Aftertouch → CC, Channel Pressure →
CC, and Pitchbend → CC (14-bit input scaled down to a 7-bit CC value).
Useful for adapting a controller's expression output to whatever a
downstream instrument actually expects.

**MPE Reduce** — folds a wide MPE zone onto a smaller block of MIDI
channels using per-note voice allocation: each note-on takes a free
output channel and holds it until note-off, so its pitch bend, pressure
and CC74 stay its own instead of colliding with another note's.
Configurable output start channel and channel count, a global-channel
policy (drop / first channel / broadcast to the whole range), and a
choice of stealing the oldest note or ignoring the new one when all
channels are busy. On allocation it replays the input channel's latched
bend/CC74/pressure onto the assigned channel, since MPE controllers send
those *before* the note-on. Written 29 Aug 2026 to replace **MPE channel
Remapper**, whose stateless `(ch-1) % N` fold was only correct when at
most one note sounded at a time; the use case is driving multitimbral
hardware (N parts, same patch on each) from a Seaboard on Linux, where
ROLI Dashboard can't narrow the zone at the source. Its manual covers
setup, the pitch-bend-range trap, and the latch/replay design.

**Randomize MIDI Channel for Notes** — scatters incoming note MIDI
across a channel range (configurable min/max, 1-16) using one of three
assignment strategies: Cyclic, Swing, or Random (seeded). This is the
direct precedent for MidiCloud's At Will channel mode (7 Aug 2026) —
same idea (channel diversification for multi-timbral triggering, not
expression isolation), applied here to live MIDI input generally rather
than a captured buffer. Only notes are rechanneled — CC/bend/pressure
stay on their original channel, so this scatters notes rather than
distributing full per-note expression (for that, use MPE Reduce). An
MPE Mode switch (added 15 Sept 2026) reserves channel 1 as Global and
excludes it from assignment, matching the "16 independent voices, or 15
+ channel 1 Global" split ReaSamp and Scanned2 both use internally.

**MPE Scaler** — reshapes MPE expression data (Note-On Velocity,
Channel Pressure, CC74 Brightness, Pitch Bend) through independent
per-parameter response curves (Linear/Exponential/Logarithmic/S-curve),
each with its own amount/scale/offset and, for pitch bend, a
configurable dead zone. Includes a live scrolling event log (`@gfx`)
showing the last ~90 messages across three columns, color-coded by
parameter type, with old→new values and inter-event timing — useful
for seeing exactly what a curve is doing to real incoming gestures, not
just guessing from the knob position.

## Lua

Empty. The `Lua/` directory is where ReaScripts would go; nothing lives
there yet, and git won't preserve the folder while it holds no tracked
files.
