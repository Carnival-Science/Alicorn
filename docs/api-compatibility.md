# API compatibility and support policy

Alicorn is pre-1.0. The following inventory defines the API support boundary.
Odin lets callers access fields on imported structs. Support for a record
covers the fields documented for caller construction or inspection.

## Supported surfaces

| Use | Supported entry points |
| --- | --- |
| Write an ordinary application | `ui.run`, `ui.Program` and its callbacks, application commands and the documented host services. See [the application guide](guide.md). |
| Compose controls | Documented controls, layout and identity helpers such as `ui.button`, `ui.text_field`, `ui.panel`, `ui.key_scope`, `ui.virtual_list` and their documented options. See [recipes](recipes.md). |
| Style and customize | Documented typed theme roles and recipes, control parts, semantic operations and `ui.motion`. See [component authoring](component-authoring.md) and [themes](themes.md). |
| Test an app | Documented `testui` harness inputs, queries and their results. See [TestUI](../testui/README.md). |
| Own a layout scope | `ui.Scope`, the matched begin/end pairs, `ui.current_container` and `ui.last_node`. See [explicit composition scopes](reference.md#explicit-composition-scopes). |
| Inspect a runtime | Read seams documented for callers, including `node_info`, `viewport_bounds`, `focused_node`, `frame_stats_snapshot` and `accessibility_preferences`. See [public read seams](reference.md#public-read-seams). |
| Own a native host or paint a custom surface | Documented host application and lifecycle entry points in the [native host reference](reference.md#native-application-host), and the [retained GPU surface contract](reference.md#text-runtime-and-presentation). These are advanced APIs. Respect their thread, ownership and backend requirements. |

Internal surfaces include runtime node maps, frame and style stacks, retained
storage, renderer helpers, package-local test seams and experiments marked
private or provisional. An importable symbol or a visible field does not by
itself add to the inventory. A test that depends on such a symbol should be
recorded as an internal dependency in upgrade results.

## Pre-1.0 changes

Preserve source compatibility by default, especially for ordinary application
APIs. Prefer additive changes and explain any change to documented behavior.

v0.3.0 is one deliberate break of the application surface, with no forwarding
entry points: keeping the old parameter list beside `ui.Program` would have kept
the concept it removes. A break before 1.0 should remove an application
responsibility, make a wrong state harder to express, remove a concept, make
hosts behave alike, measurably improve performance or memory, or make programs
materially easier to read, test or change. The
[ideal programs](../tests/ideal) are where that is judged.

For a supported source break, record the reason, precise old and new calls,
affected users and compiler requirements. Where safe and practical, leave a
deprecated spelling or forwarding entry point for at least one release and
name its planned removal. A correctness or safety correction can require an
immediate break. Document why the legacy behavior cannot be forwarded safely.

The compatibility check concerns source on the documented toolchain. Record
binary and compiler requirements for each release. Alicorn does not promise a
pre-1.0 ABI or support for every historical source/compiler combination.

## Reproduce a historical pin

1. Resolve the consumer revision and its Alicorn dependency from its lock,
   submodule, vendored commit, or `CONSUMER-DISTRIBUTION.json` archive manifest.
   Keep the baseline copy unchanged.
2. Read the build instructions, release notes and CI workflow **at that pin**.
   Install its recorded full
   [Odin release](https://github.com/odin-lang/Odin/releases) in a separate
   directory, including `base`, `core` and `vendor`. Confirm both
   `/path/to/odin version` and `/path/to/odin root`. If no compiler can be
   established, record unknown provenance and identify any exploratory SDK.
3. Build and test using that consumer's commands. For pins with the current
   helpers, pass `--odin /path/to/odin` or `-Odin C:\path\to\odin.exe`
   explicitly. Keep the compiler's own libraries with it. Earlier pins may
   need their original build scripts.
4. Repeat in a clean candidate copy with the candidate Alicorn and its
   [supported Odin release](development.md#odin-dev-2026-12-toolchain).
   Log application check/build, tests, and native smoke separately. Use
   current upstream before reporting a regression. Classify supported API
   changes, internal dependencies, SDK mismatches and unrelated build
   prerequisites separately.

## Migration note template

Copy and complete these fields for each deliberate change:

- Affected API and support tier
- Old and new Alicorn revisions and matching Odin releases
- Before and after code and expected behavior
- Reason for the change and deprecation or forwarding status
- Consumer build, test and smoke results with exact revisions
- Known limits and platforms or consumers still awaiting verification

The [v0.3.0 migration notes](migrations/v0.3.0.md) are the current example. Refresh
the [consumer upgrade matrix](research/issue-307-consumer-upgrade-matrix.md) for
each release.
