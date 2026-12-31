package alicorn

import "core:fmt"

// When a completed frame has to be drawn.
//
// Every description and every retained update ends here with one question: does
// what is on screen still match what Alicorn would draw now? Renderers read the
// finalized display list (Runtime.display) and nothing else from the retained
// tree, so the rule is a closed one:
//
//   - something wrote to the display list, or
//   - something asked for a frame explicitly (interaction paint, motion, the
//     caret, a host repaint), or
//   - a GPU surface published a payload, or
//   - an input that renderers read beside the display list changed: the
//     viewport, the device scale, fonts, images, or accessibility appearance, or
//   - Alicorn cannot tell.
//
// Otherwise the frame is redundant and no presentation revision is published.
// Writing an identical command counts as a change: the writers decide, and
// nothing compares pixels. Skipping a frame never skips reconciliation, layout,
// semantics, focus, or input; hosts must synchronize those after every step,
// not after every submission.
//
// To add a new way to change the picture, route it through one of the rows
// above. ALICORN_VERIFY_SKIPPED_FRAMES=true checks every skipped frame against
// the content of the last published one and panics on a difference.

// Presentation_Reason says why a frame was drawn. Several can apply at once.
Presentation_Reason :: enum u8 {
	First_Frame,        // nothing has been presented yet
	Display_Changed,    // the finalized display list was written
	Requested,          // request_presentation, or a host repaint
	Motion,             // a retained animation was sampled
	Surface,            // a GPU surface published or cleared its payload
	Viewport,           // the logical viewport or the host's top inset changed
	Device_Scale,       // the device or display scale changed
	Resources,          // a font or image that commands refer to changed
	Appearance,         // accessibility appearance or color scheme changed
	Independent_Outputs, // outputs decide for themselves which of them changed
	Skipping_Disabled,  // ALICORN_PRESENT_EVERY_FRAME
}

Presentation_Reasons :: bit_set[Presentation_Reason; u16]

// PRESENT_EVERY_FRAME restores one GPU frame per description. It exists to
// compare behavior and timing with skipping turned off.
@(private)
PRESENT_EVERY_FRAME :: #config(ALICORN_PRESENT_EVERY_FRAME, false)

@(private)
VERIFY_SKIPPED_FRAMES :: #config(ALICORN_VERIFY_SKIPPED_FRAMES, false)

// Presentation_Inputs is everything outside the display list that a renderer
// reads and that can change without a command being rewritten. It is compared
// with the values of the last published frame, so a new writer of one of these
// needs no call here.
@(private)
Presentation_Inputs :: struct {
	viewport:         Rect,
	scale_x, scale_y: f32,
	display_scale:    f32,
	font_generation:  u64,
	image_releases:   u64,
	appearance:       Accessibility_Appearance_Preferences,
	color_scheme:     Color_Scheme,
}

@(private)
Presentation_Need_State :: struct {
	// display_changed is set by every writer of Runtime.display.
	display_changed: bool,
	// top_inset_changed is set when the host moves application paint without
	// changing the viewport.
	top_inset_changed: bool,
	present_every_frame: bool,
	inputs:          Presentation_Inputs,
	image_releases:  u64,
	// pending collects the reasons of every published, unsubmitted revision.
	pending:         Presentation_Reasons,
	submitted:       Presentation_Reasons,
	verify_hash:     u64,
}

// presentation_display_written must follow every write to Runtime.display.
@(private)
presentation_display_written :: proc(rt: ^Runtime) {
	rt.presentation_need.display_changed = true
}

@(private)
presentation_inputs_current :: proc(rt: ^Runtime) -> Presentation_Inputs {
	return Presentation_Inputs{
		viewport=rt.viewport,
		scale_x=rt.presentation_scale_x, scale_y=rt.presentation_scale_y,
		display_scale=rt.display_scale,
		font_generation=rt.text_engine.font_generation,
		image_releases=rt.presentation_need.image_releases,
		appearance=rt.root_accessibility_appearance,
		color_scheme=rt.root_color_scheme,
	}
}

@(private)
presentation_reasons_now :: proc(rt: ^Runtime) -> (reasons: Presentation_Reasons) {
	need := &rt.presentation_need
	if rt.presentation_revision == 0 { reasons += {.First_Frame} }
	if need.display_changed { reasons += {.Display_Changed} }
	if rt.motion_frame_pending { reasons += {.Motion} }
	if rt.surface_frame_pending { reasons += {.Surface} }
	// Motion and surfaces raise presentation_pending as well; name the more
	// specific cause when there is one.
	if rt.presentation_pending && !rt.motion_frame_pending && !rt.surface_frame_pending {
		reasons += {.Requested}
	}
	next := presentation_inputs_current(rt)
	previous := need.inputs
	if next.viewport != previous.viewport || need.top_inset_changed { reasons += {.Viewport} }
	if next.scale_x != previous.scale_x || next.scale_y != previous.scale_y ||
		next.display_scale != previous.display_scale {
		reasons += {.Device_Scale}
	}
	if next.font_generation != previous.font_generation || next.image_releases != previous.image_releases {
		reasons += {.Resources}
	}
	if next.appearance != previous.appearance || next.color_scheme != previous.color_scheme {
		reasons += {.Appearance}
	}
	// Per-output dirty marks are published only with a revision, and an output
	// that did not change stays unsubmitted by itself.
	if presentation_outputs_are_active(rt) { reasons += {.Independent_Outputs} }
	if reasons == {} && need.present_every_frame { reasons += {.Skipping_Disabled} }
	return
}

// presentation_publish_if_needed ends a description or retained update. It
// publishes a presentation revision when the picture may have changed and
// reports whether it did.
@(private)
presentation_publish_if_needed :: proc(rt: ^Runtime) -> bool {
	reasons := presentation_reasons_now(rt)
	rt.presentation_pending = false
	if reasons == {} {
		rt.stats.presentation_requests += 1
		rt.stats.presentations_skipped += 1
		when VERIFY_SKIPPED_FRAMES {
			if presentation_content_hash(rt) != rt.presentation_need.verify_hash {
				panic("Alicorn skipped a frame whose content had changed")
			}
		}
		return false
	}
	presentation_publish(rt, reasons)
	return true
}

// presentation_publish publishes the current display list unconditionally.
@(private)
presentation_publish :: proc(rt: ^Runtime, reasons: Presentation_Reasons) {
	need := &rt.presentation_need
	rt.stats.presentation_requests += 1
	if .Display_Changed not_in reasons { rt.stats.presentations_forced += 1 }
	for reason in reasons { rt.stats.presentation_reasons[reason] += 1 }
	need.pending += reasons
	need.display_changed = false
	need.top_inset_changed = false
	need.inputs = presentation_inputs_current(rt)
	advance_presentation_revision(rt)
	when VERIFY_SKIPPED_FRAMES { need.verify_hash = presentation_content_hash(rt) }
}

@(private)
presentation_note_submitted :: proc(rt: ^Runtime) {
	rt.presentation_need.submitted = rt.presentation_need.pending
	rt.presentation_need.pending = {}
}

// presentation_last_reasons answers why the most recently submitted
// application frame was drawn. It is empty for a frame a host drew only for
// its own overlay or chrome. The cause that led there (an input event, a
// worker wake) is on the Submit entry of the trace.
presentation_last_reasons :: proc(rt: ^Runtime) -> Presentation_Reasons {
	if rt == nil { return {} }
	return rt.presentation_need.submitted
}

// presentation_content_hash covers what a renderer would read: the commands
// and everything their handles resolve to. It is far too slow for anything
// but tests.
@(private)
presentation_content_hash :: proc(rt: ^Runtime) -> u64 {
	h := u64(1469598103934665603)
	for command in rt.display {
		text := fmt.aprint(command, allocator=context.allocator)
		h = hash_mix(h, hash_string(text))
		delete(text)
		#partial switch payload in command.payload {
		case Text_Paint:
			run, ok := paint_text_run_resolve(rt, payload.run)
			if !ok { h = hash_mix(h, 1); continue }
			h = hash_mix(h, hash_string(run.value))
			for glyph in run.glyphs {
				glyph_text := fmt.aprint(glyph, allocator=context.allocator)
				h = hash_mix(h, hash_string(glyph_text))
				delete(glyph_text)
			}
		case Image_Paint:
			view, ok := image_resolve(rt, payload.image)
			h = hash_mix(h, u64(view.width) if ok else 2)
		case Geometry_Paint:
			view, ok := gpu_surface_payload_resolve(rt, payload.geometry)
			payload_text := fmt.aprint(view.revision, view.shifted, ok, allocator=context.allocator)
			h = hash_mix(h, hash_string(payload_text))
			delete(payload_text)
		case Surface_Paint:
			material, _ := style_material_resolve(rt, payload.material)
			layer, geometry, _ := issue248_surface_effect_layer_resolve(rt, command.owner, command.issue248_effect_layer_index)
			surface_text := fmt.aprint(material, layer, geometry, allocator=context.allocator)
			h = hash_mix(h, hash_string(surface_text))
			delete(surface_text)
		}
	}
	return h
}
