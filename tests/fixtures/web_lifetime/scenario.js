// Page-side acceptance scenarios for the application-lifetime fixture (#305).
//
// The page runs the shipped browser host, which starts main, returns from
// ui.run, and then creates the WebGPU device and the retained runtime from
// browser callbacks. These scenarios drive that session through DOM events on
// the real canvas, the real pagehide/pageshow handlers and the host's own
// JavaScript clipboard bridge, and read the application's counters back through
// exported procedures. tools/test_web_lifetime.js loads the page in Chromium;
// the same page also runs by hand in any browser: open index.html with
//   ?scenario=normal | ?scenario=init_failure&adapter=none | ?scenario=rejected
// and read window.__lifetime.result.
//
// Evidence limit: this is Chromium-family evidence for one engine. Firefox,
// Safari and physical IME/clipboard-permission behavior are separate acceptance.
(function () {
	"use strict";

	const COUNTERS = [
		"Main_Returned", "Component_Inits", "Component_Destroys", "Component_Double_Destroys",
		"Buffer_Destroys", "Starts", "Stops", "Renders", "Wakes", "Clicks",
		"Clipboard_Completions", "Clipboard_Cancelled", "Callbacks_After_Stop",
		"Invalid_State_Seen", "Late_Wake_Calls",
	];
	const BUTTON = { click: [120, 36], clipboard: [120, 78], wake: [120, 120] };
	// The page defines window.__lifetime after this file loads; resolve it lazily.
	const lifetime = new Proxy({}, {
		get: (_, key) => window.__lifetime[key],
		set: (_, key, value) => { window.__lifetime[key] = value; return true; },
	});
	const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
	const failures = [];
	const check = (condition, message) => { if (!condition) failures.push(message); };
	const step = name => { (window.__lifetime.progress ||= []).push(name); };

	function counters() {
		const out = {};
		COUNTERS.forEach((name, index) => { out[name] = lifetime.exports.lifetime_counter(index); });
		return out;
	}
	const status = () => lifetime.exports.alicorn_browser_status(lifetime.context);
	const a11y = () => document.getElementById("alicorn-accessibility").textContent;

	async function until(description, predicate, timeoutMs = 8000) {
		const deadline = performance.now() + timeoutMs;
		while (performance.now() < deadline) {
			let value = false;
			try { value = predicate(); } catch (_) { value = false; }
			if (value) return true;
			await sleep(25);
		}
		failures.push("timed out waiting for " + description);
		return false;
	}

	function pointer(type, x, y, target) {
		const init = {
			bubbles: true, cancelable: true, composed: true, clientX: x, clientY: y,
			button: 0, buttons: type === "pointerup" ? 0 : 1, pointerId: 1,
			pointerType: "mouse", isPrimary: true,
		};
		(target || document.getElementById("alicorn-canvas")).dispatchEvent(new PointerEvent(type, init));
	}
	async function click([x, y]) {
		pointer("pointerdown", x, y);
		await sleep(30);
		pointer("pointerup", x, y);
		await sleep(80);
	}
	const pagehide = persisted => window.dispatchEvent(new PageTransitionEvent("pagehide", { persisted }));
	const pageshow = persisted => window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted }));

	async function waitStarted() {
		await until("the host to export its API", () => lifetime.exports);
		if (!lifetime.exports) return false;
		return until("the session to be ready", () => status() === 1 && a11y().includes("state=["));
	}

	async function normal() {
		if (!await waitStarted()) return;
		let c = counters();
		// The entrypoint returned long ago; state must still be valid.
		check(c.Main_Returned === 1, "main should have returned before the session ran");
		check(a11y().includes("state=[ok]"), "the first description should see live state");
		check(c.Starts === 1, "on_start should run exactly once");
		check(c.Component_Inits === 1, "the component should be initialized once");
		check(c.Component_Destroys === 0 && c.Buffer_Destroys === 0 && c.Stops === 0,
			"nothing may be destroyed before shutdown");
		check(c.Invalid_State_Seen === 0, "no callback may see invalid state");

		step("started");
		// Input after the entrypoint returned.
		await click(BUTTON.click);
		await until("the click to reach the application", () => counters().Clicks === 1);

		step("clicked");
		// An asynchronous result: the clipboard promise settles later, from the
		// browser's event loop, through the host's JavaScript bridge.
		await click(BUTTON.clipboard);
		await until("a clipboard read request", () => lifetime.readRequests === 1);
		await sleep(150);
		check(counters().Clipboard_Completions === 0, "the result must not arrive before the promise settles");
		lifetime.settleClipboard("async result");
		await until("the async result to be adopted", () => counters().Clipboard_Completions === 1 &&
			a11y().includes("buffer=[async result]"));
		await until("the completion wake to be delivered", () => counters().Wakes >= 1);

		step("async");
		// Idle: once settled, no input means no descriptions and no frame requests.
		// The settle window lets hover, press and focus timers finish; frames
		// requested during it are recorded, but only the window after it is judged.
		const timeline = [];
		const t0 = performance.now();
		for (let i = 0; i < 10; i++) {
			await sleep(250);
			timeline.push([Math.round(performance.now() - t0), counters().Renders, lifetime.rafCalls]);
		}
		lifetime.idleTimeline = timeline;
		const idleBefore = { renders: counters().Renders, raf: lifetime.rafCalls };
		await sleep(2000);
		const idleAfter = { renders: counters().Renders, raf: lifetime.rafCalls };
		check(idleAfter.renders === idleBefore.renders, "an idle session must not describe: renders " +
			idleBefore.renders + " -> " + idleAfter.renders);
		if (idleBefore.raf !== undefined) {
			check(idleAfter.raf === idleBefore.raf, "an idle session must not request frames: raf " +
				idleBefore.raf + " -> " + idleAfter.raf);
		}
		lifetime.idle = { before: idleBefore, after: idleAfter };
		step("idle");

		// Visibility: a page entering the back/forward cache suspends the same
		// session and resumes it; it does not stop or destroy the application.
		pagehide(true);
		await sleep(100);
		check(counters().Stops === 0 && counters().Component_Destroys === 0,
			"a persisted pagehide must not stop the application");
		pageshow(true);
		await sleep(100);
		await click(BUTTON.click);
		await until("input after pageshow", () => counters().Clicks === 2);

		step("visibility");
		// Shutdown with an asynchronous request still pending.
		await click(BUTTON.clipboard);
		await until("a second clipboard read request", () => lifetime.readRequests === 2);
		const before = counters();
		pagehide(false);
		await until("shutdown to complete", () => status() === -2);
		c = counters();
		check(c.Stops === 1, "on_stop should run exactly once, ran " + c.Stops);
		check(c.Component_Destroys === 1 && c.Buffer_Destroys === 1,
			"the component and buffer should each be destroyed once");
		check(c.Component_Double_Destroys === 0, "no component may be destroyed twice");
		check(c.Clipboard_Cancelled === 1, "the pending request should be cancelled once, before on_stop");
		check(c.Callbacks_After_Stop === 0, "no callback may run after on_stop");
		check(c.Invalid_State_Seen === 0, "no callback may see destroyed state");
		check(c.Renders === before.Renders, "no description may run during shutdown");

		step("shutdown");
		// Late events must not reach the application.
		const after = counters();
		lifetime.settleClipboard("late result");
		lifetime.exports.lifetime_late_wake();
		lifetime.exports.alicorn_browser_clipboard_complete(1, 0, 0, lifetime.context);
		lifetime.exports.alicorn_browser_frame(BigInt(Math.floor(performance.now() * 1e6)), lifetime.context);
		lifetime.exports.alicorn_browser_resize(lifetime.context);
		pointer("pointerdown", BUTTON.click[0], BUTTON.click[1]);
		pointer("pointerup", BUTTON.click[0], BUTTON.click[1]);
		await sleep(300);
		c = counters();
		check(c.Late_Wake_Calls === 1, "the late wake should have been attempted");
		check(c.Wakes === after.Wakes && c.Renders === after.Renders && c.Clicks === after.Clicks &&
			c.Clipboard_Completions === after.Clipboard_Completions,
			"late callbacks must not mutate application state");
		check(c.Callbacks_After_Stop === 0, "no callback may run after on_stop, ran " + c.Callbacks_After_Stop);
		check(!!lifetime.exports.alicorn_browser_shutdown(lifetime.context) && counters().Stops === 1,
			"a second shutdown should be an idempotent no-op");
		check(counters().Component_Double_Destroys === 0, "no double destruction after repeated shutdown");
	}

	async function initFailure() {
		await until("the host to export its API", () => lifetime.exports);
		if (!lifetime.exports) return;
		await until("the startup failure to be reported", () => status() === -1);
		const failureCode = lifetime.exports.alicorn_browser_failure_code(lifetime.context);
		let c = counters();
		// A missing adapter is reported as Adapter_Unavailable (3) or Adapter_Request (4).
		check(failureCode === 3 || failureCode === 4, "the failure should be an adapter failure, was " + failureCode);
		check(c.Main_Returned === 1, "ui.run should return even when startup later fails");
		check(c.Starts === 0 && c.Renders === 0 && c.Stops === 0,
			"a session that never started must run no application callback");
		check(c.Invalid_State_Seen === 0 && c.Callbacks_After_Stop === 0, "no callback may see the application");
		check(lifetime.variant !== "start_init" || c.Component_Inits === 0,
			"start_init: nothing was initialized because nothing started");
		await sleep(200);
		// Shutting the failed page down is safe and does not run on_stop.
		pagehide(false);
		await until("the failed host to shut down", () => status() === -2);
		lifetime.exports.lifetime_late_wake();
		await sleep(100);
		c = counters();
		check(c.Stops === 0 && c.Component_Destroys === 0 && c.Component_Double_Destroys === 0,
			"shutdown of a never-started session must not run on_stop or destroy anything");
		check(c.Callbacks_After_Stop === 0 && c.Wakes === 0, "no late callback may reach the application");
	}

	async function rejected() {
		await until("the host start to be rejected", () => lifetime.startError);
		check(/unreachable|panic/i.test(lifetime.startError || ""), "start should fail with a trap: " + lifetime.startError);
		const text = lifetime.console.join("\n");
		check(text.includes("state must be package-level"),
			"the panic should explain the lifetime rule, console: " + text.slice(0, 300));
		check(!lifetime.exports, "no session should have started");
	}

	async function run() {
		const name = new URLSearchParams(location.search).get("scenario");
		const scenario = { normal, init_failure: initFailure, rejected }[name];
		if (!scenario) return;
		try {
			await scenario();
		} catch (error) {
			failures.push("scenario threw: " + (error && error.stack || error));
		}
		let finalCounters = null;
		try { finalCounters = lifetime.exports ? counters() : null; } catch (_) {}
		lifetime.result = { scenario: name, passed: failures.length === 0, failures, counters: finalCounters, idle: lifetime.idle || null, idleTimeline: lifetime.idleTimeline || null, rafCalls: lifetime.rafCalls };
		document.title = (failures.length === 0 ? "PASS " : "FAIL ") + name;
	}
	window.__lifetimeRunScenario = run;
})();
