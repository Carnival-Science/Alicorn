package main

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import alicorn "../../runtime"
import theme "../../theme"

main :: proc() {
	args := os.args
	if len(args) == 1 {
		theme_cli_usage(os.stdout)
		return
	}

	status := 0
	switch args[1] {
	case "help", "--help", "-h":
		theme_cli_usage(os.stdout)
	case "check":
		if len(args) != 3 {
			fmt.eprintln("theme check expects exactly one file path")
			theme_cli_usage(os.stderr)
			status = 2
		} else {
			status = theme_cli_run(args[2], "")
		}
	case "explain":
		if len(args) != 4 {
			fmt.eprintln("theme explain expects a file path and token name")
			theme_cli_usage(os.stderr)
			status = 2
		} else {
			status = theme_cli_run(args[2], args[3])
		}
	case "compile":
		if len(args) < 7 {
			fmt.eprintln("theme compile expects a source, --output path, and --symbol name")
			theme_cli_usage(os.stderr)
			status = 2
		} else {
			output_path, symbol := "", ""
			package_name, runtime_import := "main", "alicorn:runtime"
			output_seen, symbol_seen, package_seen, runtime_import_seen := false, false, false, false
			option_error := false
			index := 3
			for index < len(args) {
				option := args[index]
				if index+1 >= len(args) {
					fmt.eprintfln("missing value for {:s}", option)
					option_error = true
					break
				}
				value := args[index+1]
				switch option {
				case "--output":
					if output_seen { fmt.eprintln("--output may only be specified once"); option_error = true; break }
					output_path, output_seen = value, true
				case "--symbol":
					if symbol_seen { fmt.eprintln("--symbol may only be specified once"); option_error = true; break }
					symbol, symbol_seen = value, true
				case "--package":
					if package_seen { fmt.eprintln("--package may only be specified once"); option_error = true; break }
					package_name = value
					package_seen = true
				case "--runtime-import":
					if runtime_import_seen { fmt.eprintln("--runtime-import may only be specified once"); option_error = true; break }
					runtime_import = value
					runtime_import_seen = true
				case:
					fmt.eprintfln("unknown theme compile option: {:s}", option)
					option_error = true
				}
				if option_error { break }
				index += 2
			}
			if !output_seen || !symbol_seen {
				fmt.eprintln("theme compile requires --output and --symbol")
				option_error = true
			}
			if option_error {
				theme_cli_usage(os.stderr)
				status = 2
			} else {
				status = theme_cli_compile(args[2], output_path, symbol, package_name, runtime_import)
			}
		}
	case:
		fmt.eprintfln("unknown theme command: {}", args[1])
		theme_cli_usage(os.stderr)
		status = 2
	}

	if status != 0 {
		os.exit(status)
	}
}

theme_cli_usage :: proc(output: ^os.File) {
	fmt.fprintln(output, "Alicorn theme compiler and source tools")
	fmt.fprintln(output, "")
	fmt.fprintln(output, "Usage:")
	fmt.fprintln(output, "  theme check <file>                 Validate strict theme JSON")
	fmt.fprintln(output, "  theme explain <file> <query>       Explain a token, role.<name>, material.<name>, or recipe.button.<variant>")
	fmt.fprintln(output, "  theme compile <file> --output <file> --symbol <name> [--package <name>] [--runtime-import <path>]")
	fmt.fprintln(output, "  theme help                         Show this help")
	fmt.fprintln(output, "")
	fmt.fprintln(output, "Only schema/contract versions supported by this build are accepted. JSON is Alicorn's sole native v0.2 authoring format.")
	fmt.fprintln(output, "Colors are sRGB and paint as written; explain also prints the hex code.")
	fmt.fprintln(output, "Only extends = alicorn.base is supported; it uses typed built-in defaults and never loads a path.")
	fmt.fprintln(output, "Omitted core roles and recipe fields use typed Alicorn defaults; absent extension roles stay unresolved; flat is the material fallback.")
	fmt.fprintln(output, "compile emits an Odin factory and matching destroy procedure; generated sources default to package main and import alicorn:runtime.")
}

// All file/parser/compiler/adapter allocations are released before returning.
// The process argument storage is owned by core:os and lives for process life.
theme_cli_run :: proc(path, token_name: string) -> int {
	compiled, schema_version, includes_base, compiled_ok := theme_cli_compile_file(path)
	if !compiled_ok { return 1 }
	defer theme.theme_output_destroy(&compiled)

	// Validate that the compiled source can be applied over Alicorn's typed
	// built-in runtime defaults. The adapter performs no file lookup.
	runtime_theme, adapter_ok := theme.theme_runtime_style_theme(compiled)
	if !adapter_ok {
		fmt.eprintfln("{:s}: error: compiled theme cannot be represented by the current Alicorn runtime style contract", path)
		return 1
	}
	defer theme.theme_runtime_style_theme_destroy(&runtime_theme)
	material_definitions, materials_adapted := theme.theme_runtime_style_materials(compiled)
	if !materials_adapted {
		fmt.eprintfln("{:s}: error: compiled materials cannot be represented by the current Alicorn runtime style contract", path)
		return 1
	}
	defer theme.theme_runtime_style_materials_destroy(&material_definitions)

	if token_name == "" {
		fmt.printfln("valid theme: {}", path)
		fmt.printfln("schema {}, contract {}.{}; {} color tokens, {} length tokens, {} materials, {} button recipes",
			schema_version, compiled.theme.contract.major, compiled.theme.contract.minor,
			len(compiled.theme.colors), len(compiled.theme.lengths),
			len(compiled.theme.materials), len(compiled.theme.button_recipes))
		if includes_base {
			fmt.println("base: alicorn.base (typed built-in layer; no filesystem lookup)")
		}
		fmt.printfln("core roles: {} source bindings; unbound roles use DEFAULT_STYLE_THEME", len(compiled.debug.core_roles))
		fmt.printfln("button recipes: {} sparse overrides; omitted fields resolve from DEFAULT_STYLE_THEME.button_recipes", len(compiled.debug.button_recipes))
		fmt.printfln("extensions: {} explicit roles; undeclared roles remain unresolved", len(compiled.debug.extension_roles))
		fmt.printfln("materials: {} named definitions; flat surfaces use STYLE_MATERIAL_FLAT", len(compiled.debug.materials))
		return 0
	}

	return theme_cli_explain(compiled, runtime_theme, path, token_name)
}

theme_cli_compile_file :: proc(path: string) -> (output: theme.Theme_Compile_Output, schema_version: u32, includes_base, ok: bool) {
	data, read_error := os.read_entire_file(path, context.allocator)
	if read_error != nil {
		fmt.eprintln("could not read theme file:", path, "error:", read_error)
		return {}, 0, false, false
	}
	defer delete(data)

	parsed := theme.theme_json_parse(string(data), path)
	defer theme.theme_json_output_destroy(&parsed)
	for diagnostic in parsed.diagnostics {
		if diagnostic.field != "" {
			fmt.eprintfln("{:s}:{:d}:{:d}: error: {:s} (field: {:s})", diagnostic.span.path,
				diagnostic.span.line, diagnostic.span.column, diagnostic.message, diagnostic.field)
		} else {
			fmt.eprintfln("{:s}:{:d}:{:d}: error: {:s}", diagnostic.span.path,
				diagnostic.span.line, diagnostic.span.column, diagnostic.message)
		}
	}
	if !parsed.ok { return {}, 0, false, false }

	if parsed.extends != "" && parsed.extends != "alicorn.base" {
		span := parsed.source.metadata.span
		fmt.eprintfln("{:s}:{:d}:{:d}: error: unsupported extends '{:s}'; only the built-in 'alicorn.base' source is supported (arbitrary paths are never loaded)",
			span.path, span.line, span.column, parsed.extends)
		return {}, 0, false, false
	}

	compiled, source_layers_ok := theme_cli_compile_source(parsed.source, parsed.extends == "alicorn.base")
	if !source_layers_ok {
		span := parsed.source.metadata.span
		fmt.eprintfln("{:s}:{:d}:{:d}: error: Alicorn's built-in base source could not be constructed",
			span.path, span.line, span.column)
		return {}, 0, false, false
	}
	for diagnostic in compiled.diagnostics {
		severity := "error"
		if diagnostic.severity == .Warning { severity = "warning" }
		fmt.eprintf("{:s}:{:d}:{:d}: {:s}: {:s}", diagnostic.path, diagnostic.span.line,
			diagnostic.span.column, severity, theme_cli_compile_diagnostic_message(diagnostic))
		if diagnostic.replacement != "" { fmt.eprintf(" (replacement: {:s})", diagnostic.replacement) }
		if len(diagnostic.symbol_path) > 0 {
			fmt.eprint(" [")
			for symbol, index in diagnostic.symbol_path {
				if index > 0 { fmt.eprint(" -> ") }
				fmt.eprint(symbol)
			}
			fmt.eprint("]")
		}
		fmt.eprintln("")
	}
	if !compiled.ok {
		theme.theme_output_destroy(&compiled)
		return {}, 0, false, false
	}
	return compiled, parsed.schema_version, parsed.extends == "alicorn.base", true
}

theme_cli_compile :: proc(input_path, output_path, symbol, package_name, runtime_import: string) -> int {
	if !theme_cli_codegen_identifier_is_valid(symbol) {
		fmt.eprintln("invalid Odin symbol name:", symbol)
		return 2
	}
	if !theme_cli_codegen_identifier_is_valid(package_name) {
		fmt.eprintln("invalid Odin package name:", package_name)
		return 2
	}
	if !theme_cli_codegen_import_is_valid(runtime_import) {
		fmt.eprintln("invalid Odin runtime import path:", runtime_import)
		return 2
	}

	input_absolute, input_path_error := os.get_absolute_path(input_path, context.allocator)
	if input_path_error != nil {
		fmt.eprintln("could not resolve theme source path:", input_path, "error:", input_path_error)
		return 1
	}
	defer delete(input_absolute)
	output_directory, output_name := filepath.split(output_path)
	if output_directory == "" { output_directory = "." }
	output_directory_absolute, output_directory_error := filepath.abs(output_directory, context.allocator)
	if output_directory_error != nil {
		fmt.eprintln("could not resolve output directory:", output_directory, "error:", output_directory_error)
		return 1
	}
	defer delete(output_directory_absolute)
	output_absolute, output_join_error := filepath.join({output_directory_absolute, output_name}, context.allocator)
	if output_join_error != nil {
		fmt.eprintln("could not resolve output path:", output_path, "error:", output_join_error)
		return 1
	}
	defer delete(output_absolute)
	if strings.equal_fold(input_absolute, output_absolute) {
		fmt.eprintln("theme source and generated output must be different files")
		return 2
	}
	input_info, input_stat_error := os.stat(input_path, context.allocator)
	if input_stat_error == nil { defer os.file_info_delete(input_info, context.allocator) }
	output_info, output_stat_error := os.stat(output_path, context.allocator)
	if output_stat_error == nil {
		defer os.file_info_delete(output_info, context.allocator)
		if input_stat_error == nil && os.same_file(input_info, output_info) {
			fmt.eprintln("theme source and generated output must be different files")
			return 2
		}
	}

	compiled, _, _, compiled_ok := theme_cli_compile_file(input_path)
	if !compiled_ok { return 1 }
	defer theme.theme_output_destroy(&compiled)
	runtime_theme, adapted := theme.theme_runtime_style_theme(compiled)
	if !adapted {
		fmt.eprintln("compiled theme cannot be represented by the current Alicorn runtime style contract")
		return 1
	}
	defer theme.theme_runtime_style_theme_destroy(&runtime_theme)
	material_definitions, materials_adapted := theme.theme_runtime_style_materials(compiled)
	if !materials_adapted {
		fmt.eprintln("compiled material definitions could not be adapted to the Alicorn runtime")
		return 1
	}
	defer theme.theme_runtime_style_materials_destroy(&material_definitions)

	generated, generated_ok := theme_cli_codegen_odin(runtime_theme, material_definitions, symbol, package_name, runtime_import)
	if !generated_ok {
		fmt.eprintln("could not generate valid Odin theme source")
		return 1
	}
	defer delete(generated)
	if write_error := os.write_entire_file_from_string(output_path, generated); write_error != nil {
		fmt.eprintln("could not write generated theme source:", output_path, "error:", write_error)
		return 1
	}
	fmt.printfln("compiled theme source {} -> {} ({})", input_path, output_path, symbol)
	return 0
}

theme_cli_compile_source :: proc(source: theme.Theme_Source_Model, include_base: bool) -> (theme.Theme_Compile_Output, bool) {
	if include_base {
		base := theme.theme_builtin_base_source_create()
		defer theme.theme_builtin_base_source_destroy(&base)
		if len(base.tokens) == 0 || len(base.core_roles) == 0 {
			return {}, false
		}
		return theme.theme_compile({base.model, source}, support=theme.THEME_COMPILER_SUPPORT), true
	}
	return theme.theme_compile({source}, support=theme.THEME_COMPILER_SUPPORT), true
}

theme_cli_explain :: proc(output: theme.Theme_Compile_Output, runtime_theme: alicorn.Style_Theme, input_path, token_name: string) -> int {
	if len(token_name) > len("role.") && token_name[:len("role.")] == "role." {
		return theme_cli_explain_core_role(output, runtime_theme, input_path, token_name[len("role."):])
	}
	if len(token_name) > len("material.") && token_name[:len("material.")] == "material." {
		return theme_cli_explain_material(output, input_path, token_name[len("material."):])
	}
	if len(token_name) > len("recipe.button.") && token_name[:len("recipe.button.")] == "recipe.button." {
		return theme_cli_explain_button_recipe(output, input_path, token_name[len("recipe.button."):])
	}
	provenance_index := -1
	for token, index in output.debug.tokens {
		if token.name == token_name {
			provenance_index = index
			break
		}
	}
	if provenance_index < 0 {
		fmt.eprintfln("{:s}: error: token not found: {:s}", input_path, token_name)
		return 1
	}

	token := output.debug.tokens[provenance_index]
	kind_name := "color"
	if token.kind == .Length { kind_name = "length" }
	fmt.printfln("token: {}", token.name)
	fmt.printfln("kind: {}", kind_name)
	if token.kind == .Color {
		id := int(token.id)
		if id <= 0 || id > len(output.theme.colors) {
			fmt.eprintfln("{:s}: error: compiler returned an invalid color token id for {:s}", input_path, token_name)
			return 1
		}
		color := output.theme.colors[id-1]
		theme_cli_print_color(alicorn.Color{color.r, color.g, color.b, color.a})
	} else {
		id := int(token.id)
		if id <= 0 || id > len(output.theme.lengths) {
			fmt.eprintfln("{:s}: error: compiler returned an invalid length token id for {:s}", input_path, token_name)
			return 1
		}
		fmt.printfln("value: {:.7g} logical units", f32(output.theme.lengths[id-1]))
	}
	fmt.println("provenance:")

	current := token
	for hop in 0..<len(output.debug.tokens) {
		fmt.printfln("  {:s} defined at {:s}:{:d}:{:d}", current.name, current.span.path,
			current.span.line, current.span.column)
		if current.alias_target == "" {
			break
		}
		fmt.printfln("    aliases to {}", current.alias_target)
		next_index := -1
		for candidate, index in output.debug.tokens {
			if candidate.name == current.alias_target {
				next_index = index
				break
			}
		}
		if next_index < 0 {
			fmt.eprintfln("{:s}: error: compiler returned missing alias provenance for {:s}", input_path, current.alias_target)
			return 1
		}
		current = output.debug.tokens[next_index]
	}
	return 0
}

theme_cli_print_color :: proc(color: alicorn.Color) {
	rgba := alicorn.color_to_rgba8(color)
	fmt.printfln("value: srgb({:.7g}, {:.7g}, {:.7g}, alpha={:.7g}) #{:02X}{:02X}{:02X}",
		color.r, color.g, color.b, color.a, rgba.r, rgba.g, rgba.b)
}

theme_cli_explain_core_role :: proc(output: theme.Theme_Compile_Output, runtime_theme: alicorn.Style_Theme, input_path, name: string) -> int {
	role, runtime_role, known := theme_cli_core_role(name)
	if !known {
		fmt.eprintfln("{:s}: error: unknown core color role: {:s}", input_path, name)
		return 1
	}
	value := runtime_theme.colors[int(runtime_role)]
	fmt.printfln("role: {:s}", name)
	theme_cli_print_color(value)
	binding_index := -1
	for binding, index in output.debug.core_roles {
		if binding.role == role { binding_index = index; break }
	}
	if binding_index < 0 {
		fmt.println("origin: Alicorn DEFAULT_STYLE_THEME fallback (no source binding)")
		return 0
	}
	binding := output.debug.core_roles[binding_index]
	fmt.printfln("binding: {:s} at {:s}:{:d}:{:d}", binding.token, binding.span.path, binding.span.line, binding.span.column)
	provenance_index := -1
	for token, index in output.debug.tokens {
		if token.name == binding.token { provenance_index = index; break }
	}
	if provenance_index < 0 {
		fmt.eprintfln("{:s}: error: compiler returned missing token provenance for role {:s}", input_path, name)
		return 1
	}
	token := output.debug.tokens[provenance_index]
	for hop in 0..<len(output.debug.tokens) {
		fmt.printfln("value source: {:s} at {:s}:{:d}:{:d}", token.name, token.span.path, token.span.line, token.span.column)
		if token.alias_target == "" { break }
		next_index := -1
		for candidate, index in output.debug.tokens {
			if candidate.name == token.alias_target { next_index = index; break }
		}
		if next_index < 0 {
			fmt.eprintfln("{:s}: error: compiler returned missing alias provenance for {:s}", input_path, token.alias_target)
			return 1
		}
		token = output.debug.tokens[next_index]
	}
	return 0
}

theme_cli_core_role :: proc(name: string) -> (theme.Core_Color_Role, alicorn.Style_Color_Role, bool) {
	switch name {
	case "window_background": return .Window_Background, .Window_Background, true
	case "surface": return .Surface, .Surface, true
	case "subtle_surface": return .Subtle_Surface, .Subtle_Surface, true
	case "editor_background": return .Editor_Background, .Editor_Background, true
	case "text": return .Text, .Text, true
	case "muted_text": return .Muted_Text, .Muted_Text, true
	case "accent": return .Accent, .Accent, true
	case "accent_hover": return .Accent_Hover, .Accent_Hover, true
	case "accent_pressed": return .Accent_Pressed, .Accent_Pressed, true
	case "accent_text": return .Accent_Text, .Accent_Text, true
	case "selection": return .Selection, .Selection, true
	case "focus": return .Focus, .Focus, true
	case "semantic_focus": return .Semantic_Focus, .Semantic_Focus, true
	case "border": return .Border, .Border, true
	case "danger": return .Danger, .Danger, true
	case "success": return .Success, .Success, true
	case "scrollbar_track": return .Scrollbar_Track, .Scrollbar_Track, true
	case "scrollbar_thumb": return .Scrollbar_Thumb, .Scrollbar_Thumb, true
	}
	return .Window_Background, .Window_Background, false
}

theme_cli_explain_material :: proc(output: theme.Theme_Compile_Output, input_path, name: string) -> int {
	index := -1
	for material, candidate_index in output.debug.materials {
		if material.name == name { index = candidate_index; break }
	}
	if index < 0 || index >= len(output.theme.materials) {
		if name == "flat" {
			material := alicorn.STYLE_MATERIAL_FLAT
			fmt.println("material: flat")
			fmt.println("kind: flat")
			fmt.println("origin: Alicorn STYLE_MATERIAL_FLAT (runtime MATERIAL_FLAT)")
			fmt.printfln("bevel_width: {:.7g}", material.bevel_width)
			fmt.printfln("bevel_strength: {:.7g}", material.bevel_strength)
			fmt.printfln("inner_shadow_strength: {:.7g}", material.inner_shadow_strength)
			fmt.printfln("outer_shadow_strength: {:.7g}", material.outer_shadow_strength)
			fmt.printfln("outer_shadow_radius: {:.7g}", material.outer_shadow_radius)
			return 0
		}
		fmt.eprintfln("{:s}: error: material not found: {:s}; undeclared named materials are not synthesized (flat is the runtime fallback)", input_path, name)
		return 1
	}
	value := output.theme.materials[index]
	kind := "flat"
	if value.kind == .Analytic_Relief { kind = "analytic_relief" }
	span := output.debug.materials[index].span
	fmt.printfln("material: {:s}", name)
	fmt.printfln("kind: {:s}", kind)
	fmt.printfln("bevel_width: {:.7g}", value.bevel_width)
	fmt.printfln("bevel_strength: {:.7g}", value.bevel_strength)
	fmt.printfln("inner_shadow_strength: {:.7g}", value.inner_shadow_strength)
	fmt.printfln("outer_shadow_strength: {:.7g}", value.outer_shadow_strength)
	fmt.printfln("outer_shadow_radius: {:.7g}", value.outer_shadow_radius)
	fmt.printfln("defined at: {:s}:{:d}:{:d}", span.path, span.line, span.column)
	return 0
}

theme_cli_explain_button_recipe :: proc(output: theme.Theme_Compile_Output, input_path, variant_name: string) -> int {
	variant, variant_valid := theme_cli_button_variant(variant_name)
	if !variant_valid {
		fmt.eprintfln("{:s}: error: unknown button recipe variant: {:s}", input_path, variant_name)
		return 1
	}
	index := -1
	for recipe, candidate_index in output.debug.button_recipes {
		if recipe.variant == variant { index = candidate_index; break }
	}
	fmt.printfln("recipe: button.{:s}", variant_name)
	if index < 0 || index >= len(output.theme.button_recipes) {
		fmt.println("origin: Alicorn DEFAULT_STYLE_THEME.button_recipes")
		return 0
	}
	override := output.theme.button_recipes[index]
	span := output.debug.button_recipes[index].span
	fmt.printfln("defined at: {:s}:{:d}:{:d}", span.path, span.line, span.column)
	fmt.println("authored overrides:")
	if override.has_surface_role { fmt.printfln("  surface_role: {}", override.surface_role) }
	if override.has_text_role { fmt.printfln("  text_role: {}", override.text_role) }
	if override.has_surface_visible { fmt.printfln("  surface_visible: {}", override.surface_visible) }
	if override.has_selected_indicator {
		indicator := "none"
		if override.selected_indicator { indicator = "underline" }
		fmt.printfln("  selected_indicator: {:s}", indicator)
	}
	if override.has_selected_indicator_role { fmt.printfln("  selected_indicator_role: {}", override.selected_indicator_role) }
	if override.has_focus_indicator_keyboard {
		mode := "always"
		if override.focus_indicator_keyboard_only { mode = "keyboard_only" }
		fmt.printfln("  focus_indicator_mode: {:s}", mode)
	}
	if override.has_focus_role { fmt.printfln("  focus_role: {}", override.focus_role) }
	if override.has_semantic_active_role { fmt.printfln("  semantic_active_role: {}", override.semantic_active_role) }
	for state in theme.Theme_Button_State {
		if state == .Count { continue }
		transform := override.states[int(state)]
		state_name := theme_cli_button_state_name(state)
		if transform.has_surface_role { fmt.printfln("  {:s}.surface_role: {}", state_name, transform.surface_role) }
		if transform.has_surface_mix { fmt.printfln("  {:s}.surface_mix: {:.7g}", state_name, transform.surface_mix) }
		if transform.has_text_role { fmt.printfln("  {:s}.text_role: {}", state_name, transform.text_role) }
		if transform.has_text_mix { fmt.printfln("  {:s}.text_mix: {:.7g}", state_name, transform.text_mix) }
	}
	fmt.println("unspecified values resolve from Alicorn DEFAULT_STYLE_THEME.button_recipes")
	return 0
}

theme_cli_button_variant :: proc(name: string) -> (theme.Theme_Button_Variant, bool) {
	switch name {
	case "default": return .Default, true
	case "primary": return .Primary, true
	case "toolbar": return .Toolbar, true
	case "quiet": return .Quiet, true
	case "tab": return .Tab, true
	case "danger": return .Danger, true
	}
	return .Default, false
}

theme_cli_button_state_name :: proc(state: theme.Theme_Button_State) -> string {
	switch state {
	case .Selected: return "selected"
	case .Hovered: return "hovered"
	case .Pressed: return "pressed"
	case .Disabled: return "disabled"
	case .Count:
	}
	return "unknown"
}

theme_cli_compile_diagnostic_message :: proc(diagnostic: theme.Theme_Diagnostic) -> string {
	switch diagnostic.code {
	case .Duplicate_Token: return "duplicate token definition"
	case .Token_Type_Changed: return "an overlay cannot change a token's type"
	case .Invalid_Token_Name: return "invalid or empty token name"
	case .Invalid_Token_Kind: return "unsupported token kind"
	case .Unsupported_Schema_Version: return "unsupported theme schema version"
	case .Unsupported_Contract_Version: return "unsupported Alicorn style contract version"
	case .Unknown_Alias: return "alias refers to an unknown token"
	case .Alias_Type_Mismatch: return "alias target has a different token kind"
	case .Alias_Cycle: return "token alias cycle"
	case .Invalid_Color: return "color is outside the supported channel range"
	case .Invalid_Length: return "length is outside the supported logical-unit range"
	case .Token_Value_Type_Mismatch: return "literal value does not match the declared token kind"
	case .Invalid_Core_Role: return "invalid core semantic role"
	case .Duplicate_Core_Role: return "core semantic role is declared more than once in one layer"
	case .Core_Role_Token_Not_Found: return "core role refers to an unknown token"
	case .Core_Role_Token_Type_Mismatch: return "core color role must reference a color token"
	case .Invalid_Extension_Role_Namespace: return "extension roles must use app.* or vendor.* namespace"
	case .Duplicate_Extension_Role: return "extension role is declared more than once in one layer"
	case .Extension_Role_Type_Changed: return "an overlay cannot change an extension role's type"
	case .Extension_Role_Hash_Collision: return "extension role ID collides with another role"
	case .Extension_Role_Token_Not_Found: return "extension role refers to an unknown token"
	case .Extension_Role_Token_Type_Mismatch: return "extension role and token kinds differ"
	case .Invalid_Material_Name: return "material name must use app.* or vendor.* namespace"
	case .Duplicate_Material: return "material is defined more than once in one layer"
	case .Material_Kind_Changed: return "an overlay cannot change a material's kind"
	case .Invalid_Material: return "material parameters are outside supported ranges"
	case .Invalid_Button_Recipe: return "button recipe contains an unsupported or invalid value"
	case .Duplicate_Button_Recipe: return "button recipe variant is defined more than once in one layer"
	case .Deprecated_Theme_Feature: return "deprecated theme feature"
	}
	return "theme compilation failed"
}
