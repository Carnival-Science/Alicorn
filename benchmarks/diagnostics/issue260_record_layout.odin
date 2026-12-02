// Issue #260 retained-record storage inventory.
// Prints field offsets and inline sizes for the per-description and retained
// records. Dynamic payload capacity is reported separately by allocation
// probes; it is not part of these struct sizes.
package main

import "core:fmt"
import "core:reflect"
import alicorn "alicorn:runtime"

print_record :: proc(name: string, id: typeid, size: int) {
	fmt.printf("record=%s size=%d fields=%d\n", name, size, reflect.struct_field_count(id))
	for index in 0..<reflect.struct_field_count(id) {
		field := reflect.struct_field_at(id, index)
		fmt.printf("field record=%s name=%s offset=%d size=%d\n",
			name, field.name, int(field.offset), int(field.type.size))
	}
}

main :: proc() {
	fmt.println("Alicorn issue #260 record layout")
	print_record("Description", typeid_of(alicorn.Description), size_of(alicorn.Description))
	print_record("Pending_Item", typeid_of(alicorn.Pending_Item), size_of(alicorn.Pending_Item))
	print_record("Node", typeid_of(alicorn.Node), size_of(alicorn.Node))
	fmt.println("layout_note=inline struct sizes exclude dynamic-array payloads and pointed-to objects")
}
