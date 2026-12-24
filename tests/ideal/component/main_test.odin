package main

import "core:testing"
import "alicorn:testui"

@(test)
instances_are_independent :: proc(t: ^testing.T) {
	app: App
	h, _ := testui.open(&app, render)
	defer testui.close(&h)
	plus := testui.find(&h, {name="+", match_name=true})
	defer testui.destroy_find_result(&plus)
	testing.expect_value(t, plus.match, testui.Find_Match.Ambiguous)
	testing.expect_value(t, testui.click(&h, "+"), testui.Status.Ambiguous_Element)
}
