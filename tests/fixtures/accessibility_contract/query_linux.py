#!/usr/bin/env python3
"""Repeatable Linux AT-SPI probe for the accessibility contract fixture.

Requires Python 3 with pyatspi and a running AT-SPI accessibility bus. The
fixture and its binary must already be running with native accessibility
enabled. This probe uses only the AT-SPI client API, not Alicorn internals.
"""

import json
import sys
import time

import pyatspi

APP_NAME = "accessibility_contract"
DEFAULT_TIMEOUT = 10.0
INITIAL_VALUE = "Editable value"
PROBE_VALUE = "AT-SPI value"


def fail(message):
    sys.stderr.write("accessibility-contract-linux: FAIL: %s\n" % message)
    raise SystemExit(1)


def find_application(name):
    desktop = pyatspi.Registry.getDesktop(0)
    for index in range(desktop.childCount):
        application = desktop.getChildAtIndex(index)
        if application is not None and application.name == name:
            return application
    return None


def descendants(node, depth=0):
    yield node
    if depth >= 16:
        return
    for index in range(node.childCount):
        child = node.getChildAtIndex(index)
        if child is not None:
            yield from descendants(child, depth + 1)


def find_named(root, name, role=None):
    for node in descendants(root):
        try:
            if node.name != name:
                continue
            if role is not None and node.getRoleName() != role:
                continue
            return node
        except Exception:
            continue
    return None


def wait_for(predicate, timeout, description):
    deadline = time.monotonic() + timeout
    last_error = "condition not observed"
    while time.monotonic() < deadline:
        try:
            value = predicate()
            if value is not None and value is not False:
                return value
        except Exception as error:
            last_error = str(error)
        time.sleep(0.05)
    fail("%s (last error: %s)" % (description, last_error))


def state_names(node):
    return sorted(pyatspi.stateToString(state) for state in node.getState().getStates())


def has_state(node, name):
    return name in state_names(node)


def role_name(node):
    return node.getRoleName()


def interfaces(node):
    return sorted(node.get_interfaces())


def text_value(node):
    text = node.queryText()
    return text.getText(0, -1)


def wait_for_field(application, expected_value):
    deadline = time.monotonic() + DEFAULT_TIMEOUT
    last_value = None
    while time.monotonic() < deadline:
        current = find_application(APP_NAME) or application
        frame = current.getChildAtIndex(0) if current.childCount > 0 else None
        field = find_named(frame, "Contract text field") if frame is not None else None
        if field is not None:
            try:
                last_value = text_value(field)
                if last_value == expected_value:
                    return field
            except Exception:
                pass
        time.sleep(0.05)
    fail(
        "editable field did not publish %r; last observed %r"
        % (expected_value, last_value)
    )


def wait_for_guarded_enabled(application, expected):
    deadline = time.monotonic() + DEFAULT_TIMEOUT
    last_state = "unavailable"
    while time.monotonic() < deadline:
        current = find_application(APP_NAME) or application
        frame = current.getChildAtIndex(0) if current.childCount > 0 else None
        guarded = find_named(frame, "Guarded action", "button") if frame is not None else None
        if guarded is not None:
            last_state = has_state(guarded, "enabled")
            if last_state is expected:
                return guarded
        time.sleep(0.05)
    fail(
        "Guarded action did not report enabled=%s within %.1fs (last state: %s)"
        % (expected, DEFAULT_TIMEOUT, last_state)
    )


def main():
    application = find_application(APP_NAME)
    if application is None:
        fail(
            "application %r was not found on the AT-SPI desktop; start "
            "tests/fixtures/accessibility_contract/run.sh first" % APP_NAME
        )

    frame = application.getChildAtIndex(0) if application.childCount > 0 else None
    if frame is None:
        fail("application has no frame child")

    button = find_named(frame, "Increment value", "button")
    toggle = find_named(frame, "Toggle action disabled", "button")
    guarded = find_named(frame, "Guarded action", "button")
    status = find_named(frame, "Action count")
    field = find_named(frame, "Contract text field", "entry")
    if button is None:
        fail("named button 'Increment value' was not exposed as a button")
    if toggle is None:
        fail("named button 'Toggle action disabled' was not exposed as a button")
    if guarded is None:
        fail("named button 'Guarded action' was not exposed as a button")
    if status is None:
        fail("named status 'Action count' was not exposed in the AT-SPI tree")
    if field is None:
        fail("named editable field 'Contract text field' was not exposed as an entry")

    if "Action" not in interfaces(button):
        fail("button does not expose the AT-SPI Action interface")
    action = button.queryAction()
    action_names = [action.getName(index) for index in range(action.nActions)]
    if action_names != ["click"]:
        fail("button exposed unexpected AT-SPI actions: %r" % action_names)
    if not {"Text", "EditableText", "Component"}.issubset(interfaces(field)):
        fail("editable field is missing Text, EditableText, or Component interfaces")
    if "Component" not in interfaces(status):
        fail("status does not expose the AT-SPI Component interface")

    initial_value = text_value(field)
    if initial_value != INITIAL_VALUE:
        fail("unexpected initial field value %r; expected %r" % (initial_value, INITIAL_VALUE))

    extents = button.queryComponent().getExtents(pyatspi.WINDOW_COORDS)
    if extents.width <= 0 or extents.height <= 0:
        fail("button exposed empty AT-SPI bounds: %r" % (extents,))

    field.queryComponent().grabFocus()
    wait_for(
        lambda: find_named(
            (find_application(APP_NAME) or application).getChildAtIndex(0),
            "Contract text field",
            "entry",
        )
        if has_state(
            find_named(
                (find_application(APP_NAME) or application).getChildAtIndex(0),
                "Contract text field",
                "entry",
            ),
            "focused",
        )
        else None,
        DEFAULT_TIMEOUT,
        "editable field did not report focused after AT-SPI grabFocus",
    )

    if not field.queryEditableText().setTextContents(PROBE_VALUE):
        fail("AT-SPI EditableText.setTextContents returned false")
    field = wait_for_field(application, PROBE_VALUE)
    if not has_state(field, "focused"):
        fail("editable field lost AT-SPI focused state after SetTextContents")
    field_focused = True
    if field.queryText().setSelection(0, 1, 5) is not True:
        fail("AT-SPI Text.setSelection returned false")

    def selection_ready():
        current = find_application(APP_NAME) or application
        current_field = find_named(
            current.getChildAtIndex(0), "Contract text field", "entry"
        )
        if current_field is None:
            return None
        text = current_field.queryText()
        if text.getNSelections() != 1:
            return None
        selection = text.getSelection(0)
        return current_field if selection == (1, 5) else None

    field = wait_for(
        selection_ready,
        DEFAULT_TIMEOUT,
        "AT-SPI Text.setSelection did not publish selection (1, 5)",
    )
    selected_text = field.queryText().getText(1, 5)
    if selected_text != PROBE_VALUE[1:5]:
        fail("selected text was %r; expected %r" % (selected_text, PROBE_VALUE[1:5]))

    if field.queryText().setCaretOffset(3) is not True:
        fail("AT-SPI Text.setCaretOffset returned false")

    def caret_ready():
        current = find_application(APP_NAME) or application
        current_field = find_named(
            current.getChildAtIndex(0), "Contract text field", "entry"
        )
        if current_field is None:
            return None
        text = current_field.queryText()
        return current_field if text.caretOffset == 3 and text.getNSelections() == 0 else None

    field = wait_for(
        caret_ready, DEFAULT_TIMEOUT, "AT-SPI setCaretOffset did not publish caret at 3"
    )

    if not has_state(guarded, "enabled"):
        fail("Guarded action was not enabled before activation checks")
    toggle.queryAction().doAction(0)
    guarded = wait_for_guarded_enabled(application, False)
    toggle = find_named(
        (find_application(APP_NAME) or application).getChildAtIndex(0),
        "Toggle action disabled",
        "button",
    )
    toggle.queryAction().doAction(0)
    guarded = wait_for_guarded_enabled(application, True)
    if button.queryAction().doAction(0) is not True:
        fail("AT-SPI Action.doAction(0) failed for Increment value")

    elements = []
    for kind, node in (
        ("button", button),
        ("field", field),
        ("status", status),
        ("toggle", toggle),
        ("guarded", guarded),
    ):
        bounds = None
        if "Component" in interfaces(node):
            extents = node.queryComponent().getExtents(pyatspi.WINDOW_COORDS)
            bounds = {
                "x": extents.x,
                "y": extents.y,
                "width": extents.width,
                "height": extents.height,
            }
        elements.append(
            {
                "kind": kind,
                "role": role_name(node),
                "name": node.name,
                "interfaces": interfaces(node),
                "states": state_names(node),
                "bounds": bounds,
            }
        )

    evidence = {
        "result": "PASS",
        "transport": "AT-SPI over D-Bus",
        "application": APP_NAME,
        "elements": elements,
        "fieldValueBefore": initial_value,
        "fieldValueAfter": text_value(field),
        "fieldFocused": field_focused,
        "selection": [1, 5],
        "selectedText": selected_text,
        "caretOffset": 3,
        "guardedAction": {
            "name": "Guarded action",
            "enabledStates": [True, False, True],
            "toggleControl": "Toggle action disabled",
            "action": "AT-SPI Action.click",
        },
        "status": {
            "name": "Action count",
            "role": role_name(status),
            "note": "AccessKit Unix does not expose string values on a status bar",
        },
    }
    json.dump(evidence, sys.stdout, indent=2, sort_keys=True)
    sys.stdout.write("\n")


if __name__ == "__main__":
    main()
