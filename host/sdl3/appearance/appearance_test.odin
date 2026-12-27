package sdl3_appearance

import "core:sync"
import "core:testing"
import alicorn "alicorn:runtime"

@(test)
test_shared_appearance_snapshot_merges_only_known_fields :: proc(t: ^testing.T) {
	previous := Snapshot{
		preferences=alicorn.Accessibility_Appearance_Preferences{
			increased_contrast=true,
			reduce_motion=true,
		},
		known=Appearance_Known_Fields{.Increased_Contrast, .Reduce_Motion},
	}
	observed := Snapshot{
		preferences=alicorn.Accessibility_Appearance_Preferences{reduce_transparency=true},
		known=Appearance_Known_Fields{.Reduce_Transparency},
	}
	merged, changed := snapshot_merge(previous, observed)
	testing.expect(t, changed && merged.preferences.increased_contrast && merged.preferences.reduce_motion &&
		merged.preferences.reduce_transparency && !merged.preferences.differentiate_without_color,
		"unsupported or failed preference reads must preserve known values while new supported fields update")
	testing.expect(t, Appearance_Field.Increased_Contrast in merged.known &&
		Appearance_Field.Reduce_Motion in merged.known &&
		Appearance_Field.Reduce_Transparency in merged.known &&
		Appearance_Field.Differentiate_Without_Color not_in merged.known,
		"the normalized snapshot must retain per-field support/query knowledge")

	merged_again, changed_again := snapshot_merge(merged, observed)
	testing.expect(t, !changed_again && merged_again.preferences == merged.preferences,
		"identical native preference notifications must not produce a normalized change")
	cleared := Snapshot{
		preferences=alicorn.Accessibility_Appearance_Preferences{},
		known=Appearance_Known_Fields{.Increased_Contrast},
	}
	merged_cleared, changed_cleared := snapshot_merge(merged, cleared)
	testing.expect(t, changed_cleared && !merged_cleared.preferences.increased_contrast &&
		merged_cleared.preferences.reduce_motion && merged_cleared.preferences.reduce_transparency,
		"a known false preference must update without clearing unrelated known fields")

	scaled := Snapshot{text_scale=1.5, text_scale_known=true}
	merged_scaled, scale_changed := snapshot_merge(merged, scaled)
	unknown_scale, unknown_changed := snapshot_merge(
		merged_scaled,
		Snapshot{preferences=merged_scaled.preferences, known=merged_scaled.known},
	)
	unchanged_scale, unchanged_scale_changed := snapshot_merge(merged_scaled, scaled)
	testing.expect(t, scale_changed && merged_scaled.text_scale == 1.5 && merged_scaled.text_scale_known &&
		!unknown_changed && unknown_scale.text_scale == 1.5 && unknown_scale.text_scale_known &&
		!unchanged_scale_changed && unchanged_scale.text_scale == 1.5,
		"a supported text scale should update once and remain intact when a later native query cannot report it")
}

@(test)
test_shared_appearance_text_scale_updates_root_once_and_preserves_unknown_reads :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 180})
	defer alicorn.destroy_runtime(&rt)
	monitor := Monitor{}
	observed := Snapshot{text_scale=1.75, text_scale_known=true}
	testing.expect(t, monitor_apply_snapshot(&monitor, &rt, observed),
		"a changed native text scale should update the persistent Alicorn root input")
	root := alicorn.style_root_accessibility_observation_get(&rt)
	testing.expect(t, root.text_scale == 1.75 && root.text_scale_known,
		"the host should pass the observed system scale through to Alicorn")

	rt.invalidated = false
	testing.expect(t, !monitor_apply_snapshot(&monitor, &rt, observed) && !rt.invalidated,
		"repeated identical text-scale notifications should not schedule UI work")
	unknown := Snapshot{}
	testing.expect(t, !monitor_apply_snapshot(&monitor, &rt, unknown) && !rt.invalidated,
		"a failed native scale query should preserve the prior value without scheduling work")
	root = alicorn.style_root_accessibility_observation_get(&rt)
	testing.expect(t, root.text_scale == 1.75 && root.text_scale_known,
		"unavailable native scale reads must preserve the last known system setting")
}

@(test)
test_shared_appearance_color_scheme_refresh_keeps_other_preferences :: proc(t: ^testing.T) {
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 180})
	defer alicorn.destroy_runtime(&rt)
	monitor := Monitor{}
	preferences := Snapshot{
		preferences={reduce_motion=true}, known={.Reduce_Motion},
		text_scale=1.5, text_scale_known=true,
	}
	_ = monitor_apply_snapshot(&monitor, &rt, preferences)
	testing.expect(t, color_scheme_refresh(&rt, .DARK), "a new system theme is adopted")
	root := alicorn.style_root_accessibility_observation_get(&rt)
	testing.expect(t, root.color_scheme == .Dark && root.preferences.reduce_motion && root.text_scale == 1.5,
		"the color scheme joins the preferences the platform monitor reported")

	rt.invalidated = false
	testing.expect(t, !color_scheme_refresh(&rt, .DARK) && !color_scheme_refresh(&rt, .UNKNOWN) && !rt.invalidated,
		"the check after every event pump does no work until the theme changes")
	testing.expect(t, !monitor_apply_snapshot(&monitor, &rt, preferences) && !rt.invalidated &&
		alicorn.system_color_scheme(&rt) == .Dark,
		"a platform preference refresh does not erase the color scheme")
	testing.expect(t, color_scheme_refresh(&rt, .LIGHT) && alicorn.system_color_scheme(&rt) == .Light,
		"a later change is adopted")
}

Test_Wake_State :: struct {
	calls:  int,
	accept: bool,
}

test_appearance_wake :: proc(data: rawptr) -> bool {
	state := cast(^Test_Wake_State)data
	state.calls += 1
	return state.accept
}

@(test)
test_shared_appearance_monitor_coalesces_wakes_and_surfaces_one_pending_refresh :: proc(t: ^testing.T) {
	monitor := Monitor{}
	state := Test_Wake_State{accept=true}
	monitor.wake = test_appearance_wake
	monitor.wake_data = rawptr(&state)
	sync.atomic_store(&monitor.active, 1)

	monitor_request_refresh(&monitor)
	testing.expect(t, state.calls == 1 && monitor_pending(&monitor) && sync.atomic_load(&monitor.wake_queued) == 1,
		"the first platform notification marks a pending refresh and queues one host wake")
	monitor_request_refresh(&monitor)
	testing.expect(t, state.calls == 1 && sync.atomic_load(&monitor.wake_queued) == 1,
		"notifications before the event loop runs coalesce into the already queued wake")
	testing.expect(t, monitor_take_pending(&monitor) && !monitor_pending(&monitor) &&
		sync.atomic_load(&monitor.wake_queued) == 0,
		"consuming the pending state clears the wake token")
	monitor_request_refresh(&monitor)
	testing.expect(t, state.calls == 2, "a later notification queues a fresh wake")

	state.accept = false
	sync.atomic_store(&monitor.active, 0)
	monitor_request_refresh(&monitor)
	testing.expect(t, state.calls == 2, "an inactive monitor ignores notifications")
}

test_shared_material_fixture :: proc(rt: ^alicorn.Runtime) -> alicorn.Material_ID {
	return alicorn.style_material_register(rt, alicorn.Style_Material{
		kind=.Analytic_Relief,
		bevel_width=0.75,
		bevel_strength=0.12,
		inner_shadow_strength=0.05,
		outer_shadow_strength=0.2,
		outer_shadow_radius=3,
	})
}

@(test)
test_shared_appearance_regressions_per_preference :: proc(t: ^testing.T) {
	// One synthetic preference transition per field: each must reach the
	// Runtime root observation, invalidate the documented domains, and affect
	// the surfaces that consume it. The runtime owns transition snapping
	// (reduce_motion) and theme text colour recipes (#219); this fixture pins
	// the host-to-runtime half of each preference.
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 180})
	defer alicorn.destroy_runtime(&rt)
	monitor := Monitor{}
	source_material := test_shared_material_fixture(&rt)

	apply :: proc(t: ^testing.T, rt: ^alicorn.Runtime, monitor: ^Monitor, snapshot: Snapshot) -> bool {
		rt.invalidated = false
		return monitor_apply_snapshot(monitor, rt, snapshot)
	}

	if !testing.expect(t, apply(t, &rt, &monitor, Snapshot{
		preferences={increased_contrast=true}, known={.Increased_Contrast},
	}), "increased contrast should reach the runtime") { return }
	root := alicorn.style_root_accessibility_observation_get(&rt)
	testing.expect(t, root.preferences.increased_contrast && rt.invalidated &&
		Appearance_Field.Increased_Contrast in root.known,
		"increased contrast must be reported as a known preference and invalidate the root")
	previous_environment := alicorn.DEFAULT_STYLE_ENVIRONMENT
	contrast_environment := alicorn.DEFAULT_STYLE_ENVIRONMENT
	contrast_environment.accessibility = root.preferences
	domains := alicorn.style_environment_changed_domains(previous_environment, contrast_environment)
	testing.expect(t, alicorn.Style_Domain.Paint in domains && alicorn.Style_Domain.Material in domains &&
		alicorn.Style_Domain.Metrics not_in domains,
		"increased contrast invalidates Paint and Material without changing metrics")
	contrast_variant := alicorn.style_material_accessibility_variant(&rt, contrast_environment, source_material)
	resolved_contrast, contrast_ok := alicorn.style_material_resolve(&rt, contrast_variant)
	testing.expect(t, contrast_variant != source_material && contrast_ok &&
		resolved_contrast.bevel_width >= 1.5 && resolved_contrast.bevel_strength >= 0.75,
		"increased contrast must adapt analytic material bevels")
	contrast_text_color := alicorn.style_environment_color(&rt, contrast_environment, .Text)
	plain_environment := alicorn.DEFAULT_STYLE_ENVIRONMENT
	plain_text_color := alicorn.style_environment_color(&rt, plain_environment, .Text)
	testing.expect(t, contrast_text_color != plain_text_color,
		"theme text colour must react to increased contrast")
	testing.expect(t, !apply(t, &rt, &monitor, Snapshot{
		preferences={increased_contrast=true}, known={.Increased_Contrast},
	}) && !rt.invalidated,
		"an unchanged increased-contrast reread must not rebuild the frame")
	testing.expect(t, apply(t, &rt, &monitor, Snapshot{
		preferences={increased_contrast=false}, known={.Increased_Contrast},
	}), "clearing increased contrast should reach the runtime")

	root = alicorn.style_root_accessibility_observation_get(&rt)
	testing.expect(t, root.preferences.increased_contrast == false,
		"a known false preference must update the root")

	test_case :: proc(t: ^testing.T, rt: ^alicorn.Runtime, monitor: ^Monitor, snapshot: Snapshot) -> bool {
		rt.invalidated = false
		return monitor_apply_snapshot(monitor, rt, snapshot)
	}

	if !testing.expect(t, test_case(t, &rt, &monitor, Snapshot{
		preferences={reduce_transparency=true}, known={.Reduce_Transparency},
	}), "reduced transparency should reach the runtime") { return }
	root = alicorn.style_root_accessibility_observation_get(&rt)
	transparency_environment := alicorn.DEFAULT_STYLE_ENVIRONMENT
	transparency_environment.accessibility = root.preferences
	transparency_domains := alicorn.style_environment_changed_domains(
		previous_environment, transparency_environment,
	)
	transparency_variant := alicorn.style_material_accessibility_variant(
		&rt, transparency_environment, source_material,
	)
	resolved_transparency, transparency_ok := alicorn.style_material_resolve(&rt, transparency_variant)
	testing.expect(t, root.preferences.reduce_transparency && rt.invalidated &&
		alicorn.Style_Domain.Paint in transparency_domains &&
		alicorn.Style_Domain.Material in transparency_domains &&
		transparency_variant != source_material && transparency_ok &&
		resolved_transparency.outer_shadow_strength == 0,
		"reduced transparency must invalidate Paint/Material and remove analytic outer shadows")
	_ = test_case(t, &rt, &monitor, Snapshot{
		preferences={}, known={.Reduce_Transparency},
	})

	if !testing.expect(t, test_case(t, &rt, &monitor, Snapshot{
		preferences={reduce_motion=true}, known={.Reduce_Motion},
	}), "reduced motion should reach the runtime") { return }
	root = alicorn.style_root_accessibility_observation_get(&rt)
	motion_environment := alicorn.DEFAULT_STYLE_ENVIRONMENT
	motion_environment.accessibility = root.preferences
	motion_domains := alicorn.style_environment_changed_domains(previous_environment, motion_environment)
	testing.expect(t, root.preferences.reduce_motion && rt.invalidated &&
		alicorn.Style_Domain.Material in motion_domains &&
		alicorn.Style_Domain.Paint not_in motion_domains,
		"reduced motion must invalidate the Material dependency transitions use to snap")
	_ = test_case(t, &rt, &monitor, Snapshot{preferences={}, known={.Reduce_Motion}})

	if !testing.expect(t, test_case(t, &rt, &monitor, Snapshot{
		preferences={differentiate_without_color=true}, known={.Differentiate_Without_Color},
	}), "differentiate without colour should reach the runtime") { return }
	root = alicorn.style_root_accessibility_observation_get(&rt)
	differentiate_environment := alicorn.DEFAULT_STYLE_ENVIRONMENT
	differentiate_environment.accessibility = root.preferences
	differentiate_domains := alicorn.style_environment_changed_domains(
		previous_environment, differentiate_environment,
	)
	button := alicorn.style_button_resolve(
		&rt, differentiate_environment, .Default, alicorn.Button_Visual_State{selected=true},
	)
	testing.expect(t, root.preferences.differentiate_without_color && rt.invalidated &&
		alicorn.Style_Domain.Paint in differentiate_domains &&
		alicorn.Style_Domain.Material not_in differentiate_domains &&
		button.selected_indicator == .Underline,
		"non-colour cues must invalidate Paint and mark selected buttons geometrically")
	_ = test_case(t, &rt, &monitor, Snapshot{preferences={}, known={.Differentiate_Without_Color}})

	if !testing.expect(t, test_case(t, &rt, &monitor, Snapshot{
		text_scale=1.5, text_scale_known=true,
	}), "Windows text scale should reach the runtime") { return }
	root = alicorn.style_root_accessibility_observation_get(&rt)
	scale_environment := alicorn.DEFAULT_STYLE_ENVIRONMENT
	scale_environment.text_scale = root.text_scale
	scale_domains := alicorn.style_environment_changed_domains(previous_environment, scale_environment)
	testing.expect(t, root.text_scale == 1.5 && root.text_scale_known && rt.invalidated &&
		alicorn.Style_Domain.Metrics in scale_domains &&
		alicorn.Style_Domain.Typography in scale_domains,
		"system text scale must invalidate Metrics and Typography")

	before_scheme := alicorn.style_appearance_revision(&rt)
	if !testing.expect(t, color_scheme_refresh(&rt, .LIGHT), "light/dark should reach the runtime") { return }
	testing.expect(t, alicorn.system_color_scheme(&rt) == .Light &&
		alicorn.style_appearance_revision(&rt) != before_scheme,
		"the system color scheme must update the appearance revision applications cache against")
}

@(test)
test_shared_observation_merge_preserves_color_scheme_and_unknowns :: proc(t: ^testing.T) {
	previous := alicorn.Accessibility_Appearance_Observation{
		preferences={reduce_motion=true},
		known={.Reduce_Motion},
		text_scale=1.25,
		text_scale_known=true,
		color_scheme=.Dark,
	}
	merged := observation_merge_snapshot(previous, Snapshot{
		preferences={increased_contrast=true},
		known={.Increased_Contrast},
	})
	testing.expect(t, merged.color_scheme == .Dark &&
		merged.preferences.increased_contrast && merged.preferences.reduce_motion &&
		Appearance_Field.Increased_Contrast in merged.known &&
		Appearance_Field.Reduce_Motion in merged.known &&
		merged.text_scale == 1.25 && merged.text_scale_known,
		"merging a host snapshot preserves the caller's color scheme and platform-unsupported fields")
}
