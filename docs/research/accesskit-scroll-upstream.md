# Scroll position and paging in AccessKit

**Researched:** 2026-12-21, against AccessKit `main` at `e3d1bcf` and AccessKit C 0.23.1.
**Decision:** Recommend an upstream issue for the Windows UI Automation Scroll
pattern. Add no workaround to Alicorn. Nothing has been posted upstream.

## Question

A described `Scroll_View` publishes position and range and pages for
assistive technology (see the [reference](../reference.md)), but the Windows,
macOS and AT-SPI adapters expose neither. Can that be fixed in AccessKit?

## Upstream status

| Item | State on 2026-12-21 |
| --- | --- |
| [accesskit#816](https://github.com/AccessKit/accesskit/pull/816), Windows `ScrollPattern` | Open since 2026-10-07. No maintainer review or comment. One comment from another toolkit author, who carries a similar patch. |
| [Contribution guide](https://github.com/AccessKit/accesskit/blob/main/CONTRIBUTING.md) | Since [accesskit#832](https://github.com/AccessKit/accesskit/pull/832) (2026-10-18), no pull requests from non-members. Open an issue with a plan; membership follows a demonstrated understanding. It asks for platform parity and a comparison with Chromium. |
| Issues about scroll position or paging | None found. |
| Schema | Has `scroll_x`/`scroll_y` with min and max, `ScrollUp`/`Down`/`Left`/`Right` with a `ScrollUnit`, and `SetScrollOffset`. |
| Consumer and adapters | The consumer exposes the fields. Only Android reads them. |

Merged groundwork by a maintainer: discrete scroll units
([#573](https://github.com/AccessKit/accesskit/pull/573)), consumer scrolling
and clipping ([#574](https://github.com/AccessKit/accesskit/pull/574)), Android
scrolling ([#586](https://github.com/AccessKit/accesskit/pull/586)) and
`ScrollIntoView` on desktop
([#594](https://github.com/AccessKit/accesskit/pull/594)). None states a
position on the UI Automation Scroll pattern. Nothing found argues against it.

#816 was opened before the policy changed, by a non-member, and describes itself
as written by an AI agent. Whether it can be merged as it stands is unclear.

## What the adapters do today

| Adapter | Position and range | Paging | Scroll into view |
| --- | --- | --- | --- |
| Windows | No | No | Yes |
| macOS | No | No | Yes |
| AT-SPI | No | No | Yes |
| iOS | No | Yes, without a `ScrollUnit` | Not read |
| Android | Yes, with scroll events | Yes, by page | Not read |

## Windows design

This starts from #816 and changes the rules where testing it against Alicorn
showed a fault.

### When a node has the pattern

The node supports at least one of `ScrollUp`, `ScrollDown`, `ScrollLeft`,
`ScrollRight` or `SetScrollOffset`. `ScrollIntoView` alone does not count.
Position fields alone do not count either: a scroll bar may publish them without
accepting a request.

An axis is scrollable when:

- the node publishes min and max on either axis: the axis has `max > min`;
- the node publishes no extents at all: the node supports that axis's
  directional actions.

The second rule serves toolkits that offer paging without positions. Its cost is
that absent fields also mean "the content fits" (see the gaps). Chromium has no
such rule and requires the fields.

### Properties

| UIA property | Value |
| --- | --- |
| `ScrollPercent` | `100 * (position - min) / (max - min)`, or `NoScroll` (-1) without a position and a range |
| `ViewSize` | `100 * viewport / (viewport + max - min)`, or 100 without a range. The viewport is the extent of the node's own bounds. |
| `Scrollable` | As above |

Both formulas match Chromium's, which uses clipped screen bounds. A range whose
difference overflows to infinity is treated as unknown.

### Methods

| Call | Request |
| --- | --- |
| `Scroll`, small amount | The directional action with `ScrollUnit::Item` |
| `Scroll`, large amount | The directional action with `ScrollUnit::Page`. Without it, `SetScrollOffset` moved by one viewport. |
| `SetScrollPercent` | `SetScrollOffset` at `min + percent / 100 * (max - min)`; a `NoScroll` axis keeps its position |

Increment means `ScrollDown` or `ScrollRight`. Both axes of `Scroll` are
validated before either request is sent.

| Condition | Error |
| --- | --- |
| Disabled node | `UIA_E_ELEMENTNOTENABLED` |
| Percent outside -1 and 0–100, or an unknown amount | `E_INVALIDARG` |
| Axis not scrollable, or no action can carry the request | `UIA_E_INVALIDOPERATION` |

Chromium computes an offset for every call instead, with a fixed small step of
40 scaled pixels. Directional actions are preferred here because the toolkit
knows its own item size.

### Events

Raise property-changed events for the two percentages, two view sizes and two
scrollable flags, only when a client listens. The adapter's existing pattern
machinery does this. No structure events are needed. Chromium raises events for
the percentages.

## Gaps in AccessKit

| Gap | Effect |
| --- | --- |
| No viewport or content size | View size assumes the bounds are the viewport. Padding or a scrollbar gutter makes it slightly wrong. |
| No item step | A small scroll cannot be built from `SetScrollOffset`. |
| Absent scroll fields are ambiguous | "Content fits" and "position unknown" look the same. |
| Units of `scroll_*` are undocumented | They should be the node's coordinate space, as `SetScrollOffset` already says of its argument. |
| Direction of the scroll actions is undocumented | The iOS adapter's horizontal mapping looks opposite to Android's. This comes from reading the source, not from a device. |

None of these blocks the pattern.

## macOS and AT-SPI

**macOS.** `Role::ScrollView` maps to `AXUnknown`; Chromium uses `AXScrollArea`.
Paging could use `AXScrollUpByPage` and its three siblings, added where the
adapter already adds `AXScrollToVisible`. Those names are not in the code read
here and need confirming with Accessibility Inspector. Position would need
scroll bar child elements with a value, which means elements the tree does not
contain. That is a larger design and is not proposed.

**AT-SPI.** There is no scroll position interface. Chromium maps scroll views to
the scroll pane role; AccessKit maps them to a panel. The role is a small change.
Paging would have to go through the Action interface, which offers only `click`
today; [accesskit#869](https://github.com/AccessKit/accesskit/issues/869)
proposes extending it.

Neither VoiceOver nor Orca was tested.

## Prototype

A local clone of AccessKit, outside this repository, held #816 as submitted and
then the design above. #816 passed its 19 tests. The revision passed `cargo
clippy` with warnings denied and the Windows adapter's 19 tests three times,
including a new UI Automation test over a synthetic tree (percentages, view sizes, each request's
action and data, error codes, and no pattern on a scroll bar).

An Alicorn application with three described scroll views was then driven with
.NET UI Automation, using an AccessKit C 0.23.1 DLL built against each variant.

| Case | Released adapter | #816 | Revision |
| --- | --- | --- | --- |
| Vertical: percent, view size, paging, events | No pattern | Works | Works |
| Horizontal: vertically scrollable | No pattern | True, wrong | False |
| Horizontal: `Scroll` horizontally | No pattern | Error | Error (Alicorn gap) |
| Horizontal: `Scroll` vertically | No pattern | Scrolls horizontally | Error |
| Content fits: vertically scrollable | No pattern | True, wrong | True, wrong (Alicorn gap) |
| `SetScrollPercent` | No pattern | Error | Error (Alicorn gap) |

The vertical view reported view size 15 for a 120-unit viewport over 800 units,
and a page moved its first row by 120 pixels. Narrator, NVDA and scale factors
other than 100% were not tested. UI Automation clients that use
`IUIAutomation2` send a focus request before a pattern call by default, so a
focusable region would take focus when such a client scrolls it.

## Alicorn follow-ups

The adapter alone does not finish the job. These are fixes to Alicorn's own
description of a region, needed on any platform, not adapter workarounds:

1. **Fixed after this research.** A horizontal region advertised
   `ScrollUp`/`ScrollDown`. It now advertises `ScrollLeft`/`ScrollRight`.
2. **Fixed after this research.** A region whose content fits published no
   scroll fields but still advertised paging. It no longer does.
3. `ScrollUnit` is ignored, so a small scroll moves a whole page.
4. `SetScrollOffset` is not supported, so `SetScrollPercent` fails.

## Effort and delivery

The Windows change is one source file plus a test: about 450 added lines in
`adapters/windows/src/node.rs` and 250 of UI Automation test. A prototype exists.
The macOS paging actions would be much smaller, but need a Mac to verify.

The work that remains is mostly outside the code: the issue, maintainer review
and membership, for which there is no basis to estimate a time. After a merge it
reaches Alicorn through an `accesskit_windows` release, an AccessKit C release
and a new `odin-accesskit` pin.

## Recommendation

1. **Post the issue below.** It asks for direction and offers to help finish the
   existing work rather than opening a competing change.
2. **Do not ship a patched AccessKit or a Windows workaround.** Alicorn pins
   checksum-verified upstream archives. `ScrollIntoView` already reaches controls
   inside a region.
3. **Do the remaining Alicorn follow-ups** once an adapter sends these requests.
   The first two are done, because without them an adapter with the pattern would
   describe some regions wrongly. The prototype has not been rerun since.

## Draft issue

Posting it is the maintainer's choice. The guide grants membership for a
demonstrated understanding, so read the design above first, and consider saying
how much of the analysis was AI-assisted.

> **Title:** Windows: expose scroll position and paging through the UI Automation Scroll pattern
>
> `scroll_x`/`scroll_y` and their ranges are in the schema and the consumer, but
> only the Android adapter reads them, and the Windows adapter never sends the
> directional scroll actions. A UI Automation client can bring a control into
> view with `ScrollItemPattern`, but cannot tell that a container scrolls, where
> it is, or page it.
>
> #816 implements `IScrollProvider`. I tested it with a toolkit that publishes
> these fields (Alicorn, Odin), and vertical scrolling works. I would suggest
> these changes:
>
> - Decide whether an axis is scrollable from its range, not from the presence of
>   actions, when the node publishes extents on either axis. A horizontal-only
>   view currently reports `VerticallyScrollable = true`.
> - Offer the pattern only on a node that takes a scroll action (also raised in
>   the comments on #816).
> - Guard against a range that overflows to infinity (same source).
> - For a large `Scroll` on a node that only accepts `SetScrollOffset`, send that
>   offset moved by one viewport.
> - Return `UIA_E_INVALIDOPERATION` when an axis cannot scroll.
>
> **Compared with Chromium:** the percentage and view size formulas are the same.
> Chromium turns `Scroll` into `SetScrollOffset` with a fixed small step;
> AccessKit's directional actions with `ScrollUnit` let the toolkit choose.
>
> **Schema questions**, none blocking:
>
> 1. When scroll fields are absent, should a node with scroll actions count as
>    scrollable? It cannot be told apart from content that fits.
> 2. Are `scroll_*` in the node's coordinate space?
> 3. Which way does `ScrollLeft` move? The iOS and Android adapters appear to
>    disagree.
>
> **Other platforms:** macOS could map `ScrollView` to `AXScrollArea` and offer
> the by-page scroll actions; position there needs scroll bar elements and is a
> separate design. AT-SPI has no scroll position interface; the role could become
> scroll pane, and paging depends on the Action interface work in #869.
>
> I have a revision of the Windows change with a UI Automation test, and can share
> it, help finish #816, or take either direction you prefer.
