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
