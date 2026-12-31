package main

import alicorn "alicorn:runtime"

LOOKS := [8]alicorn.Button_Look{
	alicorn.button_look("bench.look_0", shaped(0)), alicorn.button_look("bench.look_1", shaped(1)),
	alicorn.button_look("bench.look_2", shaped(2)), alicorn.button_look("bench.look_3", shaped(3)),
	alicorn.button_look("bench.look_4", shaped(4)), alicorn.button_look("bench.look_5", shaped(5)),
	alicorn.button_look("bench.look_6", shaped(6)), alicorn.button_look("bench.look_7", shaped(7)),
}

shaped :: proc "contextless" (radius: f32) -> alicorn.Button_Recipe {
	recipe := alicorn.default_button_recipe(alicorn.Button_Variant.Toolbar)
	recipe.shape = {kind=.Rounded_Rectangle, corner_radius=radius}
	return recipe
}

bench_theme :: proc() -> alicorn.Style_Theme { return alicorn.DEFAULT_STYLE_THEME }

bench_button :: proc(ctx: ^alicorn.UI, label: string, key: alicorn.UI_Key, state: alicorn.Button_State, index: int, own: bool) -> bool {
	if own { return alicorn.button_simple(ctx, label, key=key, state=state, look=LOOKS[index%8]) }
	return alicorn.button_simple(ctx, label, key=key, state=state, variant=.Toolbar)
}
