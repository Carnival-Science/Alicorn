#+build !js
package ui

import "core:testing"
import alicorn "alicorn:runtime"

// A secondary window's render owns its root on every host. The SDL_GPU bridge
// used to add one of its own, so a description written for the hosted WebGPU
// loop ended up with a root inside a root.
@(test)
test_native_secondary_window_render_owns_its_root :: proc(t: ^testing.T) {
	render :: proc(data: rawptr, ctx: ^alicorn.UI, _width, _height: int, _dpi: f32) {
		if alicorn.container_begin(ctx, .Root, label="window-root", key="window-root") != 0 {
			_ = alicorn.text(ctx, "child window", key="content")
			alicorn.container_end(ctx)
		}
	}
	bridge := Run_Native_Window_Bridge{config={render=render}}
	rt := alicorn.new_runtime(alicorn.Rect{0, 0, 320, 240})
	defer alicorn.destroy_runtime(&rt)
	root := run_native_window_build(&bridge, &rt, 320, 240, 1)
	declared, found := alicorn.node_by_key(&rt, "window-root", .Root)
	testing.expect(t, found && root == declared, "the host is given the render's own root")
	_, added := alicorn.node_by_key(&rt, "alicorn.ui.root", .Root)
	testing.expect(t, !added, "the bridge adds no second root")
}
