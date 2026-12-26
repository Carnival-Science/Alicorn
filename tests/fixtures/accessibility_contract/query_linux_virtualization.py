#!/usr/bin/env python3
"""Exercise bounded virtual collection traversal through the Linux AT-SPI API.

Requires Python 3 with pyatspi, a running AT-SPI bus, and the native
``--accessibility-virtualization`` fixture. The probe inspects only AT-SPI
objects and uses AT-SPI's keyboard event synthesizer to page the focused list.
"""

import json
import re
import sys
import time

import pyatspi

COLLECTION_NAME = "Million row test collection"
DEFAULT_TIMEOUT = 10.0
MAX_EXPORTED_ITEMS = 64
ROW_NAME = re.compile(r"^Record ([1-9][0-9]*)$")
KEYSYMS = {"Page_Up": 0xFF55, "Page_Down": 0xFF56}


def fail(message):
    sys.stderr.write("accessibility-virtualization-linux: FAIL: %s\n" % message)
    raise SystemExit(1)


def children(node):
    for index in range(node.childCount):
        child = node.getChildAtIndex(index)
        if child is not None:
            yield child


def descendants(node, depth=0):
    yield node
    if depth >= 16:
        return
    for child in children(node):
        yield from descendants(child, depth + 1)


def find_collection():
    desktop = pyatspi.Registry.getDesktop(0)
    for application in children(desktop):
        for node in descendants(application):
            try:
                if node.name == COLLECTION_NAME and node.getRoleName() == "list":
                    return application, node
            except Exception:
                continue
    return None, None


def wait_for_collection(timeout=DEFAULT_TIMEOUT):
    deadline = time.monotonic() + timeout
    last_error = "collection not observed"
    while time.monotonic() < deadline:
        try:
            application, collection = find_collection()
            if collection is not None:
                return application, collection
        except Exception as error:
            last_error = str(error)
        time.sleep(0.05)
    fail(
        "AT-SPI list %r was not found (last error: %s); start "
        "out/alicorn_sdl_gpu --accessibility-virtualization first"
        % (COLLECTION_NAME, last_error)
    )


def attributes(node):
    """Normalize pyatspi's version-dependent attribute result to a dict."""
    try:
        raw = node.getAttributes()
    except Exception:
        return {}
    if isinstance(raw, dict):
        return {str(key): str(value) for key, value in raw.items()}
    result = {}
    for entry in raw:
        if isinstance(entry, str) and "=" in entry:
            key, value = entry.split("=", 1)
            result[key] = value
    return result


def collection_snapshot():
    application, collection = wait_for_collection()
    count = collection.childCount
    if count <= 0:
        fail("the AT-SPI collection exported no list-item children")
    if count > MAX_EXPORTED_ITEMS:
        fail(
            "AT-SPI exported %d collection children; the fixture bound is %d"
            % (count, MAX_EXPORTED_ITEMS)
        )

    labels = []
    row_attributes = []
    for child in children(collection):
        try:
            role = child.getRoleName()
            name = child.name
        except Exception as error:
            fail("could not read an exported collection child: %s" % error)
        if role != "list item":
            fail("collection child %r had unexpected AT-SPI role %r" % (name, role))
        match = ROW_NAME.match(name or "")
        if match is None:
            fail("collection child had an unexpected row name: %r" % name)
        labels.append(int(match.group(1)))
        row_attributes.append(attributes(child))

    if len(labels) != count:
        fail("AT-SPI child count changed during a bounded snapshot")
    for index in range(1, len(labels)):
        if labels[index] != labels[index - 1] + 1:
            fail("exported list items were not in contiguous logical order: %r" % labels)

    interfaces = sorted(collection.get_interfaces())
    return {
        "application": application.name,
        "collection": collection.name,
        "role": collection.getRoleName(),
        "interfaces": interfaces,
        "attributes": attributes(collection),
        "child_count": count,
        "first_record": labels[0],
        "last_record": labels[-1],
        "first_item_attributes": row_attributes[0],
        "last_item_attributes": row_attributes[-1],
    }, collection


def synthesize_key(keysym):
    keyval = KEYSYMS.get(keysym)
    if keyval is None:
        fail("the probe has no AT-SPI keysym value for %s" % keysym)
    try:
        # KEY_SYM tells AT-SPI that the numeric keyval is a symbolic X keysym,
        # without relying on a hardware keycode or passing a text string.
        pyatspi.Registry.generateKeyboardEvent(keyval, None, pyatspi.KEY_SYM)
    except Exception as error:
        fail(
            "AT-SPI keyboard synthesis for %s failed: %s; this probe needs a "
            "desktop session that permits AT-SPI device events" % (keysym, error)
        )


def wait_for_range_change(previous_first, direction, timeout=DEFAULT_TIMEOUT):
    deadline = time.monotonic() + timeout
    last_range = None
    while time.monotonic() < deadline:
        snapshot, _ = collection_snapshot()
        first = snapshot["first_record"]
        last_range = (first, snapshot["last_record"])
        moved = first > previous_first if direction == "forward" else first < previous_first
        if moved:
            return snapshot
        time.sleep(0.05)
    fail(
        "AT-SPI %s key did not move the collection working set from Record %d "
        "(last range: %r); focus the list and confirm keyboard input reaches "
        "the fixture"
        % ("Page_Down" if direction == "forward" else "Page_Up", previous_first, last_range)
    )


def page_when_focused(key):
    deadline = time.monotonic() + DEFAULT_TIMEOUT
    while time.monotonic() < deadline:
        _, collection = find_collection()
        if collection is not None and collection.getState().contains(pyatspi.STATE_FOCUSED):
            synthesize_key(key)
            return
        time.sleep(0.05)
    fail("Collection did not report focus before %s; no key sent" % key)


def main():
    initial, collection = collection_snapshot()
    if "Component" not in initial["interfaces"]:
        fail("the AT-SPI collection has no Component interface for focus")
    try:
        focused = collection.queryComponent().grabFocus()
    except Exception as error:
        fail("AT-SPI could not focus the collection: %s" % error)
    if focused is False:
        fail("AT-SPI Component.grabFocus returned false for the collection")

    page_when_focused("Page_Down")
    after_forward = wait_for_range_change(initial["first_record"], "forward")
    if after_forward["child_count"] > MAX_EXPORTED_ITEMS:
        fail("forward paging exceeded the bounded export limit")

    page_when_focused("Page_Up")
    after_backward = wait_for_range_change(after_forward["first_record"], "backward")
    if after_backward["child_count"] > MAX_EXPORTED_ITEMS:
        fail("backward paging exceeded the bounded export limit")

    print(
        json.dumps(
            {
                "result": "PASS",
                "transport": "AT-SPI over D-Bus",
                "input": "AT-SPI Registry.generateKeyboardEvent",
                "logical_rows": 1_000_000,
                "max_exported_items": MAX_EXPORTED_ITEMS,
                "initial": initial,
                "after_page_down": after_forward,
                "after_page_up": after_backward,
                "interpretation": (
                    "the exported tree stayed bounded while ordinary keyboard "
                    "paging moved the accessible working set"
                ),
                "limits": [
                    "This is an AT-SPI client contract check, not physical Orca speech validation.",
                    "AT-SPI exposes only currently exported items; offscreen item lookup remains unavailable.",
                ],
            },
            indent=2,
            sort_keys=True,
        )
    )


if __name__ == "__main__":
    main()
