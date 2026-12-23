package web_host

import "core:fmt"

// browser_platform_script records the browser's platform string on an element
// so the host can read it back. Callers must validate the element ID.
browser_platform_script :: proc(element_id: string) -> string {
	return fmt.aprintf("{{const n=navigator;document.getElementById('%s').alicornPlatform=String((n.userAgentData&&n.userAgentData.platform)||n.platform||n.userAgent||'')}}", element_id, allocator=context.allocator)
}

// browser_input_focus_script returns the narrow DOM command used to transfer
// focus between the canvas and the hidden text input without moving the page.
// Callers must validate the element IDs before embedding them in JavaScript.
browser_input_focus_script :: proc(canvas_id, text_input_id: string, wants_text: bool) -> string {
	target_id := canvas_id
	if wants_text { target_id = text_input_id }
	return fmt.aprintf("document.getElementById('%s').focus({{preventScroll:true}})", target_id, allocator=context.allocator)
}
