#+build js wasm32, js wasm64p32

package web_host

import "core:fmt"
import "core:mem"
import "core:sys/wasm/js"

// Browser_Scratch owns transient host work such as an accessibility snapshot or
// one DOM event's serialized strings. Callers redirect context.temp_allocator to
// this arena for the scope of the work, then restore the previous allocator and
// destroy the arena. The thread's existing temporary allocations are untouched.
Browser_Scratch :: struct {
	backing:   mem.Allocator,
	arena:     ^mem.Dynamic_Arena,
	allocator: mem.Allocator,
}

browser_scratch_make :: proc(backing := context.allocator) -> Browser_Scratch {
	result := Browser_Scratch{backing=backing}
	result.arena = new(mem.Dynamic_Arena, allocator=backing)
	if result.arena == nil { return {} }
	mem.dynamic_arena_init(result.arena, block_allocator=backing, array_allocator=backing)
	result.allocator = mem.dynamic_arena_allocator(result.arena)
	return result
}

browser_scratch_destroy :: proc(scratch: ^Browser_Scratch) {
	if scratch == nil || scratch.arena == nil { return }
	mem.dynamic_arena_destroy(scratch.arena)
	free(scratch.arena, allocator=scratch.backing)
	scratch^ = {}
}

// browser_evaluate_format formats one script on the heap, evaluates it, and
// releases it immediately instead of accumulating it on the thread's temporary
// allocator.
browser_evaluate_format :: proc(format: string, args: ..any) {
	script := fmt.aprintf(format, ..args, allocator=context.allocator)
	defer delete(script, context.allocator)
	js.evaluate(script)
}
