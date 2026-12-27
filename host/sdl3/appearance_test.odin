#+build !js

package sdl3_host

import "core:testing"
import alicorn "alicorn:runtime"
import sdl_appearance "alicorn:host/sdl3/appearance"
import "vendor:sdl3"

Hosted_Appearance_Fixture :: struct {
	material:   alicorn.Material_ID,
	button_key: alicorn.UI_Key,
}

hosted_appearance_fixture_render :: proc(
	data: rawptr,
	ui: ^alicorn.UI,
	_width, _height: int,
	_dpi: f32,
) {
	state := cast(^Hosted_Appearance_Fixture)data
	if alicorn.container_begin(ui, .Root, key="hosted-appearance-root") == 0 { return }
	_ = alicorn.button(
		ui,
		"Selected",
		key=state.button_key,
		state=alicorn.Button_State{selected=true},
	)
	surface := alicorn.surface_begin(
		ui,
		alicorn.surface_core_color_role(.Surface),
		key="hosted-appearance-surface",
		style=alicorn.layout_style(width=120, height=40),
		material=state.material,
		physical_height=0.5,
	)
	alicorn.text(ui, "Panel")
	alicorn.surface_end(ui)
	alicorn.container_end(ui)
}

hosted_appearance_material :: proc(rt: ^alicorn.Runtime) -> alicorn.Material_ID {
	return alicorn.style_material_register(rt, alicorn.Style_Material{
		kind=.Analytic_Relief,
		bevel_width=0.75,
		bevel_strength=0.12,
		inner_shadow_strength=0.05,
		outer_shadow_strength=0.2,
		outer_shadow_radius=3,
	})
}

hosted_appearance_environment :: proc(rt: ^alicorn.Runtime) -> alicorn.Style_Environment {
	root := alicorn.style_root_accessibility_observation_get(rt)
	environment := alicorn.DEFAULT_STYLE_ENVIRONMENT
	environment.accessibility = root.preferences
	environment.text_scale = root.text_scale
	return environment
}

@(test)
test_sdl3_webgpu_application_hosted_preferences_match_reference_runtime :: proc(t: ^testing.T) {
	reference := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 180})
	defer alicorn.destroy_runtime(&reference)
	reference_monitor: sdl_appearance.Monitor
	reference_material := hosted_appearance_material(&reference)

	application := SDL3_WebGPU_Application{initialized=true}
	state := Hosted_Appearance_Fixture{button_key=alicorn.key_string("hosted-parity-button")}
	if alicorn.hosted_runtime_init(&application.hosted, alicorn.Hosted_Runtime_Config{
		state=rawptr(&state),
		logical_width=320, logical_height=180, pixel_width=320, pixel_height=180, dpi_scale=1,
		post_wake=proc(data: rawptr) -> bool { return true },
		render=hosted_appearance_fixture_render,
	}) != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize for the appearance parity test")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)
	hosted_rt, _ := alicorn.hosted_runtime_borrow(&application.hosted)
	hosted_material := hosted_appearance_material(hosted_rt)
	state.material = hosted_material

	snapshots := [?]sdl_appearance.Snapshot{
		{
			preferences={increased_contrast=true},
			known={.Increased_Contrast},
		},
		{
			preferences={increased_contrast=true, differentiate_without_color=true},
			known={.Increased_Contrast, .Differentiate_Without_Color},
		},
		{
			preferences={increased_contrast=true, differentiate_without_color=true, reduce_transparency=true},
			known={.Increased_Contrast, .Differentiate_Without_Color, .Reduce_Transparency},
		},
		{
			preferences={
				increased_contrast=true,
				differentiate_without_color=true,
				reduce_transparency=true,
				reduce_motion=true,
			},
			known={.Increased_Contrast, .Differentiate_Without_Color, .Reduce_Transparency, .Reduce_Motion},
		},
		{
			preferences={reduce_motion=true},
			known={.Increased_Contrast, .Differentiate_Without_Color, .Reduce_Transparency, .Reduce_Motion},
			text_scale=1.5,
			text_scale_known=true,
		},
	}
	for snapshot in snapshots {
		reference.invalidated = false
		reference_changed := sdl_appearance.monitor_apply_snapshot(&reference_monitor, &reference, snapshot)
		hosted_changed, status := sdl3_webgpu_application_apply_appearance_snapshot(&application, snapshot)
		if !testing.expect(t, status == .Ok && reference_changed == hosted_changed,
			"both renderers must accept the same appearance snapshot with the same change result") { return }
		reference_root := alicorn.style_root_accessibility_observation_get(&reference)
		hosted_root := alicorn.style_root_accessibility_observation_get(hosted_rt)
		if !testing.expect(t, reference_root == hosted_root,
			"the reference and hosted runtimes must receive identical preference observations") { return }
		if !testing.expect(t, reference.invalidated == hosted_rt.invalidated,
			"both runtimes must report the same pending description work") { return }

		reference_environment := hosted_appearance_environment(&reference)
		hosted_environment := hosted_appearance_environment(hosted_rt)
		reference_variant := alicorn.style_material_accessibility_variant(
			&reference, reference_environment, reference_material,
		)
		hosted_variant := alicorn.style_material_accessibility_variant(
			hosted_rt, hosted_environment, hosted_material,
		)
		reference_resolved, reference_ok := alicorn.style_material_resolve(&reference, reference_variant)
		hosted_resolved, hosted_ok := alicorn.style_material_resolve(hosted_rt, hosted_variant)
		testing.expect(t, reference_ok && hosted_ok && reference_resolved == hosted_resolved &&
			(reference_variant == reference_material) == (hosted_variant == hosted_material),
			"analytic materials must resolve to identical preference-adapted variants on both renderers")
		testing.expect(t, alicorn.style_environment_color(&reference, reference_environment, .Text) ==
			alicorn.style_environment_color(hosted_rt, hosted_environment, .Text),
			"theme text colour must react identically to appearance changes on both renderers")
	}

	testing.expect(t, sdl_appearance.color_scheme_refresh(&reference, .DARK))
	testing.expect(t, sdl3_webgpu_application_set_color_scheme(&application, .DARK) == .Ok)
	testing.expect(t, alicorn.system_color_scheme(&reference) == .Dark &&
		alicorn.system_color_scheme(&reference) == alicorn.system_color_scheme(hosted_rt),
		"light/dark reports must agree across the reference and hosted paths")
}

@(test)
test_sdl3_webgpu_application_preference_changes_invalidate_hosted_description :: proc(t: ^testing.T) {
	application := SDL3_WebGPU_Application{initialized=true}
	state := Hosted_Appearance_Fixture{button_key=alicorn.key_string("hosted-preference-button")}
	if alicorn.hosted_runtime_init(&application.hosted, alicorn.Hosted_Runtime_Config{
		state=rawptr(&state),
		logical_width=320, logical_height=180, pixel_width=320, pixel_height=180, dpi_scale=1,
		post_wake=proc(data: rawptr) -> bool { return true },
		render=hosted_appearance_fixture_render,
	}) != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize for the hosted preference regression")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)
	rt, _ := alicorn.hosted_runtime_borrow(&application.hosted)
	state.material = hosted_appearance_material(rt)
	_ = alicorn.hosted_runtime_step(&application.hosted, 1)
	node, found := alicorn.node_by_key(rt, state.button_key, .Button)
	if !testing.expect(t, found, "the hosted fixture should retain its button") { return }

	expect_change :: proc(
		t: ^testing.T,
		application: ^SDL3_WebGPU_Application,
		rt: ^alicorn.Runtime,
		node: alicorn.Node_ID,
		snapshot: sdl_appearance.Snapshot,
		paint_advances: bool,
		material_advances: bool,
		metrics_advances: bool,
		typography_advances: bool,
	) {
		before := rt.nodes[node].style_generations
		semantic := rt.semantic_revision
		changed, status := sdl3_webgpu_application_apply_appearance_snapshot(application, snapshot)
		if !testing.expect(t, status == .Ok && changed,
			"a changed appearance snapshot should invalidate the hosted runtime") { return }
		step := alicorn.hosted_runtime_step(&application.hosted, 2)
		after := rt.nodes[node].style_generations
		testing.expect(t, step.description_built && rt.semantic_revision == semantic,
			"a preference change should describe the application once without changing semantics")
		testing.expect(t, (after.paint > before.paint) == paint_advances &&
			(after.material > before.material) == material_advances &&
			(after.metrics > before.metrics) == metrics_advances &&
			(after.typography > before.typography) == typography_advances,
			"each preference must advance exactly the style domains its consumer uses")
	}

	expect_change(t, &application, rt, node,
		sdl_appearance.Snapshot{
			preferences={increased_contrast=true},
			known={.Increased_Contrast},
		},
		paint_advances=true, material_advances=true,
		metrics_advances=false, typography_advances=false)
	expect_change(t, &application, rt, node,
		sdl_appearance.Snapshot{
			preferences={differentiate_without_color=true},
			known={.Differentiate_Without_Color},
		},
		paint_advances=true, material_advances=false,
		metrics_advances=false, typography_advances=false)
	expect_change(t, &application, rt, node,
		sdl_appearance.Snapshot{
			preferences={reduce_transparency=true},
			known={.Reduce_Transparency},
		},
		paint_advances=true, material_advances=true,
		metrics_advances=false, typography_advances=false)
	expect_change(t, &application, rt, node,
		sdl_appearance.Snapshot{
			preferences={reduce_motion=true},
			known={.Reduce_Motion},
		},
		paint_advances=false, material_advances=true,
		metrics_advances=false, typography_advances=false)
	expect_change(t, &application, rt, node,
		sdl_appearance.Snapshot{text_scale=1.5, text_scale_known=true},
		paint_advances=false, material_advances=false,
		metrics_advances=true, typography_advances=true)

	changed, status := sdl3_webgpu_application_apply_appearance_snapshot(&application, sdl_appearance.Snapshot{
		preferences={increased_contrast=true, differentiate_without_color=true, reduce_transparency=true, reduce_motion=true},
		known={.Increased_Contrast, .Differentiate_Without_Color, .Reduce_Transparency, .Reduce_Motion},
		text_scale=1.5,
		text_scale_known=true,
	})
	testing.expect(t, status == .Ok && !changed,
		"an identical repeated preference snapshot must not schedule another description")
}

@(test)
test_sdl3_webgpu_application_event_pump_consumes_pending_appearance_refresh :: proc(t: ^testing.T) {
	application := SDL3_WebGPU_Application{initialized=true}
	if alicorn.hosted_runtime_init(&application.hosted, alicorn.Hosted_Runtime_Config{
		logical_width=160, logical_height=100, pixel_width=160, pixel_height=100, dpi_scale=1,
		post_wake=proc(data: rawptr) -> bool { return true },
		render=proc(data: rawptr, ui: ^alicorn.UI, _, _: int, _: f32) {},
	}) != .Ok {
		testing.expect(t, false, "Hosted_Runtime must initialize before the appearance event test")
		return
	}
	defer alicorn.hosted_runtime_destroy(&application.hosted)

	application.appearance_monitor.active = 1
	application.appearance_monitor.refresh_pending = 1
	application.appearance_monitor.wake_queued = 1
	testing.expect(t, sdl_appearance.monitor_pending(&application.appearance_monitor),
		"the test should stage a pending appearance notification")
	_ = sdl3_webgpu_application_refresh_appearance(&application)
	testing.expect(t, !sdl_appearance.monitor_pending(&application.appearance_monitor),
		"a host refresh must consume the pending notification even when the reread is unchanged")

	application.appearance_monitor.refresh_pending = 1
	application.appearance_monitor.wake_queued = 1
	result := sdl3_webgpu_application_handle_event(&application, sdl3.Event{type=.SYSTEM_THEME_CHANGED})
	testing.expect(t, result == .Handled && !sdl_appearance.monitor_pending(&application.appearance_monitor),
		"the hosted event path must drain a pending appearance refresh before processing the event")
}
