# MPE Reduce — manual

`MPE Reduce.jsfx` folds a wide MPE zone onto a smaller block of MIDI
channels, so an MPE controller can drive a multitimbral synth that only
offers a handful of parts. Written 29 Aug 2026, replacing **MPE channel
Remapper** (still recoverable at commit `1d795c3`).

The originating case: a Seaboard sending a default 15-channel lower
zone, into older hardware offering 8 patches on 8 MIDI channels. Load
the same patch into all 8 parts and you have an 8-voice MPE instrument
— each part is one note, with its own bend, pressure and slide. That
only works if the fold is aware of which notes are actually sounding,
which is the whole reason this file exists.

## Why allocation, and not arithmetic

The predecessor did the fold with one stateless line:

```eel
new_ch = ((ch - 1) % note_ch_count) + 1;
```

That is correct only when at most one note sounds at a time. MPE
controllers hand out member channels round-robin, so with 8 output
channels, input channels 2 and 10 both land on the same part. Hold
those two notes together and their pitch bend, pressure and CC74 are
now fighting over one channel — and either note-off silences both.
Chords are the entire point of an 8-part rig, and chords are exactly
what the modulo breaks.

So the fold has to be a **voice allocator**: a note-on claims a free
output channel and owns it until its note-off, and every subsequent
message on that input channel is routed through the recorded mapping.
Nothing is derived from the channel number itself.

The old script kept one genuinely useful behaviour — with `N = 1` and
strictly monophonic playing it was a working MPE-to-single-channel
converter, Seaboard into an old mono bass with full expression. That
case survives here as Start channel = target, Channels = 1.

## Sliders

**Start channel** (1–16) and **Channels** (1–16) define the output
block; `Channels` is clamped so the block can't run past 16. Defaults
are 1 and 8. Two sliders rather than one because hardware part
numbering varies — parts on channels 1–8 and an MPE zone on 2–9 are
both common, and the offset matters.

**Global channel (ch 1)** — what to do with the MPE master channel.
*Drop*, *First channel*, or *Broadcast* (the default). Broadcast is
usually right: the master channel carries sustain pedal, RPNs and
master bend, all of which are meant for the whole zone, and a pedal
should hold the entire chord rather than one part. Notes arriving on
the master channel are an exception — broadcasting those would sound
the same note on every part — so they go to the first output channel
only.

**When all channels busy** — *Steal oldest* (default) or *Ignore new
note*. Stealing sends the victim's note-off before reassigning, so no
note hangs.

## Latch and replay

The one non-obvious piece. MPE controllers send a note's initial pitch
bend, CC74 and pressure **before** the note-on, to place the note
correctly at onset. At that moment the input channel has no mapping
yet, so those messages have nowhere to go.

Dropping them makes every note start at the centre of the keywave
regardless of where you actually put your finger. Routing them through
a stale mapping is worse — they land on some other note's channel.

So the last bend, pressure and CC74 seen on each *input* channel are
latched (`l_bend`, `l_press`, `l_cc74`), and replayed onto the output
channel at the moment of allocation, immediately before the note-on.
This doubles as the neutral reset that channel reuse needs: without it
a recycled part inherits the previous note's bend and the new note
starts detuned.

## Setting it up

1. Load the same patch into all N parts of the synth, one MIDI channel
   each, and set each part monophonic if it has the option — one note
   per part is the model here.
2. Insert MPE Reduce on the track feeding the synth. Set Start channel
   and Channels to match the parts.
3. **Fix the pitch bend range before judging the sound.** This is the
   one that makes an otherwise correct setup seem broken. MPE assumes
   ±48 semitones per note; old hardware defaults to ±2. Every slide
   will be off by more than an octave until they agree. Set each part
   as high as it goes (often ±12 or ±24) and match the controller to
   it. Rescaling in software instead doesn't work — the gain needed is
   greater than 1, so full-throw bend clips at the rail.
4. **Remap CC74** if the synth ignores it, which most pre-MPE gear
   does. Chain `MIDI CC+ Remapper` after this one and land it on
   filter cutoff or mod wheel.
5. Check that channel pressure is routed to something in the patch.
   Supported per-part on most older gear, but usually to nothing by
   default.

### Sending RPNs without Dashboard

ROLI Dashboard is Mac/Windows only, so on Linux the Seaboard's zone and
bend range can't be configured at the source — which is why the fold
has to happen here at all. Bend range can still be set on the *synth*
side from REAPER by sending the pitch-bend-sensitivity RPN:

```
CC101 = 0, CC100 = 0, CC6 = <semitones>
```

With Broadcast on, one send on channel 1 reaches every part at once.

The same route is worth a try for the MPE Configuration Message (RPN 6
on channel 1) aimed back at the controller — MPE devices are supposed
to accept an incoming MCM and reconfigure their own zone, which would
narrow the Seaboard at the source and make this plugin unnecessary.
Whether the RISE actually honours one over USB is untested here.

## Limits

- **Two notes on one input channel, then a steal.** Only the last note
  on that channel gets its note-off; the other hangs until the next
  slider change. MPE puts one note per member channel, so this needs a
  controller doing something unusual to trigger.
- **Release tails.** One note per part means a stolen channel cuts its
  own tail. Audible on slow patches with N notes already down; inherent
  to the approach, not fixable here.
- **Unmapped member-channel messages are dropped**, apart from the three
  latched ones. A CC arriving on a member channel with no note sounding
  has no defensible destination.
- **Changing Start channel or Channels releases all held notes.** Stale
  mappings could otherwise point outside the new range and hang.

## Memory layout

Eight 16-entry arrays, indexed by channel (0 = MIDI channel 1):

| Base | Array | Indexed by | Holds |
|-----|-----------|--------|--------------------------------|
| 0 | `m_out` | input | assigned output channel, -1 = unmapped |
| 16 | `m_cnt` | input | notes currently held |
| 32 | `o_in` | output | owning input channel, -1 = free |
| 48 | `o_age` | output | allocation serial, for stealing |
| 64 | `o_note` | output | note sounding, -1 = none |
| 80 | `l_bend` | input | last pitch bend, 14-bit |
| 96 | `l_press` | input | last channel pressure |
| 112 | `l_cc74` | input | last CC74 |

`m_out` and `o_in` are inverses of each other and must be updated
together — allocation, note-off and stealing are the three places that
touch both, and a mismatch leaks an output channel permanently.

## Status

Compiles and runs. Verified 29 Aug 2026 against a 6.8-second, 232-note
generated stream (ReaMaskM, spread over channels 2-16) by logging the
same take before and after with MidiLog and pairing the two exports
event for event:

- 232 note-ons in, 232 out; no hanging notes, no orphan note-offs.
- Zero mapping violations — every note-off left on the channel its
  note-on was allocated to, and no input channel was remapped while it
  still had a note sounding.
- Latch/replay fired on all 177 fresh allocations and correctly stayed
  silent on the 55 note-ons that reused an existing mapping.
- Voice stealing fired once, at peak, releasing a note to free a
  channel; its later input note-off arrived with the mapping already
  gone and was correctly dropped.

Peak concurrency reached 8 of 8 output channels, so the ceiling and the
steal path were both actually exercised.

Still untested against a real Seaboard. The generated input was not
MPE-conformant — it put up to four notes on a single channel, which
this handles by sharing one output channel between them, per the
first entry under Limits above.

One compile fix came out of that first run: an `if` branch whose body
was only a comment. EEL2 reads `( // comment )` as an empty expression
and rejects it. Give a deliberately-empty branch a real statement, or
restructure so it doesn't exist.
