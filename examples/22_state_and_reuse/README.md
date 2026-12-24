# State and reuse

One program shows how an Alicorn interface stays current, what it costs, and how
a mistake is found.

```sh
./tools/run.sh examples/22_state_and_reuse
./tools/test.sh examples/22_state_and_reuse
```

## Change your state

`render` describes a summary, then 24 rows. Each row's button changes one `bool`
in `App`. No code requests an update. `ui.run` describes the interface again
after a control was used, so the summary is current even though it is described
before the buttons.

## Unchanged work is reused

The normal path uses no application cache. To reproduce the table, run the
test with reporting enabled from the Alicorn root.

```sh
./tools/test.sh examples/22_state_and_reuse -define:ALICORN_REPORT_REUSE=true
```

```powershell
./tools/test.ps1 examples/22_state_and_reuse -OdinArgs @('-define:ALICORN_REPORT_REUSE=true')
```

TestUI opens a 560 × 560 interface and clicks **Mute 01** once. The test
prints the work counters for those two turns, without the diagnostic pass
used by the separate stale check. These are sample counts, independent of
the relative shaping and layout assertions. They measure runtime work,
excluding GPU presentation.

| Work | Open | Mute one track |
| --- | ---: | ---: |
| Text shaping requests | 50 | 2 |
| Layout node visits | 153 | 0 |
| Paint node visits | 77 | 3 |

`render` still runs from top to bottom after a click. Its results are compared
with what Alicorn kept, and only the differences go further. When nothing
happens, `render` does not run at all.

## Find a stale screen

`summary_with_broken_cache` adds one mistake on purpose. It wraps the summary in a
region, which skips describing the summary until a revision moves, and nothing
advances the revision. Mute a track and the count stays at 0:

```sh
./tools/run.sh examples/22_state_and_reuse -define:ALICORN_CHECK_STALE=true -- --broken-cache
```

The check describes a settled window once more and compares. It prints the node,
the line that described it, both values, and the region at fault:

```text
Alicorn: stale application description (1)

  alicorn.ui.root/column/summary/muted-count
    described at .../examples/22_state_and_reuse/main.odin:40
    retained Text: "0 of 24 tracks muted"
    fresh Text:    "1 of 24 tracks muted"
    region "summary" was reused at revision 0 although its content changed
```

The check also repairs the screen, so the running program shows the right count
after the report. Without the define it stays wrong.

There are two fixes. Remove the region, which is right here: a summary is cheap to
describe. Or advance `summary_revision` wherever a track changes, which is worth
the bookkeeping only for a subtree that is expensive to describe.

Next: [when the interface updates](../../docs/guide.md#when-the-interface-updates)
and the
[stale description check](../../docs/application-mutation-diagnostics.md#stale-description-check).
