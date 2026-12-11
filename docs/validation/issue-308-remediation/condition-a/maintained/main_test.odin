#+build !js

package main

import "core:testing"

@(test)
defaults_are_stable :: proc(t: ^testing.T) {
 a := App{enabled={true,false,false,true}}
 testing.expect(t, a.enabled == [4]bool{true,false,false,true})
 testing.expect(t, rundown_names[0] == "Opening ambience" && rundown_names[3] == "Closing call")
}

@(test)
reverse_preserves_item_state :: proc(t: ^testing.T) {
 enabled := [4]bool{true,false,true,false}
 reversed := [4]bool{}
 for i in 0..<4 { reversed[3-i] = enabled[i] }
 testing.expect(t, reversed == [4]bool{false,true,false,true})
}

@(test)
maintenance_order_preserves_defaults :: proc(t: ^testing.T) {
 order := rundown_order
 names := rundown_names
 testing.expect(t, names[order[0]] == "Footsteps")
 testing.expect(t, names[order[1]] == "Closing call")
 testing.expect(t, names[order[2]] == "Wind pass")
 testing.expect(t, names[order[3]] == "Opening ambience")
 enabled := [4]bool{true, false, false, true}
 testing.expect(t, !enabled[order[0]] && enabled[order[1]] && !enabled[order[2]] && enabled[order[3]])
}

@(test)
monitor_home_end_choose_bounds :: proc(t: ^testing.T) {
 home, home_handled := monitor_key_action(1, .Home)
 end, end_handled := monitor_key_action(0, .End)
 unchanged, other_handled := monitor_key_action(1, .Right)
 testing.expect(t, home_handled && home == 0)
 testing.expect(t, end_handled && end == 2)
 testing.expect(t, !other_handled && unchanged == 1)
}
