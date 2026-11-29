package alicorn_sdl_gpu

import "core:fmt"
import alicorn "../../runtime"

Issue248_Gradient_Showcase_State :: struct {}

issue248_gradient_showcase_surface :: proc(
	ui: ^alicorn.UI,
	rt: ^alicorn.Runtime,
	label, title, detail: string,
	key: string,
	gradient: alicorn.Issue248_Linear_Gradient,
	shape: alicorn.Surface_Shape,
) {
	owner := alicorn.surface_begin(
		ui,
		alicorn.surface_core_color_role(.Surface),
		key=alicorn.key_string(key),
		style=alicorn.layout_style(.Column, grow=1, min_height=180, padding=24, gap=12),
		shape=shape,
		label=label,
		fill=gradient.stops[0].color,
	)
	if owner == 0 { return }
	if !alicorn.issue248_surface_gradient_set(rt, owner, gradient) {
		alicorn.append_diagnostic(rt, "issue 248 gradient showcase could not attach its gradient")
	}
	_ = alicorn.text(ui, title, key=alicorn.key_string(fmt.tprintf("%s-title", key)),
		style=alicorn.layout_style(height=34),
		text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_SEMIBOLD, font_size=24},
		color=alicorn.Color{0.96, 0.97, 1, 1})
	_ = alicorn.text(ui, detail, key=alicorn.key_string(fmt.tprintf("%s-detail", key)),
		style=alicorn.layout_style(height=26),
		text_style=alicorn.Text_Style{font_size=15},
		color=alicorn.Color{0.88, 0.91, 0.97, 1})
	alicorn.surface_end(ui)
}

issue248_gradient_showcase_build :: proc(
	state: rawptr,
	rt: ^alicorn.Runtime,
	logical_width, logical_height: int,
	_dpi_scale: f32,
) -> alicorn.Node_ID {
	_ = state
	ui, should_build := alicorn.begin_frame(rt)
	if !should_build { return 0 }
	root := alicorn.container_begin(
		&ui,
		.Root,
		label="issue248-gradient-showcase-root",
		key=alicorn.key_string("issue248-gradient-showcase-root"),
		style=alicorn.layout_style(.Column, width=f32(logical_width), height=f32(logical_height),
			padding=32, gap=18, clip=true),
		color=alicorn.Color{0.035, 0.045, 0.065, 1},
	)
	if root == 0 { return 0 }
	_ = alicorn.text(&ui, "Multi-stop gradients", key=alicorn.key_string("issue248-gradient-showcase-title"),
		style=alicorn.layout_style(height=42),
		text_style=alicorn.Text_Style{font_weight=alicorn.FONT_WEIGHT_BOLD, font_size=30},
		color=alicorn.Color{0.96, 0.97, 1, 1})
	_ = alicorn.text(&ui,
		"SDL_GPU fragment shader · resize to inspect rounded clipping and fractional display scale",
		key=alicorn.key_string("issue248-gradient-showcase-subtitle"),
		style=alicorn.layout_style(height=28),
		text_style=alicorn.Text_Style{font_size=15},
		color=alicorn.Color{0.68, 0.74, 0.84, 1})

	horizontal := alicorn.Issue248_Linear_Gradient{
		axis=.Horizontal,
		count=3,
		stops=[8]alicorn.Issue248_Gradient_Stop{
			{0,    alicorn.Color{0.16, 0.57, 0.92, 1}},
			{0.46, alicorn.Color{0.66, 0.31, 0.84, 1}},
			{1,    alicorn.Color{0.97, 0.39, 0.39, 1}},
			{}, {}, {}, {}, {},
		},
	}
	issue248_gradient_showcase_surface(
		&ui, rt, "horizontal three-stop gradient",
		"01  /  HORIZONTAL · 3 STOPS",
		"Unevenly spaced color transitions, clipped to an asymmetric rounded surface.",
		"issue248-gradient-horizontal",
		horizontal,
		alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{top_left=20, top_right=8, bottom_right=20, bottom_left=8}),
	)

	vertical := alicorn.Issue248_Linear_Gradient{
		axis=.Vertical,
		count=8,
		stops=[8]alicorn.Issue248_Gradient_Stop{
			{0,    alicorn.Color{0.16, 0.69, 0.94, 1}},
			{0.12, alicorn.Color{0.34, 0.43, 0.94, 1}},
			{0.28, alicorn.Color{0.62, 0.32, 0.87, 1}},
			{0.46, alicorn.Color{0.91, 0.32, 0.62, 1}},
			{0.63, alicorn.Color{0.99, 0.46, 0.36, 1}},
			{0.81, alicorn.Color{0.98, 0.73, 0.28, 1}},
			{0.91, alicorn.Color{0.42, 0.78, 0.39, 1}},
			{1,    alicorn.Color{0.12, 0.57, 0.62, 1}},
		},
	}
	issue248_gradient_showcase_surface(
		&ui, rt, "vertical eight-stop gradient",
		"02  /  VERTICAL · 8 STOPS",
		"Distinct stop positions with per-corner radii; the shader keeps one bounded surface mesh.",
		"issue248-gradient-vertical",
		vertical,
		alicorn.surface_shape_rounded_corners(alicorn.Surface_Corner_Radii{top_left=8, top_right=22, bottom_right=8, bottom_left=22}),
	)
	_ = alicorn.text(&ui, "Research preview · shader path on Metal · CPU tessellation remains the pixel reference",
		key=alicorn.key_string("issue248-gradient-showcase-footer"),
		style=alicorn.layout_style(height=22),
		text_style=alicorn.Text_Style{font_size=12},
		color=alicorn.Color{0.53, 0.59, 0.69, 1})
	alicorn.container_end(&ui)
	alicorn.end_frame(&ui)
	return root
}

RunIssue248GradientShowcase :: proc() {
	state := Issue248_Gradient_Showcase_State{}
	Run(Application{
		state=rawptr(&state),
		title="Alicorn · Multi-stop Gradients",
		width=1040,
		height=700,
		build=issue248_gradient_showcase_build,
	})
}
