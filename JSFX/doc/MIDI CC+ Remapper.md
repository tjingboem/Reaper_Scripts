# MIDI CC+ Remapper — manual

`MIDI CC+ Remapper` funnels four different kinds of expression message
into plain CCs, so a controller's output can be reshaped into whatever
a downstream instrument actually listens for. Four independent
sections, each with its own scaling:

| Section | Sliders | Converts |
|---------------------|-------|-----------------------------|
| CC → CC | 1–8 | one CC number to another |
| Poly Aftertouch → CC | 10–13 | per-note pressure to a CC |
| Channel Pressure → CC | 20–23 | channel pressure to a CC |
| Pitchbend → CC | 30–33 | 14-bit bend to a 7-bit CC |

## Read this before inserting it

**Three of the four sections are always on.** Only CC → CC has an
input filter; Poly Aftertouch, Channel Pressure and Pitchbend have no
enable switch and no channel filter, and the original message is
**consumed**, not passed through alongside the CC.

So dropping this on a track with factory defaults silently converts
every poly aftertouch message to CC1, every channel pressure message to
CC2, and all pitch bend to CC74 — and the synth stops receiving bend
and pressure entirely. That is almost never what you want on an MPE
chain. If you only need the CC → CC section, park the other three
outputs on a CC number the instrument ignores, or use a different
plugin.

Everything that isn't one of the four handled status bytes — notes,
program change, system messages — passes through untouched.

## CC → CC

The only section with input matching. **CC Input** (slider 1) selects
the CC number to catch and **CC Input Channel** (slider 2) narrows it to
one channel, or `0` for all. A CC that doesn't match both passes through
unchanged.

Matching messages are re-emitted as **CC Output** (slider 3) on **CC
Output Channel** (slider 4), where `0` means keep the incoming channel.

Scaling is a straight linear map: the value is first clamped into
`[Min In, Max In]`, then rescaled onto `[Min Out, Max Out]`.

```
scaled = MinOut + (val - MinIn) * (MaxOut - MinOut) / (MaxIn - MinIn)
```

Two things follow from that formula:

- **Setting Min Out above Max Out inverts the response.** This is
  useful and works correctly — a pedal that reads backwards can be
  flipped here.
- **Setting Min In above Max In does not** invert anything. The clamp
  collapses every input to Min In, so the output freezes at Min Out.
  Inverting the input range is not a supported way to reverse a
  control.

A `+ 0.00001` in the denominator keeps `Min In == Max In` from dividing
by zero; that case pins the output at Min Out.

## The three one-way sections

All three share a shape: pick an output CC, pick an output channel
(`0` = keep the incoming one), and map the value onto `[Min Out, Max
Out]`. None of them filters by input channel.

**Poly Aftertouch → CC.** The pressure byte becomes the CC value. The
note number is discarded — per-note pressure becomes per-channel CC, so
if two notes on the same channel both send poly pressure, the last one
wins.

**Channel Pressure → CC.** Direct 0–127 to 0–127 map.

**Pitchbend → CC.** The 14-bit value is reassembled and scaled from
0–16383 onto the output range, so bend arrives as an *absolute* value
with centre landing mid-range, not as a bipolar deviation. Resolution
drops from 14 bits to 7 — you will hear stepping on slow sweeps, which
is a property of the destination CC, not of this scaling.

## Rounding

Output values are truncated with `scaled | 0` rather than rounded, so
results sit up to one step low. Not audible on a filter sweep; worth
knowing if you're matching values against another plugin's output.
`MPE Scaler` rounds instead, so the two disagree by a step at some
inputs.
