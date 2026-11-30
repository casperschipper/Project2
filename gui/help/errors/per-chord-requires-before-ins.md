# A per-chord parameter needs to come before Instrument

This parameter is set to be chosen *per chord*, and [vertical density](concepts/vertical-density) is *autonomous* or *chord density*, but the parameter comes after Instrument in the [hierarchy](concepts/hierarchy).

## Why this matters

With autonomous or chord density, one chord is usually played by several instruments: instruments are picked one after another until the chord has the required number of tones. A per-chord value is shared by all of them, so it is chosen once for the whole chord, before the first instrument is picked. From then on it limits which instruments can join: only instruments that can play the chosen duration, dynamic, mode of performance or register are picked.

Placing the parameter after Instrument would ask for the opposite order: first all the instruments, then one value that every one of them happens to be able to play. That is not how the chord is built, so the hierarchy must say what actually happens.

Under *instrument density* this question does not arise, because each chord is played by a single instrument. There a per-chord parameter may come before or after Instrument.

## How to fix it

- Move this parameter before Instrument in the hierarchy. It will then restrict the choice of instruments, as described above.
- Switch the parameter to *per note* if you want each instrument to choose its own value after it has been picked. Per-note parameters must come after Instrument (see [per-note parameters](per-note-requires-ins-first)).
