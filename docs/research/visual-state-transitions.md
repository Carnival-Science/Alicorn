# Animated Button styling (#249)

**Status:** bounded runtime prototype implemented, 2026-11-29. This work adds
state-driven transitions to ordinary Button recipes while reusing Alicorn's
retained motion owner, clock, activity accounting, host scheduler, and paint
pipeline. It does not add a second animation scheduler or claim CSS parity.

The feature responds to [#249](https://github.com/Carnival-Science/Alicorn/issues/249)
and builds on the visual-state research under [#91](https://github.com/Carnival-Science/Alicorn/issues/91),
[#138](https://github.com/Carnival-Science/Alicorn/issues/138), and
[#141](https://github.com/Carnival-Science/Alicorn/issues/141). Gradients and
shadows remain separate work under [#248](https://github.com/Carnival-Science/Alicorn/issues/248).

## Authoring model

A Button recipe supplies the appearance for its resting and interaction
states. `Button_State_Visuals` optionally supplies opacity and decorative
translation targets; `Button_State_Transitions` chooses a response independently
for each state and property. A surface transition animates the resolved fill.
A property with no authored visual target or a zero-duration timed policy keeps
its immediate behavior.

```odin
import "core:time"

recipe := theme.button_recipes.recipes[int(alicorn.Button_Variant.Default)]
recipe.hovered = alicorn.Style_Transform{surface_role=.Accent_Hover, surface_mix=1}
recipe.state_visuals.hovered = alicorn.Button_State_Visual{
    opacity=0.96,
    translation=alicorn.Motion_Vector2{0, -2},
    has_opacity=true,
    has_translation=true,
}
recipe.state_transitions.hovered = alicorn.Button_Property_Transitions{
    surface=alicorn.Style_Transition{duration=180 * time.Millisecond, easing=.Ease},
    opacity=alicorn.Style_Transition{duration=120 * time.Millisecond, easing=.Linear},
    translation=alicorn.Style_Transition{
        response=.Spring,
        spring=alicorn.Motion_Config{omega=18, position_tolerance=0.001, velocity_tolerance=0.001},
    },
}
theme.button_recipes.recipes[int(alicorn.Button_Variant.Default)] = recipe
```

The selected state's policy applies both when entering and leaving it. When
multiple visual states change in one description, the transition policy follows
the highest-precedence changed state: disabled, pressed, hovered, selected,
then focused. Resolved appearance still composes focused, selected, hovered,
pressed, and disabled transforms in that order.

Timed responses support `.Linear` and `.Ease` (CSS `ease`, cubic-bezier
`(0.25, 0.1, 0.25, 1)`). Spring responses use the existing critically damped
`Motion_Config` response on the same retained owner. Retargeting samples the
current presentation first. Timed reversals preserve fixed endpoints and scale
the return duration by remaining visual progress; spring responses retain the
existing motion system's velocity-continuous retargeting behavior.

## Supported properties and limits

| Property | Behavior | Limits |
| --- | --- | --- |
| Surface fill | Interpolates the resolved Button surface color | Both endpoints must be opaque flat fills with unchanged text, shape, material, physical height, and compatible accessibility preferences. Gradients and materials are not animated. |
| Opacity | Multiplies the Button's retained presentation opacity | Must remain in `[0, 1]`; shares/composes with existing retained opacity motion. |
| Translation | Adds decorative paint translation | Bounded by the existing motion translation limit. Layout, pointer hit testing, focus bounds, and accessibility bounds stay at logical geometry. |

Theme or recipe generation changes establish a new resolved baseline. Reduced
Motion changes snap active tracks to the new target. Increased Contrast and
Differentiate Without Color suppress fill interpolation when the color change
would undermine those preferences. Press, selection, focus, and disabled states
can each opt in independently. Removing or reparenting an owner retires its
tracks through the normal motion-owner lifecycle.

The existing `Button_Recipe.hover_fill_transition` field remains source
compatible. New recipes should use the per-state `state_transitions` table.
Scale, animated layout, gradients, shadows, and general arbitrary paint
properties are outside this prototype.

## Runtime integration

`Style_Transition_Owner` is embedded in `Motion_Retained_Owner`. The owner keeps
resolved targets, adopted targets, and presented samples separate from the
computed-style cache, so inspector resolution cannot consume a transition.
Timed sampling runs from `motion_tick`; spring sampling uses the existing
retained response fields. `motion_activity` reports one owner with its active
property count, and the native host uses its existing per-window deadline. A
changed sample requests retained presentation only. Once all properties settle,
the host has no motion deadline or recurring idle work.

Interaction state changes are handled in the ordinary Button paint update.
They do not require an application description. An application-owned selected
or disabled state still changes through its normal description, after which
its presentation-only samples avoid unrelated work. Style generations and
accessibility appearance remain authoritative for the final target.

## Verification

The deterministic Runtime tests inject monotonic timestamps and pointer events.
They check independently timed fill, opacity, and translation; `.Ease` and
`.Linear`; in-flight press retargeting; fast hover reversals; focus, selection,
and disabled policies; spring reuse; Reduced Motion enabled mid-flight; owner
retirement; unchanged layout/hit-test bounds; zero description, reconciliation,
measurement, layout, and text shaping on paint-only paths; and true idle after
settlement.

TestUI provides a smaller consumer-level hover/presentation check. The native
SDL scheduler fixture creates a real retained Button transition, verifies that
post-paint activity arms a one-shot host deadline, samples and presents an
intermediate appearance at that deadline, and verifies that endpoint
presentation leaves no deadline or idle sampling. These fixtures do not claim
native pixel comparison or physical visual review; Metal/D3D12 appearance and
feel remain follow-up validation.

## References

- [CSS Easing Functions, cubic Bézier timing](https://www.w3.org/TR/css-easing-1/#cubic-bezier-easing-functions)
- [CSS Transitions, reversing interrupted transitions](https://www.w3.org/TR/css-transitions-1/#reversing)
- [Compose animation specs](https://developer.android.com/develop/ui/compose/animation/customize)
- [Alicorn motion reference](../reference.md#text-runtime-and-presentation)
