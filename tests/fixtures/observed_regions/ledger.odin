// Issues #191 and #192: a deliberately tiny, userland dependency ledger.
//
// This package is a research fixture. It adds NO runtime API: the ledger sits
// beside `alicorn:runtime`, owns the revisions of the regions it wraps, and
// turns an application mutation into `invalidate_region` / `invalidate_root`
// calls that the application would otherwise write by hand. Two authoring
// surfaces share the one ledger so they can be compared on the same engine:
//
//   typed change receipts - `declare(l, id)` while describing a region and
//                           `publish(l, id)` after an app-owned mutation. The
//                           application keeps its values; the ledger stores
//                           only (value id -> region) edges.
//   observed values       - `Observed(T)` with `get` / `set`. `get` is
//                           `declare` plus the read, and `set` is an equality
//                           filter plus `publish`.
//
// The ledger is not a state store, signal graph, effect system or retained
// component. Every rule below is a hard-case answer from issue #191.
//
//   unknown reads stay unknown  A plain field read is invisible. Nothing here
//                               intercepts memory; the fresh-runtime oracle in
//                               observed_regions_test.odin is the only thing
//                               that can find a missed `get`.
//   dynamic dependencies        A region's reads are collected in a pending
//                               list and committed atomically at region end;
//                               edges that were not re-read are removed.
//   structure                   A read outside any region subscribes the
//                               implicit root, so a change invalidates the root
//                               description. It never subscribes to nothing.
//   nested regions              A child is not visited while its parent is
//                               reused, so invalidating a child also clears the
//                               ancestor chain at its current revision.
//   retirement                  A region not re-described by the pass that owns
//                               it is retired, with its edges and its children.
//   writes during description   Values apply immediately; invalidation is
//                               deferred until `ledger_end_root` so a pass never
//                               mutates the set it is walking. A bounded
//                               stabilization counter rejects a writer that
//                               does not converge.
//   threads and windows         `publish` is UI-thread only; a foreign thread is
//                               counted and rejected, never queued. One value can
//                               notify several ledgers (one per runtime/window),
//                               each with independent region revisions.
package observed_regions

import "base:runtime"
import "core:slice"
import "core:sync"
import alicorn "alicorn:runtime"

// Value ids are (domain << 48) | key. Domain 0xFFFF is reserved for Observed
// values; receipt domains and keys belong to the application.
Value_ID :: distinct u64

OBSERVED_DOMAIN :: u64(0xFFFF)

value_id :: proc(domain: u16, key: u64) -> Value_ID {
	return Value_ID((u64(domain) << 48) | (key & 0x0000_FFFF_FFFF_FFFF))
}

// The default number of consecutive flushes that may request more work before
// the ledger stops honoring them. The host's own stabilization cap is separate.
STABILIZATION_LIMIT :: 4

Region :: struct {
	key:              string, // cloned: the caller's key string need not outlive the region
	revision:         u64,
	parent:           ^Region,
	stamp:            u64,    // pass in which this region was last visited
	mark:             u64,    // publish batch that already invalidated it
	deps:             [dynamic]Value_ID,
	pending_deps:     [dynamic]Value_ID,
	children:         [dynamic]^Region,
	pending_children: [dynamic]^Region,
}

Counters :: struct {
	reads:                   u64,
	subscribes:              u64,
	unsubscribes:            u64,
	region_invalidations:    u64,
	ancestor_invalidations:  u64,
	root_invalidations:      u64,
	equal_writes_filtered:   u64,
	publishes:               u64,
	deferred_publishes:      u64,
	rejected_foreign_thread: u64,
	rejected_unstable:       u64,
	regions_retired:         u64,
	regions_created:         u64,
}

Ledger :: struct {
	allocator:    runtime.Allocator, // every ledger allocation, so its memory can be measured alone
	rt:           ^alicorn.Runtime,
	regions:      map[string]^Region,
	subs:         map[Value_ID][dynamic]^Region,
	root:         Region,
	stack:        [dynamic]^Region,
	deferred:     [dynamic]Value_ID,
	owner_thread: int,
	pass:         u64,
	batch:        u64,
	stable_run:   int, // consecutive flushes that requested more work
	counters:     Counters,
}

ledger_init :: proc(l: ^Ledger, rt: ^alicorn.Runtime, allocator := context.allocator) {
	l^ = Ledger{rt = rt, owner_thread = sync.current_thread_id(), allocator = allocator}
	l.root.key = "<root>"
}

ledger_destroy :: proc(l: ^Ledger) {
	context.allocator = l.allocator
	for _, region in l.regions { region_free(region) }
	delete(l.regions)
	for _, list in l.subs { delete(list) }
	delete(l.subs)
	delete(l.root.deps)
	delete(l.root.pending_deps)
	delete(l.root.children)
	delete(l.root.pending_children)
	delete(l.stack)
	delete(l.deferred)
	l^ = {}
}

@(private)
region_free :: proc(region: ^Region) {
	delete(region.key)
	delete(region.deps)
	delete(region.pending_deps)
	delete(region.children)
	delete(region.pending_children)
	free(region)
}

// ---------------------------------------------------------------------------
// Reads.
// ---------------------------------------------------------------------------

// declare records that the region being described consumed `id`. Outside any
// description it is a no-op: a read that is not part of a UI description cannot
// own a UI dependency. Inside the root pass (outside every region) it
// subscribes the root.
declare :: proc(l: ^Ledger, id: Value_ID) {
	context.allocator = l.allocator
	l.counters.reads += 1
	if len(l.stack) == 0 { return }
	top := l.stack[len(l.stack)-1]
	// Repeated reads are common; collapse the cheap case here and leave full
	// de-duplication to commit, which sorts once. A linear scan per read is
	// quadratic for a root that reads one value per row.
	if n := len(top.pending_deps); n > 0 && top.pending_deps[n-1] == id { return }
	append(&top.pending_deps, id)
}

// ---------------------------------------------------------------------------
// Description frame.
// ---------------------------------------------------------------------------

ledger_begin_root :: proc(l: ^Ledger) {
	context.allocator = l.allocator
	l.pass += 1
	clear(&l.root.pending_deps)
	clear(&l.root.pending_children)
	clear(&l.stack)
	append(&l.stack, &l.root)
}

// ledger_end_root commits the root pass, retires regions the root no longer
// describes, then flushes writes deferred during the pass. It returns whether
// the flush requested another description; the caller should run its normal
// bounded settle loop, which `ledger_end_root` also enforces with
// STABILIZATION_LIMIT.
ledger_end_root :: proc(l: ^Ledger) -> (wants_pass: bool) {
	context.allocator = l.allocator
	if len(l.stack) > 0 { pop(&l.stack) }
	commit(l, &l.root)
	pending := l.deferred
	l.deferred = {}
	defer delete(pending)
	for id in pending {
		if notify(l, id) { wants_pass = true }
	}
	if wants_pass {
		l.stable_run += 1
	} else {
		l.stable_run = 0
	}
	return
}

Region_Scope :: struct {
	id:     alicorn.Node_ID,
	reused: bool,
	region: ^Region,
}

// region_begin wraps `alicorn.region_begin`. The ledger, not the application,
// owns the region revision.
region_begin :: proc(l: ^Ledger, ui: ^alicorn.UI, key: string, style := alicorn.DEFAULT_STYLE) -> Region_Scope {
	context.allocator = l.allocator
	region, found := l.regions[key]
	if !found {
		region = new(Region)
		region.key = clone_string(key)
		region.revision = 1
		l.regions[region.key] = region
		l.counters.regions_created += 1
	}
	parent := l.stack[len(l.stack)-1] if len(l.stack) > 0 else &l.root
	region.parent = parent
	if region.stamp != l.pass {
		region.stamp = l.pass
		append(&parent.pending_children, region)
	}
	id, reused := alicorn.region_begin(ui, region.key, region.revision, style = style)
	if id == 0 { return Region_Scope{} }
	if !reused {
		clear(&region.pending_deps)
		clear(&region.pending_children)
		append(&l.stack, region)
	}
	return Region_Scope{id = id, reused = reused, region = region}
}

region_end :: proc(l: ^Ledger, ui: ^alicorn.UI, scope: Region_Scope) {
	context.allocator = l.allocator
	if scope.id == 0 { return }
	if !scope.reused {
		pop(&l.stack)
		commit(l, scope.region)
	}
	alicorn.region_end(ui, scope.id, scope.reused, 0)
}

@(private)
clone_string :: proc(value: string) -> string {
	bytes := make([]byte, len(value))
	copy(bytes, value)
	return string(bytes)
}

// commit replaces `region`'s edges and children with what its description just
// produced. Edges and children that were not produced again are removed.
@(private)
commit :: proc(l: ^Ledger, region: ^Region) {
	// Both lists are kept sorted and unique so the edge diff is one merge.
	slice.sort(region.pending_deps[:])
	unique := slice.unique(region.pending_deps[:])
	resize(&region.pending_deps, len(unique))
	old, new := region.deps[:], region.pending_deps[:]
	i, j := 0, 0
	for i < len(old) || j < len(new) {
		switch {
		case j >= len(new) || (i < len(old) && old[i] < new[j]):
			unsubscribe(l, old[i], region)
			i += 1
		case i >= len(old) || new[j] < old[i]:
			subscribe(l, new[j], region)
			j += 1
		case:
			i += 1
			j += 1
		}
	}
	clear(&region.deps)
	for id in region.pending_deps { append(&region.deps, id) }
	for child in region.children {
		if child.stamp != l.pass { retire(l, child) }
	}
	clear(&region.children)
	for child in region.pending_children { append(&region.children, child) }
}

@(private)
contains_value :: proc(list: []Value_ID, id: Value_ID) -> bool {
	for existing in list {
		if existing == id { return true }
	}
	return false
}

@(private)
subscribe :: proc(l: ^Ledger, id: Value_ID, region: ^Region) {
	list := l.subs[id]
	append(&list, region)
	l.subs[id] = list
	l.counters.subscribes += 1
}

@(private)
unsubscribe :: proc(l: ^Ledger, id: Value_ID, region: ^Region) {
	list, found := l.subs[id]
	if !found { return }
	for candidate, index in list {
		if candidate == region {
			unordered_remove(&list, index)
			break
		}
	}
	if len(list) == 0 {
		delete(list)
		delete_key(&l.subs, id)
	} else {
		l.subs[id] = list
	}
	l.counters.unsubscribes += 1
}

@(private)
retire :: proc(l: ^Ledger, region: ^Region) {
	for dep in region.deps { unsubscribe(l, dep, region) }
	// A child that this pass already visited moved under another parent.
	for child in region.children {
		if child.stamp != l.pass { retire(l, child) }
	}
	delete_key(&l.regions, region.key)
	l.counters.regions_retired += 1
	region_free(region)
}

// ---------------------------------------------------------------------------
// Writes.
// ---------------------------------------------------------------------------

// publish says that the application changed whatever `id` names. During a
// description the notification is deferred to ledger_end_root. Returns whether
// any subscriber (or the root) was invalidated; a deferred publish returns
// false because it has not been delivered yet.
publish :: proc(l: ^Ledger, id: Value_ID) -> bool {
	context.allocator = l.allocator
	if sync.current_thread_id() != l.owner_thread {
		l.counters.rejected_foreign_thread += 1
		return false
	}
	l.counters.publishes += 1
	if len(l.stack) > 0 {
		if !contains_value(l.deferred[:], id) { append(&l.deferred, id) }
		l.counters.deferred_publishes += 1
		return false
	}
	return notify(l, id)
}

@(private)
notify :: proc(l: ^Ledger, id: Value_ID) -> (requested: bool) {
	if l.stable_run >= STABILIZATION_LIMIT {
		l.counters.rejected_unstable += 1
		return false
	}
	subscribers, found := l.subs[id]
	if !found { return false }
	l.batch += 1
	for region in subscribers {
		if region == &l.root {
			alicorn.invalidate_root(l.rt, "observed value read by the root description changed")
			l.counters.root_invalidations += 1
			requested = true
			continue
		}
		if region.mark == l.batch { continue }
		region.mark = l.batch
		region.revision += 1
		alicorn.invalidate_region(l.rt, region.key, region.revision, "observed value changed")
		l.counters.region_invalidations += 1
		requested = true
		// A child is not visited while its parent is reused: clear every
		// described ancestor at its current revision.
		for ancestor := region.parent; ancestor != nil && ancestor != &l.root; ancestor = ancestor.parent {
			if ancestor.mark == l.batch { break }
			ancestor.mark = l.batch
			alicorn.invalidate_region(l.rt, ancestor.key, ancestor.revision, "descendant region changed")
			l.counters.ancestor_invalidations += 1
		}
	}
	return
}

// publish_all delivers one change to every ledger (one per runtime or window).
publish_all :: proc(ledgers: []^Ledger, id: Value_ID) -> (requested: bool) {
	for l in ledgers {
		if publish(l, id) { requested = true }
	}
	return
}

// ---------------------------------------------------------------------------
// Observed values.
// ---------------------------------------------------------------------------

@(private)
next_observed_key: u64

// Observed(T) keeps the application's value inline. Odin has no private struct
// fields, so `value` stays readable: a direct read is the one hole the ledger
// cannot close, and is what the fresh-runtime oracle exists to catch.
Observed :: struct($T: typeid) {
	id:    Value_ID,
	value: T,
}

observed_make :: proc(value: $T) -> Observed(T) {
	key := sync.atomic_add(&next_observed_key, 1)
	return Observed(T){id = value_id(u16(OBSERVED_DOMAIN), key), value = value}
}

get :: proc(l: ^Ledger, observed: ^Observed($T)) -> T {
	declare(l, observed.id)
	return observed.value
}

// set filters equal writes (zero scheduled work) and returns whether the value
// changed. `ledgers` are the runtimes or windows that may have read it.
set :: proc(observed: ^Observed($T), value: T, ledgers: ..^Ledger) -> (changed: bool) {
	if observed.value == value {
		for l in ledgers { l.counters.equal_writes_filtered += 1 }
		return false
	}
	observed.value = value
	_ = publish_all(ledgers, observed.id)
	return true
}

// ---------------------------------------------------------------------------
// Keyed selection receipts (issue #192).
// ---------------------------------------------------------------------------

SELECTION_DOMAIN :: u16(1)

// A selection's change is a receipt of two keys. A row region declares its own
// key; changing the selection publishes the old and the new key, so only their
// regions are invalidated. The application still owns `selected`.
Selection :: struct {
	selected: i64, // -1 means no selection
}

selection_is :: proc(l: ^Ledger, selection: ^Selection, key: i64) -> bool {
	declare(l, value_id(SELECTION_DOMAIN, u64(key)))
	return selection.selected == key
}

selection_set :: proc(selection: ^Selection, key: i64, ledgers: ..^Ledger) -> bool {
	if selection.selected == key { return false }
	old := selection.selected
	selection.selected = key
	if old >= 0 { _ = publish_all(ledgers, value_id(SELECTION_DOMAIN, u64(old))) }
	if key >= 0 { _ = publish_all(ledgers, value_id(SELECTION_DOMAIN, u64(key))) }
	return true
}

// ---------------------------------------------------------------------------
// Inspection.
// ---------------------------------------------------------------------------

Ledger_Size :: struct {
	regions:       int,
	subscriptions: int,
	edge_values:   int,
	root_edges:    int,
}

ledger_size :: proc(l: ^Ledger) -> Ledger_Size {
	size := Ledger_Size{regions = len(l.regions), edge_values = len(l.subs)}
	for _, list in l.subs {
		size.subscriptions += len(list)
		for region in list {
			if region == &l.root { size.root_edges += 1 }
		}
	}
	return size
}
