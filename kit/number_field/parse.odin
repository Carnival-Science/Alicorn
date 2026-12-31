package number_field

import "core:math"
import "core:strconv"
import "core:strings"
import "core:unicode/utf8"

// What a person may type: numbers, each with a unit if they like, joined by
// + - * / and brackets. The same text always gives the same value: there are no
// names, no functions, and nothing is taken from the value there was.

MAX_ENTRY_BYTES :: 64
@(private) MAX_DEPTH :: 8

// Unit is a name that may follow a number, and what one of it is worth in the unit
// of the value: {"s", 1000} for a value in milliseconds.
Unit :: struct {
	name:  string,
	scale: f64,
}

Parse_Status :: enum { Ok, Empty, Too_Long, Syntax, Unknown_Unit, Not_Finite }

@(private)
Parser :: struct {
	text:   string,
	at:     int,
	depth:  int,
	units:  []Unit,
	status: Parse_Status,
}

// parse reads an entry. `value` is zero unless the status is Ok.
parse :: proc(text: string, units: []Unit = nil) -> (value: f64, status: Parse_Status) {
	trimmed := strings.trim_space(text)
	if len(trimmed) == 0 { return 0, .Empty }
	if len(trimmed) > MAX_ENTRY_BYTES { return 0, .Too_Long }
	p := Parser{text=trimmed, units=units}
	value = parse_sum(&p)
	skip_space(&p)
	if p.status == .Ok && p.at != len(p.text) { p.status = .Syntax }
	if p.status == .Ok && (math.is_nan(value) || math.is_inf(value)) { p.status = .Not_Finite }
	if p.status != .Ok { return 0, p.status }
	return value, .Ok
}

@(private)
skip_space :: proc(p: ^Parser) {
	for p.at < len(p.text) && (p.text[p.at] == ' ' || p.text[p.at] == '\t') { p.at += 1 }
}

// take_operator reads one of the wanted signs. The typographic minus counts as one.
@(private)
take_operator :: proc(p: ^Parser, wanted: string) -> (operator: u8, found: bool) {
	skip_space(p)
	if p.at >= len(p.text) { return }
	c, size := p.text[p.at], 1
	if strings.has_prefix(p.text[p.at:], "−") { c, size = '-', len("−") }
	if strings.index_byte(wanted, c) < 0 { return }
	p.at += size
	return c, true
}

@(private)
parse_sum :: proc(p: ^Parser) -> f64 {
	value := parse_product(p)
	for p.status == .Ok {
		operator := take_operator(p, "+-") or_break
		right := parse_product(p)
		value = value+right if operator == '+' else value-right
	}
	return value
}

@(private)
parse_product :: proc(p: ^Parser) -> f64 {
	value := parse_signed(p)
	for p.status == .Ok {
		operator := take_operator(p, "*/") or_break
		right := parse_signed(p)
		value = value*right if operator == '*' else value/right
	}
	return value
}

@(private)
parse_signed :: proc(p: ^Parser) -> f64 {
	if p.depth >= MAX_DEPTH { p.status = .Syntax; return 0 }
	p.depth += 1
	defer p.depth -= 1
	if operator, found := take_operator(p, "+-"); found {
		value := parse_signed(p)
		return -value if operator == '-' else value
	}
	if _, found := take_operator(p, "("); found {
		value := parse_sum(p)
		if _, closed := take_operator(p, ")"); !closed && p.status == .Ok { p.status = .Syntax }
		return value
	}
	return parse_number(p)
}

@(private)
parse_number :: proc(p: ^Parser) -> f64 {
	start := p.at
	digits := false
	for p.at < len(p.text) {
		c := p.text[p.at]
		if c != '.' && (c < '0' || c > '9') { break }
		digits |= c != '.'
		p.at += 1
	}
	value, ok := strconv.parse_f64(p.text[start:p.at])
	if !digits || !ok {
		if p.status == .Ok { p.status = .Syntax }
		return 0
	}
	return value*parse_unit(p)
}

@(private)
parse_unit :: proc(p: ^Parser) -> f64 {
	skip_space(p)
	start := p.at
	for p.at < len(p.text) {
		if strings.has_prefix(p.text[p.at:], "−") { break }
		if strings.index_byte(" \t+-*/().0123456789", p.text[p.at]) >= 0 { break }
		_, size := utf8.decode_rune_in_string(p.text[p.at:])
		p.at += size
	}
	name := p.text[start:p.at]
	if len(name) == 0 { return 1 }
	for unit in p.units { if strings.equal_fold(unit.name, name) { return unit.scale } }
	if p.status == .Ok { p.status = .Unknown_Unit }
	return 0
}
