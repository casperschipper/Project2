# Instrument dynamics

> The intensities this instrument can produce. A dynamic can only be assigned to a tone if the instrument playing it has that dynamic.

Dynamic range is expressed as a set of performable intensities. The intensities are typically noted with strings like ppp p mf f etc..

Every name used must be a member of the master dynamics list; the interface reports unknown names as errors.

## Example

```
guitar1     p mf f ppp
guitar2     p mf f ff
piano       ppp pp p mf f ff fff
basedrum    ppp pp p mf f ff fff
marimba     mf f ff fff
```

Under a hierarchy of `Ins → Dyn`, a variant that happens to favour the marimba simply cannot be quiet. Under `Dyn → Ins`, a passage of `fff` will be scored for piano, drum and marimba because they are the only candidates.

## Practical advice

Check the intersection. If your active instrument group is `guitar1, guitar2` and your active dynamics group is `ppp pp fff`, then only `ppp` is playable and only by one of the two instruments. Nearly every event will be a wrong element carrying a [comment](fields/comment). The fix is either broader groups or [combination](concepts/union-and-combination), which pairs the instrument group with a dynamics group designed to suit it.

As with performance modes, it is worth keeping some middle ground — `mf` or `f` — available to every instrument, so that no layer can be left with nothing playable.

## Related

- [dynamics list](fields/dynamics-list)
- [dynamics table](fields/dynamics-table)
- [union and combination](concepts/union-and-combination)
