# Randomize MIDI Channel for Notes — manual

`Randomize MIDI Channel for Notes` scatters incoming notes across a
range of MIDI channels, one channel per note-on, using one of three
assignment strategies. The point is multi-timbral triggering: spread a
line across several parts of a synth, or across several instruments,
without playing each one separately.

This is the direct precedent for MidiCloud's "At Will" channel mode
(7 Aug 2026) — the same idea applied to live input rather than a
captured buffer.

## Sliders

**Min channel** / **Max channel** (1–16) bound the range. They're
swapped internally if you set Min above Max, so the range is never
inverted or empty.

**Mode** — Cyclic, Swing, or Random.

**Random Seed** (0–1) feeds the RNG in Random mode; ignored otherwise.

**MPE Mode** (Off/On) — when On, channel 1 is reserved as Global and is
never handed out as an assignment target, regardless of what Min channel
is set to (the floor is silently clamped to at least channel 2). Notes
and note-offs arriving on channel 1 pass through completely untouched —
this script only ever rechannels notes, and Global by MPE convention
doesn't carry notes anyway. Matches the same "16 independent voices, or
15 + channel 1 as Global" split used internally by ReaSamp and by
Scanned2's own native MPE Mode switch — turn this on when feeding a
downstream instrument that expects that split, off when the receiving
end just wants plain channel diversification across the full 1–16
range.

## The three modes

**Cyclic** walks the range in order and wraps: with channels 1–4 you
get 1, 2, 3, 4, 1, 2, 3, 4… The pointer advances per note-on, not per
beat, so the pattern follows your playing rather than the grid.

**Swing** ping-pongs: 1, 2, 3, 4, 3, 2, 1, 2, 3… The endpoints are
visited once per pass rather than twice, so the turnaround doesn't
stutter.

**Random** draws from a deterministic hash of the seed, advancing it
each note (`seed = frac(seed * 12.9898 + 0.123)`). Same seed and same
note count gives the same sequence every time — reproducible rather
than truly random, which is usually what you want for a take you might
re-record.

## Note tracking

A note-off has to leave on the same channel its note-on did, or the
note hangs. The script keeps a small stack per note number — eight
slots at `note * 8` — pushing the assigned channel on note-on and
popping it on note-off. Eight deep, so the same pitch can be held eight
times over (different channels, overlapping releases) before assignments
start being dropped; a ninth simultaneous instance of one pitch gets no
stack entry and its note-off falls back to the incoming channel.

Pops take the highest occupied slot, so overlapping instances of one
pitch release last-in-first-out.

## Limits

- **Only notes are rechanneled.** CC, pitch bend, channel pressure and
  poly aftertouch all pass through on whatever channel they arrived on.
  Expression therefore does *not* follow the note to its new channel —
  this scatters notes, it does not distribute voices. For MPE-style
  per-note expression, use `MPE Reduce`, which routes the whole message
  stream through a per-note mapping.
- **Swing with a one-channel range misbehaves.** At range 1 the
  turnaround logic runs both bounds checks in the same pass and settles
  on offset 1, producing `Min channel + 1` — one above the range you
  asked for. Use Cyclic for a single channel; it handles range 1
  correctly.
- **The mode pointers don't reset when you move the sliders.** Shrink
  the range while the cyclic or swing pointer is past the new end and
  the next note can land one channel high before it wraps back into
  range. Transient, and only on the first note after the change.
