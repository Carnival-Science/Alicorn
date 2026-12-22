// Runa's tests use core:testing, which pulls in core:os and is not WASM-compatible.
#+build !js
package runa

import "core:testing"

// One glyph per listed byte offset, all equally wide.
@(private="file")
wrap_test_lines :: proc(text: string, clusters: []u32, advance, max_width: f32) -> []Line {
	glyphs := make([]Paragraph_Glyph, len(clusters), context.temp_allocator)
	for &glyph, i in glyphs { glyph = {cluster=clusters[i], x_advance=advance} }
	return wrap_glyphs(text, glyphs, max_width, 20, 15, context.temp_allocator)
}

// A Devanagari vowel sign drawn before its consonant shares the syllable's
// cluster, so one cluster has two or more glyphs. A line break before the
// syllable belongs to the first of them only.
@(test)
test_a_hard_break_happens_once_before_a_cluster_of_several_glyphs :: proc(t: ^testing.T) {
	Case :: struct { name, text: string, clusters: []u32, lines: []int }
	cases := []Case{
		{"after text", "a\nहि", {0, 1, 2, 2}, {2, 2}},
		{"three glyphs, then more text", "a\nहिxa", {0, 1, 2, 2, 2, 8, 9}, {2, 5}},
		{"empty line between", "a\n\nहि", {0, 1, 2, 3, 3}, {2, 1, 2}},
		{"every line", "हि\nहि\nहि", {0, 0, 6, 7, 7, 13, 14, 14}, {3, 3, 2}},
		{"CR LF", "a\r\nहि", {0, 1, 2, 3, 3}, {3, 2}},
		{"one glyph each", "a\nbc\nd", {0, 1, 2, 3, 4, 5}, {2, 3, 1}},
	}
	for c in cases {
		for max_width in ([2]f32{0, 1000}) {
			lines := wrap_test_lines(c.text, c.clusters, 10, max_width)
			testing.expectf(t, len(lines) == len(c.lines), "%s: %d lines, expected %d", c.name, len(lines), len(c.lines))
			for line, i in lines {
				if i < len(c.lines) {
					testing.expectf(t, len(line.glyphs) == c.lines[i], "%s: line %d has %d glyphs, expected %d", c.name, i, len(line.glyphs), c.lines[i])
				}
			}
		}
	}
}

@(test)
test_soft_wraps_keep_a_cluster_whole :: proc(t: ^testing.T) {
	// Room for three glyphs: the second syllable does not fit whole.
	lines := wrap_test_lines("हिहि", {0, 0, 6, 6}, 10, 30)
	testing.expect(t, len(lines) == 2 && len(lines[0].glyphs) == 2 && len(lines[1].glyphs) == 2, "a forced cut must fall between the syllables")
	// A syllable wider than the line overflows instead of being cut.
	lines = wrap_test_lines("\nहि", {0, 1, 1}, 10, 15)
	testing.expect(t, len(lines) == 2 && len(lines[1].glyphs) == 2, "a wide syllable after a hard break stays whole")
}
