// Runa's tests use core:testing, which pulls in core:os and is not WASM-compatible.
#+build !js
package runa

import "core:testing"

@(private="file")
CACHE_TEST_FONT :: #load("../../assets/fonts/AtkinsonHyperlegibleMono-Variable.ttf")

// Typing at the end of one long line shapes a new, slightly longer text for each
// key. Those entries are few but large, so the entry cap does not bound them.
@(test)
test_cache_stays_within_its_byte_limit_while_a_long_line_grows :: proc(t: ^testing.T) {
	font, err := font_load(CACHE_TEST_FONT, context.allocator)
	testing.expect_value(t, err, Error.None)
	defer font_destroy(&font)
	cache := cache_make()
	defer cache_destroy(&cache)
	line := make([]u8, 8000)
	defer delete(line)
	for &b in line { b = 'a' }

	for length := 4000; length <= len(line); length += 20 {
		glyphs := shape_text_cached(&font, string(line[:length]), 14, &cache)
		testing.expect_value(t, len(glyphs), length)
		testing.expect(t, cache.bytes <= CACHE_MAX_BYTES)
	}
	testing.expect(t, cache_size(&cache) > 1, "recent lines stay cached")

	for cache_size(&cache) > 0 { evict_lru_tail(&cache) }
	testing.expect_value(t, cache.bytes, 0)
}

// A run larger than the whole limit is still returned intact, and is the only
// entry left.
@(test)
test_cache_keeps_a_run_larger_than_its_byte_limit :: proc(t: ^testing.T) {
	font, err := font_load(CACHE_TEST_FONT, context.allocator)
	testing.expect_value(t, err, Error.None)
	defer font_destroy(&font)
	cache := cache_make()
	defer cache_destroy(&cache)
	_ = shape_text_cached(&font, "short", 14, &cache)
	text := make([]u8, CACHE_MAX_BYTES/size_of(Shaped_Glyph) + 1000)
	defer delete(text)
	for &b in text { b = 'a' }
	glyphs := shape_text_cached(&font, string(text), 14, &cache)
	testing.expect_value(t, len(glyphs), len(text))
	testing.expect_value(t, glyphs[len(glyphs)-1].cluster, u32(len(text)-1))
	testing.expect_value(t, cache_size(&cache), 1)
}
