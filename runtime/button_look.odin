package alicorn

import "base:runtime"

// A button look is an appearance a component or an application owns: a name and
// the recipe it has when no theme says otherwise. Declare it once at package
// scope and pass it wherever a Button takes a look:
//
//	PLAY := button_look("app.transport.play", Button_Recipe{surface_role=.Accent, ...})
//
// Nothing is registered. A Runtime copies the declaration the first time a
// button uses it, so any number of windows and Runtimes can share one. A theme
// replaces the recipe through Style_Theme.button_looks.

Button_Look_ID :: distinct u64

// Button_Look is made by button_look. Its fields are for reading: a changed
// recipe needs a name of its own.
Button_Look :: struct {
	id:        Button_Look_ID,
	signature: u64,
	name:      string,
	recipe:    Button_Recipe,
}

// Button_Look_Override is one entry of Style_Theme.button_looks. It replaces the
// whole recipe. Start from default_button_recipe to change only part of it.
Button_Look_Override :: struct {
	look:   Button_Look_ID,
	recipe: Button_Recipe,
}

// Button_Look_Index is what a retained button stores: a position in one Runtime's
// looks, starting at 1. Zero is a button that uses its variant.
Button_Look_Index :: distinct u16

// A program has a fixed set of looks. Reaching this many means the names are
// being made up while it runs, and a Runtime never forgets one.
BUTTON_LOOK_LIMIT :: 1024

Runtime_Button_Look :: struct {
	id:        Button_Look_ID,
	signature: u64,
	name:      string, // owned by the Runtime
	recipe:    Button_Recipe,
}

// button_look names an appearance. The name needs a namespace, as in
// "kit.palette.row", so that independent packages cannot meet by accident. A
// name without one is reported by the first button that uses the look.
//
// It is contextless because package-scope initializers have no context. A
// procedure that computes the recipe there must be contextless too.
button_look :: proc "contextless" (name: string, recipe: Button_Recipe) -> Button_Look {
	look := Button_Look{name=name, recipe=recipe}
	look.recipe.defined = true
	dot := -1
	for index in 0..<len(name) { if name[index] == '.' { dot = index } }
	if dot > 0 && dot < len(name)-1 {
		look.id = Button_Look_ID(style_extension_role_hash(name[:dot], name[dot+1:], 3))
	}
	look.signature = hash_string(name)
	look.signature = button_look_hash_value(look.signature, &look.recipe, type_info_of(Button_Recipe))
	return look
}

// button_override makes the entry with which a theme replaces a look's recipe.
button_override :: proc "contextless" (look: Button_Look, recipe: Button_Recipe) -> Button_Look_Override {
	override := Button_Look_Override{look=look.id, recipe=recipe}
	override.recipe.defined = true
	return override
}

default_button_look_recipe :: proc "contextless" (look: Button_Look) -> Button_Recipe { return look.recipe }

default_button_variant_recipe :: proc "contextless" (variant: Button_Variant) -> Button_Recipe {
	index := int(variant)
	return button_recipe_defaults.recipes[index if index < BUTTON_VARIANT_COUNT else 0]
}

// default_button_recipe is the recipe a look or a built-in variant has without a
// theme. Change a copy of it to derive another.
default_button_recipe :: proc{default_button_look_recipe, default_button_variant_recipe}

@(private, rodata)
button_recipe_defaults := DEFAULT_BUTTON_RECIPES

// Fields are hashed one by one because the padding between them is not part of
// the value.
@(private="file")
button_look_hash_value :: proc "contextless" (seed: u64, value: rawptr, type: ^runtime.Type_Info) -> u64 {
	h := seed
	base := runtime.type_info_base(type)
	#partial switch info in base.variant {
	case ^runtime.Type_Info_Struct:
		for index in 0..<int(info.field_count) {
			h = button_look_hash_value(h, rawptr(uintptr(value)+info.offsets[index]), info.types[index])
		}
	case ^runtime.Type_Info_Union:
		tag := (^u8)(uintptr(value)+info.tag_offset)^
		h = hash_mix(h, u64(tag))
		if tag != 0 { h = button_look_hash_value(h, value, info.variants[tag-1]) }
	case:
		for index in 0..<base.size { h = hash_mix(h, u64(([^]u8)(value)[index])) }
	}
	return h
}

// button_look_use finds the look a button asked for in this Runtime. unset is
// the variant the calling procedure has when the caller names none.
@(private)
button_look_use :: proc(rt: ^Runtime, look: Button_Look, variant, unset: Button_Variant) -> Button_Look_Index {
	if !look.recipe.defined { return 0 }
	if variant != unset {
		append_diagnostic(rt, trace_format(rt, "a button was given both the look %q and the variant .%v; using the look", look.name, variant))
	}
	if index, found := rt.button_look_index[look.id]; found && rt.button_looks[index-1].signature == look.signature { return index }
	return button_look_adopt(rt, look)
}

@(private="file")
button_look_adopt :: proc(rt: ^Runtime, look: Button_Look) -> Button_Look_Index {
	if look.id == 0 {
		append_diagnostic(rt, trace_format(rt, "button look %q needs a namespaced name such as \"app.transport.play\"; using .Default", look.name))
		return 0
	}
	if index, found := rt.button_look_index[look.id]; found {
		known := rt.button_looks[index-1].name
		if known == look.name {
			append_diagnostic(rt, trace_format(rt, "button look %q is declared twice with different recipes; using the first. Give one of them another name, or change the recipe in the theme", look.name))
			return index
		}
		append_diagnostic(rt, trace_format(rt, "button looks %q and %q have the same ID; rename one. Using .Default for %q", known, look.name, look.name))
		return 0
	}
	if len(rt.button_looks) >= BUTTON_LOOK_LIMIT {
		append_diagnostic(rt, trace_format(rt, "more than %d button looks are in use, so %q was not added. Declare looks once at package scope instead of naming them while the program runs", BUTTON_LOOK_LIMIT, look.name))
		return 0
	}
	if !style_button_recipe_is_valid(look.recipe) {
		append_diagnostic(rt, trace_format(rt, "the recipe of button look %q is not valid; using .Default", look.name))
		return 0
	}
	if !style_button_recipe_materials_valid(rt, look.recipe) {
		append_diagnostic(rt, trace_format(rt, "button look %q uses a material this Runtime does not have; using .Default. Materials belong in a theme's override", look.name))
		return 0
	}
	append(&rt.button_looks, Runtime_Button_Look{
		id=look.id, signature=look.signature, name=owned(look.name, rt.persistent_allocator), recipe=look.recipe,
	})
	index := Button_Look_Index(len(rt.button_looks))
	rt.button_look_index[look.id] = index
	return index
}

@(private)
button_looks_destroy :: proc(rt: ^Runtime) {
	for look in rt.button_looks { delete(look.name, rt.persistent_allocator) }
	delete(rt.button_looks)
	delete(rt.button_look_index)
}

// button_look_recipe is the recipe a retained look has in one theme, and whether
// the theme supplied it.
@(private)
button_look_recipe :: proc(rt: ^Runtime, theme: Style_Theme_ID, index: Button_Look_Index) -> (recipe: Button_Recipe, overridden: bool) {
	look := &rt.button_looks[index-1]
	theme_index := u64(u32(theme))
	if theme_index > 0 && theme_index <= u64(len(rt.style_themes)) {
		// By reference: an entry is over a kilobyte.
		for &override in rt.style_themes[theme_index-1].button_looks {
			if override.look == look.id { return override.recipe, true }
		}
	}
	return look.recipe, false
}

// button_recipe_name is what the inspector calls a button's appearance.
button_recipe_name :: proc(rt: ^Runtime, variant: Button_Variant, look: Button_Look_Index) -> string {
	if rt != nil && look > 0 && int(look) <= len(rt.button_looks) { return rt.button_looks[look-1].name }
	return button_variant_name(variant)
}

// node_button_look reports the look a retained button uses. found is false for a
// button with a built-in variant. overridden is true when its theme supplied the
// recipe. The name belongs to the Runtime.
node_button_look :: proc(rt: ^Runtime, id: Node_ID) -> (name: string, overridden: bool, found: bool) {
	if rt == nil { return }
	node, exists := rt.nodes[id]
	if !exists || node == nil || node.kind != .Button || node.button_look == 0 { return }
	_, overridden = button_look_recipe(rt, node.style_environment.theme, node.button_look)
	return rt.button_looks[node.button_look-1].name, overridden, true
}

// style_theme_button_looks_problem is what is wrong with a theme's overrides, or
// "". A theme with a problem is rejected and the one before it stays.
@(private)
style_theme_button_looks_problem :: proc(rt: ^Runtime, theme: Style_Theme) -> string {
	for &override, index in theme.button_looks {
		name := "(not used yet)"
		if rt != nil { if known, found := rt.button_look_index[override.look]; found { name = rt.button_looks[known-1].name } }
		if override.look == 0 { return "a theme overrides a button look that has no valid name" }
		if !override.recipe.defined || !style_button_recipe_is_valid(override.recipe) {
			return trace_format(rt, "a theme's override of button look %q (entry %d) is not a valid recipe", name, index) if rt != nil else "invalid override"
		}
		for &previous in theme.button_looks[:index] {
			if previous.look == override.look {
				return trace_format(rt, "a theme overrides button look %q twice (entry %d)", name, index) if rt != nil else "duplicate override"
			}
		}
	}
	return ""
}
