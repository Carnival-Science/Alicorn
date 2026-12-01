#+build !js
package alicorn

import "core:testing"

// This fixture mirrors the visible Snap-to categories in Audacity at
// b07d114150d44bc9bb8f61923ba0ff370ec12b93. The numeric keys stand in for the
// consumer's stable Identifier <-> Select key table; they are not list indexes.
@(test)
test_select_audacity_snap_registry_shape_and_cross_group_selection :: proc(t: ^testing.T) {
	beats := [8]Select_Option{
		{key=1001, label="Bar"},
		{key=1002, label="1/2"},
		{key=1003, label="1/4"},
		{key=1004, label="1/8"},
		{key=1005, label="1/16"},
		{key=1006, label="1/32"},
		{key=1007, label="1/64"},
		{key=1008, label="1/128"},
	}
	triplets := [7]Select_Option{
		{key=2001, label="1/2 (triplets)"},
		{key=2002, label="1/4 (triplets)"},
		{key=2003, label="1/8 (triplets)"},
		{key=2004, label="1/16 (triplets)"},
		{key=2005, label="1/32 (triplets)"},
		{key=2006, label="1/64 (triplets)"},
		{key=2007, label="1/128 (triplets)"},
	}
	time := [5]Select_Option{
		{key=3001, label="Seconds"},
		{key=3002, label="Deciseconds"},
		{key=3003, label="Centiseconds"},
		{key=3004, label="Milliseconds"},
		{key=3005, label="Samples"},
	}
	video := [4]Select_Option{
		{key=4001, label="Film frames (24 fps)"},
		{key=4002, label="NTSC frames (29.97 fps)"},
		{key=4003, label="NTSC frames (30 fps)"},
		{key=4004, label="PAL frames (25 fps)"},
	}
	cd := [1]Select_Option{{key=5001, label="CDDA frames (75 fps)"}}
	groups := [5]Select_Group{
		{label="Beats", options=beats[:]},
		{label="Triplets", options=triplets[:]},
		{label="Seconds && samples", options=time[:]},
		{label="Video frames", options=video[:]},
		{label="CD frames", options=cd[:]},
	}

	rt := new_runtime(Rect{0, 0, 360, 260})
	defer destroy_runtime(&rt)
	// Audacity's persisted default is the stable identifier "bar_1_8".
	trigger := select_test_open_groups(&rt, groups[:], 1004)
	if trigger == 0 || !context_menu_is_open(&rt) {
		testing.expect(t, false, "the Audacity-shaped controlled Select should open")
		return
	}

	testing.expect(t, rt.select.group_count == 5 && rt.select.option_count == 25,
		"the Audacity registry should fit as five visible groups and 25 stable options")
	testing.expect(t,
		rt.select.group_labels[0] == "Beats" &&
		rt.select.group_labels[1] == "Triplets" &&
		rt.select.group_labels[2] == "Seconds && samples" &&
		rt.select.group_labels[3] == "Video frames" &&
		rt.select.group_labels[4] == "CD frames",
		"the registry category order and labels should survive adaptation")
	testing.expect(t,
		rt.select.option_keys[0] == 1001 &&
		rt.select.option_keys[7] == 1008 &&
		rt.select.option_keys[8] == 2001 &&
		rt.select.option_keys[14] == 2007 &&
		rt.select.option_keys[15] == 3001 &&
		rt.select.option_keys[19] == 3005 &&
		rt.select.option_keys[20] == 4001 &&
		rt.select.option_keys[23] == 4004 &&
		rt.select.option_keys[24] == 5001,
		"stable option keys should preserve every group boundary and source order")
	testing.expect(t,
		rt.select.selected_key == 1004 &&
		rt.select.option_keys[3] == 1004 &&
		!rt.select.option_disabled[3] &&
		!rt.select.option_disabled[24],
		"the persisted bar_1_8 selection and current all-enabled registry should map directly")

	testing.expect(t, select_handle_key(&rt, .End) && rt.select.active_key == 5001,
		"End should reach the last CD-frame item across all registry groups")
	_, _ = select_test_build_groups(&rt, groups[:], 1004)
	last := select_test_row(&rt, "CDDA frames (75 fps)")
	testing.expect(t, last != 0 && rt.focused == last,
		"keyboard navigation should reveal and focus the final item in the final group")

	testing.expect(t, select_handle_key(&rt, .Home) && rt.select.active_key == 1001,
		"Home should traverse back across every group boundary")
	_, _ = select_test_build_groups(&rt, groups[:], 1004)
	testing.expect(t, select_handle_key(&rt, .Down) && rt.select.active_key == 1002,
		"the first group's ordinary options should remain navigable")
	_, _ = select_test_build_groups(&rt, groups[:], 1004)

	testing.expect(t, select_typeahead(&rt, "cdda"),
		"type-ahead should locate an option in the final consumer group")
	_, _ = select_test_build_groups(&rt, groups[:], 1004)
	testing.expect(t, rt.select.active_key == 5001 &&
		rt.focused == select_test_row(&rt, "CDDA frames (75 fps)"),
		"type-ahead should reveal the stable CDDA option rather than a group header")
	testing.expect(t, select_handle_key(&rt, .Activate),
		"the selected Audacity identifier should commit through the controlled API")
	result, _ := select_test_build_groups(&rt, groups[:], 1004)
	testing.expect(t, result.valid && result.changed && result.selected_key == 5001 && !result.open,
		"selection should return the stable key for cd_75_fps and close the popup")
	testing.expect(t, rt.focused == trigger,
		"selection should restore focus to the original trigger")
}
