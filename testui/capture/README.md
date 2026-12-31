# Capture a frame without a window

`alicorn:testui/capture` draws an application's real frame to a PNG and writes
what is in it as JSON, without opening a window. Use it to look at a change, or
to test what is actually drawn.

## From your application

```odin
import "alicorn:testui/capture"

main :: proc() {
	app := App{}
	if capture.command_line(&app, render) { return }
	ui.run(&app, render, title="My app")
}
```

Pass the same `ui.Program` you give `ui.run` when you have one. Build with
`-define:ALICORN_CAPTURE=true`, then:

```sh
./my-app --capture out/dialog --size 900x640 --scale 2 \
  --click "Open confirmation dialog" --press Tab
```

This writes `out/dialog.png` and `out/dialog.json`. The smallest complete program is
[`capture_app`](../../tests/fixtures/capture_app/main.odin). The Control Gallery does
the same:

```sh
./tools/run_example.sh 08_control_gallery --capture out/dialog \
  --click Overlays --click "Open confirmation dialog" --press Tab
```

| Option | Meaning |
| --- | --- |
| `--size 1200x800` | Viewport in logical pixels |
| `--scale 2` | Physical pixels per logical pixel |
| `--appearance light` | The system's `light` or `dark` setting, for an app that reads `ui.system_color_scheme` while it renders |
| `--text-scale 1.5` | The system's text size setting |
| `--contrast increased` | The system's request for more contrast |
| `--transparency reduced` | The system's request for less transparency |
| `--motion running` | Draw transitions where the last step left them, instead of letting them finish |
| `--redact TARGET` | Leave this element's text and pixels out |
| `--frames 0,50,100` | [Several moments of one change](#several-moments-of-one-change) |
| `--watch KEY` | With `--frames`, report this part even if it stayed |

| Step, in the order given | Meaning |
| --- | --- |
| `--click TARGET`, `--hover TARGET` | Click, or move the pointer there |
| `--press shift+Tab` | Press a key; `primary`, `shift` and `alt` combine |
| `--type TEXT` | Type into the focused field |
| `--scroll X,Y,DELTA` | Scroll at a position |
| `--advance MS` | Let time pass on the application's clock |
| `--wait-for TARGET` | Wait up to 10 seconds for background work to add an element |

`TARGET` is an accessible name, or `key:NAME` for a stable key. Themes your
application chooses for itself stay its own argument or setting.

Time stands still unless a step moves it. After the last step, running
transitions get up to two seconds of that clock to finish, so the same steps draw
the same frame.

A step that fails, such as a name that matches nothing or two things, still
writes the frame it failed on, puts the reason in `problem`, and exits with
status 1. So does a machine that cannot draw. Wrong arguments exit with status 2.

### Several moments of one change

```sh
./my-app --capture out/open --click "Find similar" --frames 0,50,100,200 --watch audition-deck
```

`--frames` draws the moments given in milliseconds after the last step, and then the
frame at which nothing moves any more. They come from one run. It writes each of them,
`out/open-0.png` and `.json` to `out/open-rest.png` and `.json`, all of them side by side
in `out/open.png`, and what happened in `out/open.json`:

```json
{"from": "50", "to": "100", "lines": [
  "chart-pane: moved (-18.6, 0.0), opacity now 0.54, not redrawn",
  "audition-deck: unchanged"], "with_what_they_are_in": 14}
```

| Field | Contents |
| --- | --- |
| `frames` | For each: the time, what has the `focus`, what is `moving`, what the window `waits_for`, and what is `unseen_but_reachable`: out of sight, and still focused or read by a screen reader |
| `changes` | From each to the next, beginning before the last step. What only went along with the part it is in is counted and not listed |
| `largest_step` | The part that went farthest between two frames, looked at every sixtieth of a second and not only in the pictures. To look for a jump, turn a change round: `--click Open --advance 70 --press Escape --frames 0,100` |

`--watch KEY` lists a part even if nothing happened to it. The same checks for tests are in
[TestUI](../README.md#motion).

### Your data

The application runs for real: `on_start` runs, and it reads and writes the files
it always does. **Give it fixture data and its own settings directory** before you
capture, through whatever your application uses for that.

Name fields that hold secrets in code, so no command can forget them:

```odin
capture.command_line(&app, program, redact={"key:api-token"})
```

Their text becomes `[redacted]` in the JSON and a gray box in the PNG. A name
given in code that is not on screen prints a note, because most screens lack the
field: read it, since a renamed key looks the same. A name given with `--redact`
must match, or nothing is written.

Without the define, `--capture` is refused and nothing is drawn, so a release
build cannot be asked for its contents.

## From a test

```odin
h, _ := testui.open(&app, program, width=320, height=240, scale=2)
defer testui.close(&h)
_ = testui.press_key(&h, .Tab)

problem := capture.take(&h, "out/list")      // both files
img, draw_problem := capture.draw(&h)        // or only the pixels
defer capture.image_destroy(&img)
color, ok := capture.image_pixel(img, 21, 50) // logical position
```

Capturing changes nothing in the window. Advance time first if a transition is
running.

Structure and pixels answer different questions. In
[`capture_test.odin`](capture_test.odin) a list has focus, and the tree says so,
but its rows cover the outline. A focus assertion passes; only the pixel check
fails.

## Applications on WebGPU

Capture draws with the shared WebGPU compositor by default, so what it captures
is drawn by the renderer a default native `ui.run` window uses. No opt-in call
is needed. A build that selects the SDL_GPU override
(`-define:ALICORN_RENDERER=sdl_gpu`) draws capture with the SDL_GPU offscreen
renderer instead, so an SDL_GPU capture build needs no wgpu-native runtime. The
former `alicorn:testui/capture/webgpu` package and its `use()` remain as a
compatibility no-op shim for existing code.

```odin
import "alicorn:testui/capture"

// WebGPU is already selected.
```

To compare against the reference SDL_GPU renderer explicitly, import its
opt-out package and call `use()` before capturing:

```odin
import capture_sdl_gpu "alicorn:testui/capture/sdl_gpu"

capture_sdl_gpu.use()
```

Everything else is the same: options, steps, redaction and the JSON, whose
`renderer` field says what drew the image. WebGPU capture asks for the graphics
API a window tries first (Direct3D 12, Metal or Vulkan) and needs the pinned
wgpu-native library; the SDL_GPU opt-out needs SDL_GPU instead. A parity test
draws one frame both ways and compares the pixels, so switching an application
over does not change or lose what it can inspect.

## The JSON

One element per line, so it can be searched and compared as text.

| Field | Contents |
| --- | --- |
| `problem` | Why the run failed, or `null` |
| `renderer`, `platform`, `fonts`, `viewport`, `scale` | What drew the image |
| `frame` | Description and paint revision, the application's clock, and whether motion or a wake was still pending |
| `focus` | The focused `node` and `semantic` element. `visible` is true when the keyboard put focus there. Some controls draw their outline either way, so look at the image to see what is shown |
| `nodes` | What layout and paint retain, in tree order: `key`, `bounds`, `clip`, `drawn`, `paint`, state, and the `source` line that described it |
| `semantics` | What assistive technology sees: `role`, `name`, `value`, `enabled`, `states`, `actions`, and the `node` it belongs to |
| `paint` | Every drawing command in order, with its colors |

`nodes` and `semantics` are separate trees: a decoration has no semantics, and an
item scrolled out of a virtual list has no node. Rectangles are
`[x, y, width, height]` in logical pixels. `drawn` is where an element paints
after clipping. Something later may still cover it: a `paint` command with a
higher `index` is on top. Ids are for joining the lists and change between
versions; use `key` to name an element.

## What it needs, and what it does not cover

The image comes from the WebGPU renderer `ui.run` uses by default, or the
SDL_GPU one after `alicorn:testui/capture/sdl_gpu.use()`, on a target of its
own. It needs a graphics driver: Metal, Direct3D 12 or Vulkan. Linux needs no
display server, and Mesa's software Vulkan driver works (`mesa-vulkan-drivers`
on Ubuntu). Images from different drivers can differ by small amounts, so
compare against an image from the same machine, or check chosen pixels.

Only the bundled fonts are loaded, so scripts they lack show missing glyphs where
a window would use a system font. Check these in a real window: the title bar and
native menus, system fonts, color management, input methods, resizing, frame
timing, and the native accessibility bridge.
