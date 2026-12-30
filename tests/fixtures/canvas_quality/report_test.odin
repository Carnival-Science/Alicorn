package canvas_quality

import "core:fmt"
import "core:image"
import "core:image/png"
import "core:math"
import "core:testing"

// -define:CANVAS_REPORT=<directory> writes the scenes as pictures, enlarged, and
// prints how far each is from its reference.
CANVAS_REPORT :: #config(CANVAS_REPORT, "")

save :: proc(img: Image, path: string, zoom: int) {
	w, h := img.width*zoom, img.height*zoom
	data := make([]u8, w*h*3, context.temp_allocator)
	for y in 0..<h { for x in 0..<w {
		p := img.pixels[(y/zoom)*img.width+x/zoom]
		for c in 0..<3 {
			v := p[c]
			v = 12.92*v if v <= 0.0031308 else 1.055*math.pow(v, 1/2.4)-0.055
			data[(y*w+x)*3+c] = u8(clamp(v, 0, 1)*255+0.5)
		}
	} }
	out := image.Image{width=w, height=h, channels=3, depth=8}
	append(&out.pixels, ..data)
	defer delete(out.pixels)
	if error := png.save_to_file(path, &out); error != nil { fmt.println(path, error) }
}

report :: proc(scale: f32) {
	when CANVAS_REPORT != "" {
		for name in Name {
			defer free_all(context.temp_allocator)
			s := make_scene(name)
			got, vertices := draw(&s, scale)
			percent := int(scale*100)
			if scale == 1 || scale == 1.5 { save(got, fmt.tprintf("%s/%v-%d.png", CANVAS_REPORT, name, percent), 4) }
			if len(s.waves) > 0 { fmt.printfln("%-14v %3d%% vertices %6d light %8.1f", name, percent, vertices, light(got)); continue }
			want := reference(&s, scale)
			if scale == 1 { save(want, fmt.tprintf("%s/%v-ideal.png", CANVAS_REPORT, name), 4) }
			e := compare(got, want)
			fmt.printfln("%-14v %3d%% vertices %6d worst %.3f rms %.3f light %.3f", name, percent, vertices, e.worst, e.rms, e.total)
		}
	}
}

// One test for each scale, so that they run side by side.
@(test) test_report_100 :: proc(t: ^testing.T) { report(1) }
@(test) test_report_125 :: proc(t: ^testing.T) { report(1.25) }
@(test) test_report_150 :: proc(t: ^testing.T) { report(1.5) }
@(test) test_report_175 :: proc(t: ^testing.T) { report(1.75) }
@(test) test_report_200 :: proc(t: ^testing.T) { report(2) }
@(test) test_report_300 :: proc(t: ^testing.T) { report(3) }
