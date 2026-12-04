package main

import "core:fmt"
import "core:math"
import "core:strconv"
import "core:strings"
import alicorn "alicorn:runtime"
import ui "alicorn:ui"

GAIN_MIN :: f32(-60)
GAIN_MAX :: f32(6)
GAIN_STEP :: f32(0.1)
DIAL_DRAG_HEIGHT :: f32(180)
DIAL_START_ANGLE :: f32(0.75*math.PI)
DIAL_SWEEP :: f32(1.5*math.PI)

Audio_Drag :: struct {
    active: bool,
    start_y: f32,
    start_gain: f32,
}

Audio_App :: struct {
    gain: f32,
    entry: ui.Text_Buffer,
    entry_invalid: bool,
    drag: Audio_Drag,
    reduce_motion: bool,
    refresh_pending: bool,
}

audio_format_gain :: proc(value: f32) -> string {
    if value > 0 { return fmt.tprintf("+%.1f dB", value) }
    return fmt.tprintf("%.1f dB", value)
}

audio_sync_entry :: proc(app: ^Audio_App) {
    value := fmt.tprintf("%.1f", app.gain)
    if app.gain > 0 { value = fmt.tprintf("+%.1f", app.gain) }
    _ = ui.text_buffer_set(&app.entry, value)
}

audio_normalize_gain :: proc(value: f32) -> f32 {
    bounded := clamp(value, GAIN_MIN, GAIN_MAX)
    return clamp(math.round(bounded*10)/10, GAIN_MIN, GAIN_MAX)
}

audio_app_init :: proc(app: ^Audio_App) -> bool {
    if app == nil { return false }
    entry, ok := ui.text_buffer("0.0")
    if !ok { return false }
    app^ = Audio_App{gain=0, entry=entry}
    return true
}

audio_app_destroy :: proc(app: ^Audio_App) {
    if app == nil { return }
    ui.text_buffer_destroy(&app.entry)
    app^ = {}
}

audio_apply_entry :: proc(app: ^Audio_App) -> bool {
    input := strings.trim_space(app.entry.text)
    value, ok := strconv.parse_f32(input)
    if !ok || value < GAIN_MIN || value > GAIN_MAX {
        app.entry_invalid = true
        return false
    }
    before := app.gain
    app.gain = audio_normalize_gain(value)
    app.entry_invalid = false
    audio_sync_entry(app)
    return before != app.gain
}

audio_schedule_refresh :: proc(app: ^Audio_App, ctx: ^ui.UI) {
    if app.refresh_pending { return }
    app.refresh_pending = ui.after_frame(ctx, rawptr(app), proc(data: rawptr, rt: ^alicorn.Runtime) {
        state := cast(^Audio_App)data
        state.refresh_pending = false
        alicorn.invalidate_root(rt, "Output gain value changed after readout")
    })
}

audio_dial_circle :: proc(
    ctx: ^ui.UI,
    key: string,
    size: f32,
    fill: alicorn.Color,
    stroke: alicorn.Paint_Stroke = {},
    label := "dial face",
) -> alicorn.Node_ID {
    id := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Accent),
        key=ui.key_string(key),
        style=ui.layout_style(.Column, width=size, height=size),
        shape=alicorn.surface_shape_circle(),
        fill=fill, stroke=stroke, label=label)
    if id != 0 { ui.surface_end(ctx) }
    return id
}

audio_dial_arc :: proc(ctx: ^ui.UI, key: string, size, sweep, width: f32, color: alicorn.Color) {
    arc := alicorn.surface_begin(ctx, alicorn.surface_core_color_role(.Accent),
        key=ui.key_string(key),
        style=ui.layout_style(width=size, height=size),
        shape=alicorn.surface_shape_arc(DIAL_START_ANGLE, sweep, radius=0.45),
        fill=alicorn.Color{0, 0, 0, 0},
        stroke=alicorn.Paint_Stroke{color=color, width=width},
        label="gain range arc")
    if arc == 0 { return }
    ui.surface_end(ctx)
    _ = alicorn.position_child(ctx, arc, alicorn.positioned(0, 0))
}

audio_dial :: proc(app: ^Audio_App, ctx: ^ui.UI, size: f32) {
    owner, _ := alicorn.button_begin(ctx, "Output gain",
        key=ui.key_string("output-gain.slider"),
        style=ui.layout_style(.Column, width=size, height=size, align=.Center),
        presentation=.Custom, pointer_hit_shape=.Circle)
    if owner == 0 { return }
    defer alicorn.button_end(ctx)

    _ = ui.interaction_scope(ctx, owner, rawptr(app), alicorn.Interaction_Scope_Options{
        keys={.Left, .Right, .Up, .Down, .Home},
        pointers={.Primary_Down},
        semantic_actions={.Increment, .Decrement, .Set_Value},
    })
    before := app.gain
    for {
        event, found := ui.interaction_event_next(ctx, owner)
        if !found { break }
        if event.kind == .Key {
            step := f32(1)
            if event.modifiers.shift { step = GAIN_STEP }
            #partial switch event.key {
            case .Right, .Up: app.gain += step
            case .Left, .Down: app.gain -= step
            case .Home: app.gain = 0
            }
        } else {
            switch event.pointer.kind {
            case .Down:
                if ui.pointer_capture_begin(ctx, owner) {
                    app.drag = Audio_Drag{true, event.pointer.y, app.gain}
                    _ = alicorn.focus(ctx.runtime, owner)
                }
            case .Move:
                if app.drag.active {
                    delta := (app.drag.start_y-event.pointer.y)/DIAL_DRAG_HEIGHT*(GAIN_MAX-GAIN_MIN)
                    if event.pointer.modifiers.shift { delta *= 0.1 }
                    app.gain = app.drag.start_gain+delta
                }
            case .Up:
                app.drag = {}
            case .Cancel:
                if app.drag.active { app.gain = app.drag.start_gain }
                app.drag = {}
            }
        }
    }
    for {
        request, found := ui.interaction_semantic_action_next(ctx, owner)
        if !found { break }
         #partial switch request.action {
        case .Increment: app.gain += GAIN_STEP
        case .Decrement: app.gain -= GAIN_STEP
        case .Set_Value: app.gain = f32(request.numeric_value)
        }
    }
    app.gain = audio_normalize_gain(app.gain)
    if app.gain != before {
        app.entry_invalid = false
        audio_sync_entry(app)
    }
    _ = alicorn.semantic_description(ctx, .Slider, "Output gain",
        description="Master output level in decibels. Up and Right raise gain; Down and Left lower it; Home resets to zero.",
        value=audio_format_gain(app.gain), actions={.Focus})
    _ = alicorn.semantic_numeric_range(ctx, f64(app.gain), f64(GAIN_MIN), f64(GAIN_MAX), f64(GAIN_STEP))

    progress := (app.gain-GAIN_MIN)/(GAIN_MAX-GAIN_MIN)
    angle := DIAL_START_ANGLE+progress*DIAL_SWEEP
    track := ui.rgb(0x35434A)
    accent := ui.rgb(0x72D9B5)
    face_color := ui.rgb(0x1E292E)
    face := audio_dial_circle(ctx, "face", size-10, face_color,
        alicorn.Paint_Stroke{color=ui.rgb(0x516168), width=1}, "gain dial face")
    if face != 0 { _ = alicorn.position_child(ctx, face, alicorn.positioned(5, 5)) }
    audio_dial_arc(ctx, "track", size, DIAL_SWEEP, 3, track)
    audio_dial_arc(ctx, "value", size, progress*DIAL_SWEEP, 3, accent)

    dot := audio_dial_circle(ctx, "marker", 10, ui.rgb(0xF7C86A), label="gain value marker")
    if dot != 0 {
        _ = alicorn.position_child(ctx, dot, alicorn.positioned((size-10)*0.5, (size-10)*0.5))
        radius := size*0.34
        target := ui.Motion_Target{translation=ui.Motion_Vector2{
            f64(math.cos(angle)*radius), f64(math.sin(angle)*radius),
        }, has_translation=true}
        intent := ui.Motion_Intent(.Settle)
        if app.reduce_motion { intent = .Snap }
        _ = ui.motion(ctx, dot, target, intent=intent)
    }
    hover := audio_dial_circle(ctx, "hover", size-10, alicorn.Color{0, 0, 0, 0},
        alicorn.Paint_Stroke{color=ui.rgb(0x72D9B5), width=1}, "gain hover ring")
    if hover != 0 {
        _ = alicorn.position_child(ctx, hover, alicorn.positioned(5, 5))
        _ = alicorn.visual_part_attach(ctx, hover, owner,
            alicorn.visual_part_core(.Overlay), .Owner_Hovered)
    }
    focus := audio_dial_circle(ctx, "focus", size, alicorn.Color{0, 0, 0, 0},
        alicorn.Paint_Stroke{color=ui.rgb(0xF7C86A), width=2}, "gain keyboard focus ring")
    if focus != 0 {
        _ = alicorn.position_child(ctx, focus, alicorn.positioned(0, 0))
        _ = alicorn.visual_part_attach(ctx, focus, owner,
            alicorn.visual_part_core(.Focus_Indicator), .Owner_Focus_Visible)
    }
}

audio_render :: proc(app: ^Audio_App, ctx: ^ui.UI) {
    if ui.panel(ctx, grow=1, padding=12, gap=8, fill=ui.rgb(0x11181C)) {
        if ui.row(ctx, gap=8, align=.Center) {
            _ = ui.box(ctx, width=4, height=18, fill=ui.rgb(0x72D9B5))
            if ui.column(ctx, gap=1) {
                ui.text(ctx, "MASTER OUT", size=12, color=ui.rgb(0xA7B8BC))
                ui.text(ctx, "STEREO  /  OUTPUT STAGE", size=10, color=ui.rgb(0x71858A))
            }
            ui.text(ctx, "−60 to +6 dB", size=10, color=ui.rgb(0x71858A))
        }
        if ui.row(ctx, gap=14, align=.Center) {
            audio_dial(app, ctx, 112)
            if ui.column(ctx, gap=2, grow=1) {
                ui.text(ctx, "OUTPUT GAIN", size=11, color=ui.rgb(0x72D9B5))
                ui.text(ctx, audio_format_gain(app.gain), key=ui.key_string("gain-readout"),
                    size=36, color=ui.rgb(0xF3F0E8))
                ui.text(ctx, "MASTER BUS  ·  dB", size=10, color=ui.rgb(0x889B9F))
            }
        }
        if ui.row(ctx, width=-1, gap=8, align=.Center) {
            ui.text(ctx, "GAIN", size=10, color=ui.rgb(0x9AADB0))
            field := alicorn.text_field_controlled(ctx, &app.entry,
                key=ui.key_string("gain-entry"),
                style=ui.layout_style(.Row, height=34, grow=1, padding=8))
            if field.node != 0 {
                _ = alicorn.semantic_text_field_label(ctx, "Manual gain in decibels")
                _ = ui.interaction_scope(ctx, field.node, rawptr(app), alicorn.Interaction_Scope_Options{
                    keys={.Escape}, text_preempt_keys={.Escape},
                })
                for {
                    event, found := ui.interaction_event_next(ctx, field.node)
                    if !found { break }
                    if event.kind == .Key && event.key == .Escape {
                        audio_sync_entry(app)
                        app.entry_invalid = false
                        alicorn.invalidate_root(ctx.runtime, "restore applied output gain after Escape")
                    }
                }
                if field.changed { app.entry_invalid = false }
                if field.submitted && audio_apply_entry(app) { audio_schedule_refresh(app, ctx) }
                if app.entry_invalid {
                    _ = alicorn.semantic_augment(ctx,
                        description="Enter a decimal value from −60.0 to +6.0 dB.",
                        states_add=alicorn.semantic_states_add({}, .Invalid))
                }
            }
            if ui.button(ctx, "Reset gain", key=ui.key_string("reset-gain"), width=112, height=34) {
                changed := app.gain != 0
                app.gain = 0
                app.entry_invalid = false
                audio_sync_entry(app)
                if changed { audio_schedule_refresh(app, ctx) }
            }
        }
        if app.entry_invalid {
            ui.text(ctx, "Invalid value. Enter −60.0 to +6.0 dB.", size=10, color=ui.rgb(0xFF9B8F))
        }
    }
}

main :: proc() {
    app: Audio_App
    if !audio_app_init(&app) { return }
    defer audio_app_destroy(&app)
    ui.run(&app, audio_render, title="Output Gain", width=720, height=480)
}
