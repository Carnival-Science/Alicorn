package composition_consumer

// A reusable collapsible card, written the way an application component
// library would write it: an ordinary procedure that owns its container and
// hands the caller an open body to fill. This is the shape the lexical helpers
// cannot express (a helper that wraps ui.panel closes it before the caller can
// describe children), so it uses the explicit scopes.
//
// The fixture imports public packages only, uses no keyed regions, and owns the
// expand/collapse interaction in one place. Restyling is a Card_Treatment value;
// no geometry is computed by hand.

import "core:fmt"
import ui "alicorn:ui"

// Card_State is application-owned. The component mutates it only in response to
// its own toggle.
Card_State :: struct {
	expanded: bool,
	toggles: int,
}

// Card_Treatment is the typed appearance of a card. Changing it never changes
// the component's structure or its interaction.
Card_Treatment :: struct {
	padding: f32,
	gap: f32,
	radius: f32,
	fill: ui.Color,
	title_size: f32,
}

TREATMENT_COMFORTABLE :: Card_Treatment{padding=16, gap=10, radius=8, fill=ui.Color{0.12, 0.15, 0.2, 1}, title_size=18}
TREATMENT_DENSE :: Card_Treatment{padding=8, gap=4, radius=2, fill=ui.Color{0.16, 0.12, 0.18, 1}, title_size=14}

// Card is the open scope pair handed back to the caller. Pass it to card_end,
// normally through defer. A zero Card (the begin failed) closes nothing.
Card :: struct {
	panel: ui.Scope,
	body: ui.Scope,
}

// card_begin opens the card and, when it is expanded, its body column. ok is
// false when the card could not be opened (for example a repeated identity,
// which is reported as a hard authoring error); the caller should skip its
// children. body_open is true when the caller should describe the body.
card_begin :: proc(
	ctx: ^ui.UI,
	state: ^Card_State,
	title: string,
	key: ui.UI_Key,
	treatment: Card_Treatment = TREATMENT_COMFORTABLE,
) -> (card: Card, body_open: bool) {
	if state == nil { return }
	panel, panel_ok := ui.panel_begin(ctx, key=key, padding=treatment.padding, gap=treatment.gap,
		radius=treatment.radius, fill=treatment.fill, label="card")
	card.panel = panel
	if !panel_ok { return }
	{
		header, header_ok := ui.row_begin(ctx, key="header", gap=8, align=.Center, label="card-header")
		defer ui.row_end(ctx, header)
		if header_ok {
			ui.text(ctx, title, key="title", size=treatment.title_size)
			if ui.button(ctx, fmt.tprintf("Toggle %s", title), key="toggle") {
				state.expanded = !state.expanded
				state.toggles += 1
			}
		}
	}
	if !state.expanded { return }
	body, body_ok := ui.column_begin(ctx, key="body", gap=treatment.gap/2, label="card-body")
	card.body = body
	return card, body_ok
}

// card_end closes the body then the panel. It is safe on a zero Card and when
// the body never opened.
card_end :: proc(ctx: ^ui.UI, card: Card) {
	ui.column_end(ctx, card.body)
	ui.panel_end(ctx, card.panel)
}
