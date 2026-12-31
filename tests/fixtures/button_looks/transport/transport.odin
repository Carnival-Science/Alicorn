// A component written without knowing who else has looks.
package transport

import ui "alicorn:ui"

ROW := ui.button_look("fixture.transport.row", ui.Button_Recipe{
	surface_visible=true, surface_role=.Accent, text_role=.Accent_Text,
	hovered={surface_role=.Accent_Hover, surface_mix=0.5},
	focus_role=.Focus, semantic_active_role=.Semantic_Focus,
})

row :: proc(ctx: ^ui.UI, label: string) -> bool { return ui.button(ctx, label, key=label, look=ROW, width=120, height=24) }
