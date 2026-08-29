# MPE Scaler — manual

`MPE Scaler.jsfx` reshapes the four MPE expression streams — note-on
velocity, channel pressure, CC74 brightness and pitch bend — each
through its own response curve, and draws a live log of what it did so
you can see the effect on real gestures instead of guessing from knob
positions.

## Why the log exists

Response curves are hard to judge by ear. A curve that feels wrong
could be the curve, the controller's own scaling, or the instrument's
mapping downstream, and nothing in a knob position tells you which. The
`@gfx` log shows old and new values side by side per message, so the
plugin's contribution is visible in isolation.

## The four sections

Each has an **OFF/ON** switch, a **curve**, an **amount**, a **scale**,
and — except velocity — an **offset**. Pitch bend adds a **dead zone**.
When a section is OFF its messages pass through untouched and nothing
is logged for it.

**Velocity** acts on note-on only. Note-off velocity is never touched.
No offset here; velocity is scaled and curved but not shifted.

**Pressure** acts on channel pressure (0xD0).

**Brightness** acts on **CC74 only** — the input CC is hardwired.
Slider 11, labelled "CC Number", is the *output* CC: it lets you send
the curved result somewhere other than 74, for instruments that expect
brightness on a different controller. It does not select which CC to
listen to. Leave it at 74 for straight in-place shaping.

**Pitch Bend** acts on the 14-bit value as a signed deviation from
centre, so the curve is applied to the *distance* from centre and the
direction is preserved.

## Curves

Input is normalised to 0–1, curved, then rescaled.

| Curve | Shape | Effect |
|-------|--------------------------|-----------------------------------|
| Lin | `v` | untouched; amount is ignored |
| Exp | `v^a` | slow start, steep end |
| Log | `1 - (1-v)^a` | steep start, slow end |
| S | mirrored power around 0.5 | slow at both ends, steep in middle |

**Amount** is the exponent `a`, 0.1–10. Above 1 it bends the curve as
described; below 1 it bends it the other way, so Exp with amount 0.5
behaves like a gentle Log. Amount does nothing on Lin — the curve
function is skipped entirely.

**S** is the one to reach for on pressure: it flattens the noisy
extremes of a finger at rest and at full weight, and puts the
resolution in the middle where playing actually happens.

## Scale and offset, in that order

The pipeline is: normalise → curve → back to range → **multiply by
scale** → **add offset** → clamp.

Offset is applied *after* scale, so it is an absolute shift in output
units, not a shift of the input. To lift a floor — a pressure that
should never fully close a filter — raise offset; to compress the
range, lower scale. Scale above 1 pushes values into the clamp, which
flattens the top of the range rather than distorting it.

Unipolar sections clamp to 0–127 and round to nearest. Pitch bend
clamps to −8192…8191 and floors.

**Dead zone** (pitch bend, 0–2048) zeroes any deviation smaller than
the threshold, so a keywave that doesn't quite return to centre stops
detuning held notes. It is a hard gate applied before the curve, not a
smooth taper, so a large dead zone is audible as a step when you cross
it.

## Reading the log

The display is 1180×420, three columns of 30 rows — 90 messages
visible, newest at the top left, flowing down each column then across.
The backing ring buffer holds 256, so a little more history exists than
is shown.

Each row: time since the previous logged event in milliseconds, the
channel, the parameter, then the old value in grey and the new value in
the parameter's colour.

| Colour | Parameter |
|--------|-----------------------------------|
| Blue | Velocity |
| Orange | Pressure |
| Green | CC74 (shows `CC74 -> CCn` if remapped) |
| Pink | Pitch Bend |

Rows fade toward the oldest end, so the recent activity reads first.

Two things to know when reading it. The timing column is the gap
between *logged* events, not between MIDI messages — turning a section
off removes its messages from the log and widens the gaps in the
others. And pitch bend is logged as a signed deviation, −8192 to 8191,
so centre reads as `0` rather than `8192`.

## Limits

- No filter or scroll controls; the log is a fixed window on the last
  90 logged messages.
- The log records what this plugin did, at the point it did it. It is
  not a general MIDI monitor — for that, MidiLog is the tool, and it
  lives in its own repo.
