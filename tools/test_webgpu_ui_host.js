"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

async function makeHost(options = {}) {
	const listeners = new Map();
	const schedulerCalls = { wake: 0, visible: [], dispose: 0 };
	let shutdownCalls = 0;
	let shutdownCompletes = true;
	let browserStatus = 1;
	let failureCode = 0;
	let nextWakeNs = 0n;
	let frameCalls = 0;
	let scheduler;
	let wgpuInterface;
	let wasmMemoryInterface;
	let clipboardLive = true;
	const clipboardCompletions = [];
	const appearanceReports = [];
	let appearanceChanged = true;
	const media = new Map(Object.entries(options.media || {}));
	const mediaListeners = [];
	let defaultFontSize = options.defaultFontSize || "16px";
	let probeResized = () => {};
	let resizeCalls = 0;
	const canvasRect = { width: 800, height: 560 };
	const canvasElement = { getBoundingClientRect: () => ({ ...canvasRect }) };
	let canvasObserver = null;
	const clipboardBufferPointer = 1024;
	const statusElement = { textContent: "" };
	const exports = {
		default_context_ptr: () => 7,
		_start: () => {},
		alicorn_browser_status: () => browserStatus,
		alicorn_browser_failure_code: () => failureCode,
		alicorn_browser_frame: () => {
			frameCalls++;
			if (browserStatus === 3) {
				if (shutdownCompletes) {
					shutdownCalls++;
					browserStatus = -2;
				}
			}
			return false;
		},
		alicorn_browser_next_wake_ns: () => nextWakeNs,
		alicorn_browser_resize: () => { resizeCalls++; options.onResize?.(canvasRect); return 0; },
		alicorn_browser_appearance: (colorScheme, known, values, textScale, context) => {
			assert.equal(context, 7, "Odin's implicit WASM context follows declared export parameters");
			appearanceReports.push({ colorScheme, known, values, textScale });
			return appearanceChanged;
		},
		// Odin exports take their arguments first and the context last.
		alicorn_browser_clipboard_read_buffer: (token, length, context) => {
			assert.equal(context, 7, "Odin's implicit WASM context follows declared export parameters");
			assert.equal(token, 11, "clipboard read buffer receives the pending request token");
			assert.equal(length, new TextEncoder().encode("Copied from browser 🐉").length);
			return clipboardLive ? clipboardBufferPointer : 0;
		},
		alicorn_browser_clipboard_complete: (token, result, byteLength, context) => {
			assert.equal(context, 7, "Odin's implicit WASM context follows declared export parameters");
			if (!clipboardLive) return;
			const text = result === 0 && byteLength > 0
				? new TextDecoder().decode(new Uint8Array(wasmMemoryInterface.memory.buffer, clipboardBufferPointer, byteLength))
				: "";
			clipboardCompletions.push({ token, result, byteLength, text });
		},
		alicorn_browser_shutdown: () => {
			shutdownCalls++;
			browserStatus = shutdownCompletes ? -2 : 3;
			return shutdownCompletes;
		},
	};
	class FakeScheduler {
		constructor(options) { this.options = options; scheduler = this; }
		wake() { schedulerCalls.wake++; }
		setVisible(visible) { schedulerCalls.visible.push(visible); }
		dispose() { schedulerCalls.dispose++; }
		runFrame(nowNs) { return this.options.runFrame(nowNs); }
	}
	class FakeMemoryInterface {
		constructor() { this.memory = { buffer: new ArrayBuffer(2 * 1024 * 1024) }; wasmMemoryInterface = this; }
		setIntSize() {}
		setExports() {}
		setMemory() {}
		loadBytes(pointer, length) { return new Uint8Array(this.memory.buffer, pointer, Number(length)); }
		loadString(pointer, length) { return new TextDecoder().decode(this.loadBytes(pointer, length)); }
	}
	class FakeWebGPUInterface {
		constructor(wasmMemoryInterface) { wgpuInterface = this; this.wasmMemoryInterface = wasmMemoryInterface; }
		getInterface() { return {}; }
		callCallback(callback, args) { callback(...args); }
	}
	const root = {
		isSecureContext: true,
		navigator: { gpu: {}, clipboard: Object.prototype.hasOwnProperty.call(options, "clipboard") ? options.clipboard : {
			readText: async () => "",
			writeText: async () => {},
		} },
		document: {
			hidden: false,
			getElementById: id => id === "alicorn-canvas" ? canvasElement : null,
			addEventListener: () => {},
		},
		odin: {
			WasmMemoryInterface: FakeMemoryInterface,
			WebGPUInterface: FakeWebGPUInterface,
			setupDefaultImports: () => ({}),
		},
		AlicornDemandScheduler: FakeScheduler,
		fetch: async () => ({ ok: true, arrayBuffer: async () => new ArrayBuffer(0) }),
		WebAssembly: { instantiate: async () => ({ instance: { exports } }) },
		TextEncoder,
		TextDecoder,
		Uint8Array,
		console: { error: () => {} },
		addEventListener: (name, callback) => listeners.set(name, callback),
	};
	if (options.media) {
		root.matchMedia = query => ({
			get matches() { return media.get(query) === true; },
			addEventListener: (_name, callback) => mediaListeners.push(callback),
		});
		root.document.createElement = () => ({ style: {}, setAttribute() {} });
		root.document.body = { appendChild() {} };
		root.getComputedStyle = () => ({ fontSize: defaultFontSize });
	}
	root.ResizeObserver = class {
		constructor(callback) { this.callback = callback; }
		observe(element) {
			if (element === canvasElement) canvasObserver = this;
			else probeResized = this.callback;
		}
		disconnect() { if (canvasObserver === this) canvasObserver = null; }
	};
	vm.runInNewContext(fs.readFileSync("host/web/webgpu_ui_host.js", "utf8"), root);
	await root.AlicornWebGPUHost.start("app.wasm", { statusElement, readyMessage: options.readyMessage });
	return {
		root,
		clipboard: root.__alicornWebGPUClipboard,
		clipboardCompletions,
		appearanceReports,
		setAppearanceChanged: value => { appearanceChanged = value; },
		// One user setting can flip several queries, and each one notifies.
		setMedia: changes => {
			for (const [query, matches] of Object.entries(changes)) media.set(query, matches);
			for (const listener of mediaListeners) listener();
		},
		resizeCalls: () => resizeCalls,
		layoutCanvas: (width, height) => {
			Object.assign(canvasRect, { width, height });
			canvasObserver?.callback();
		},
		setDefaultFontSize: value => { defaultFontSize = value; probeResized(); },
		memoryInterface: wasmMemoryInterface,
		setClipboardLive: value => { clipboardLive = value; },
		listeners,
		schedulerCalls,
		setDocumentHidden: value => { root.document.hidden = value; },
		setShutdownCompletes: value => { shutdownCompletes = value; },
		setBrowserStatus: value => { browserStatus = value; },
		setFailureCode: value => { failureCode = value; },
		setNextWakeNs: value => { nextWakeNs = BigInt(value); },
		shutdownCalls: () => shutdownCalls,
		frameCalls: () => frameCalls,
		statusText: () => statusElement.textContent,
		callGpuCallback: () => wgpuInterface.callCallback(() => {}, []),
		runFrame: nowNs => scheduler.runFrame(nowNs),
	};
}

async function testBrowserClipboardReadsAndWritesUnicodeText() {
	let written = null;
	const host = await makeHost({ clipboard: {
		readText: async () => "Copied from browser 🐉",
		writeText: async text => { written = text; },
	} });
	host.clipboard.readText(11);
	for (let count = 0; count < 5 && host.clipboardCompletions.length === 0; count++) await Promise.resolve();
	assert.deepEqual(host.clipboardCompletions, [{
		token: 11,
		result: 0,
		byteLength: new TextEncoder().encode("Copied from browser 🐉").length,
		text: "Copied from browser 🐉",
	}]);

	const outgoing = "Clipboard write 🦊";
	const encoded = new TextEncoder().encode(outgoing);
	host.memoryInterface.loadBytes(256, encoded.length).set(encoded);
	host.clipboard.writeText(12, 256, encoded.length);
	for (let count = 0; count < 5 && host.clipboardCompletions.length < 2; count++) await Promise.resolve();
	assert.equal(written, outgoing, "writeText decodes Odin's UTF-8 bytes before calling the browser API");
	assert.equal(host.clipboardCompletions[1].result, 0);
	assert.equal(host.clipboardCompletions[1].token, 12);
}

async function testBrowserClipboardReportsPermissionAndUnsupportedResults() {
	const denied = await makeHost({ clipboard: {
		readText: async () => { const error = new Error("permission"); error.name = "NotAllowedError"; throw error; },
		writeText: async () => {},
	} });
	denied.clipboard.readText(21);
	for (let count = 0; count < 5 && denied.clipboardCompletions.length === 0; count++) await Promise.resolve();
	assert.equal(denied.clipboardCompletions[0].result, 2, "browser permission denial has a distinct result");

	const unsupported = await makeHost({ clipboard: undefined });
	unsupported.clipboard.readText(22);
	assert.equal(unsupported.clipboardCompletions[0].result, 1, "missing browser API is reported as unsupported");
	const noClipboard = await makeHost({ clipboard: null });
	noClipboard.clipboard.readText(23);
	assert.equal(noClipboard.clipboardCompletions[0].result, 1);
}

async function testBrowserClipboardBoundsReadsAndIgnoresLateSettlement() {
	const oversized = await makeHost({ clipboard: { readText: async () => "x".repeat(1024 * 1024 + 8) } });
	oversized.clipboard.readText(31);
	for (let count = 0; count < 5 && oversized.clipboardCompletions.length === 0; count++) await Promise.resolve();
	assert.equal(oversized.clipboardCompletions[0].result, 4, "large clipboard reads are rejected before WASM allocation");

	let resolveRead;
	const late = await makeHost({ clipboard: { readText: () => new Promise(resolve => { resolveRead = resolve; }) } });
	late.clipboard.readText(32);
	late.setClipboardLive(false);
	resolveRead("late result");
	for (let count = 0; count < 5; count++) await Promise.resolve();
	assert.equal(late.clipboardCompletions.length, 0, "a settled promise after host teardown is ignored");
}

async function testAppearanceReportsKnownPreferencesOnceAndWakesOnlyOnChange() {
	const host = await makeHost({ media: {
		"(prefers-color-scheme: dark)": true,
		"(prefers-reduced-motion: reduce)": true,
		"(prefers-contrast: no-preference)": true,
		// No prefers-reduced-transparency entry: this browser does not support it.
	} });
	assert.deepEqual(host.appearanceReports, [{ colorScheme: 2, known: 0b011, values: 0b010, textScale: 1 }],
		"startup reports supported preferences before the first frame and leaves unsupported ones unknown");

	const wakes = host.schedulerCalls.wake;
	host.setMedia({});
	assert.equal(host.appearanceReports.length, 1, "an unchanged notification is dropped");
	host.setMedia({ "(prefers-color-scheme: dark)": false, "(prefers-color-scheme: light)": true });
	assert.equal(host.appearanceReports.length, 2, "a change that notifies several queries is reported once");
	assert.equal(host.appearanceReports[1].colorScheme, 1);
	assert.equal(host.schedulerCalls.wake, wakes + 1, "a change the application can see wakes it once");

	host.setAppearanceChanged(false);
	host.setDefaultFontSize("24px");
	assert.equal(host.appearanceReports[2].textScale, 1.5, "the browser default text size is relative to 16px");
	assert.equal(host.schedulerCalls.wake, wakes + 1, "a report that changed nothing leaves the page idle");

	host.setMedia({ "(prefers-contrast: no-preference)": false, "(forced-colors: active)": true });
	assert.equal(host.appearanceReports[3].values & 1, 1, "forced colors count as increased contrast");

	host.listeners.get("pagehide")({ persisted: false });
	host.setMedia({ "(prefers-color-scheme: dark)": true });
	assert.equal(host.appearanceReports.length, 4, "a stopped application receives no more reports");
}

async function testCanvasLayoutChangeResizesWithoutAWindowResize() {
	const host = await makeHost();
	const wakes = host.schedulerCalls.wake;
	host.layoutCanvas(800, 560);
	assert.equal(host.resizeCalls(), 0, "the observer's first report is not a change");
	assert.equal(host.schedulerCalls.wake, wakes, "an unchanged canvas leaves the page idle");
	host.layoutCanvas(800, 598);
	assert.equal(host.resizeCalls(), 1, "a canvas that grew after startup is measured again");
	assert.equal(host.schedulerCalls.wake, wakes + 1);
}

async function testAttributeSizedCanvasDoesNotFeedBack() {
	// At a pixel ratio of 2 this canvas doubles every time it is measured.
	const host = await makeHost({ onResize: rect => { rect.width *= 2; rect.height *= 2; } });
	host.layoutCanvas(800, 598);
	host.layoutCanvas(1600, 1196);
	host.layoutCanvas(3200, 2392);
	assert.equal(host.resizeCalls(), 1, "observation stops once the resize itself changes the layout");
}

async function testReadyMessageCanBeSuppressed() {
	const host = await makeHost({ readyMessage: "" });
	host.runFrame(1n);
	assert.equal(host.statusText(), "", "a page can keep its status element for problems only");
}

async function testWebGPUStartupExplainsUnavailableCapabilitiesBeforeLoadingWasm() {
	const source = fs.readFileSync("host/web/webgpu_ui_host.js", "utf8");
	for (const testCase of [
		{
			name: "insecure context",
			root: { isSecureContext: false, navigator: { gpu: {} } },
			message: /secure context.*HTTPS or localhost/,
		},
		{
			name: "browser without WebGPU",
			root: { isSecureContext: true, navigator: {} },
			message: /does not expose WebGPU/,
		},
	]) {
		let fetchCalls = 0;
		const root = {
			...testCase.root,
			fetch: async () => { fetchCalls++; throw new Error("WASM must not load"); },
		};
		vm.runInNewContext(source, root);
		await assert.rejects(root.AlicornWebGPUHost.start("app.wasm"), testCase.message, testCase.name);
		assert.equal(fetchCalls, 0, `${testCase.name} must fail before downloading WASM`);
	}
}

async function testRecoveryUsesBoundedLifecycleFramesAndReportsOutcome() {
	const host = await makeHost();
	host.setBrowserStatus(4);
	const recovery = host.runFrame(5_000_000n);
	assert.equal(host.frameCalls(), 1, "recovery status advances the Odin lifecycle without regular UI frames");
	assert.equal(recovery.hasMoreWork, false, "recovery waits for callbacks instead of polling");
	assert.equal(host.statusText().includes("preserving retained UI state"), true);

	host.setNextWakeNs(1_000_000_000n);
	const retry = host.runFrame(10_000_000n);
	assert.equal(retry.nextWakeNs, 1_000_000_000n, "bounded retry deadline is handed to the demand scheduler");
	assert.equal(retry.notifyIdle, false);

	host.setBrowserStatus(1);
	host.runFrame(1_000_000_000n);
	assert.equal(host.statusText(), "WebGPU UI ready. Resize, click, or type to exercise the retained host.");

	host.setBrowserStatus(-3);
	host.runFrame(1_100_000_000n);
	assert.equal(host.statusText().includes("Reload the page"), true, "failed recovery asks for a reload");
}

async function testAdapterFailureShowsActionableStatus() {
	const host = await makeHost();
	host.setBrowserStatus(-1);
	for (const [code, expected] of [
		[1, /could not create an instance/],
		[2, /presentation surface for this canvas/],
		[3, /No compatible WebGPU adapter.*drivers.*permissions/],
		[4, /failed to request a WebGPU adapter/],
		[5, /does not support presenting WebGPU/],
		[6, /could not create a WebGPU device/],
		[7, /did not provide a submission queue/],
		[8, /could not initialize its WebGPU renderer/],
	]) {
		host.setFailureCode(code);
		host.runFrame(1_000_000n + BigInt(code));
		assert.match(host.statusText(), expected, `failure code ${code} should have specific guidance`);
	}
}

async function testBackForwardCacheSuspendsAndResumesExistingHost() {
	const host = await makeHost();
	host.listeners.get("pagehide")({ persisted: true });
	assert.deepEqual(host.schedulerCalls.visible, [false]);
	assert.equal(host.shutdownCalls(), 0, "bfcache entry must retain the WebGPU host");
	assert.equal(host.schedulerCalls.dispose, 0, "bfcache entry must retain its scheduler");
	host.setDocumentHidden(false);
	host.listeners.get("pageshow")({ persisted: true });
	assert.deepEqual(host.schedulerCalls.visible, [false, true]);
	assert.equal(host.shutdownCalls(), 0, "pageshow must resume the existing host");
}

async function testOrdinaryPagehideRequestsShutdown() {
	const host = await makeHost();
	host.listeners.get("pagehide")({ persisted: false });
	assert.equal(host.shutdownCalls(), 1);
	assert.equal(host.schedulerCalls.dispose, 1, "completed shutdown disposes the scheduler");
	host.listeners.get("pageshow")({ persisted: true });
	assert.deepEqual(host.schedulerCalls.visible, [], "disposed page must not revive its scheduler");
}

async function testPendingShutdownRetriesAfterGpuCompletionWake() {
	const host = await makeHost();
	host.setShutdownCompletes(false);
	host.listeners.get("pagehide")({ persisted: false });
	assert.equal(host.shutdownCalls(), 1);
	assert.equal(host.schedulerCalls.dispose, 0, "pending shutdown must retain the scheduler");
	host.callGpuCallback();
	assert.equal(host.schedulerCalls.wake, 2, "GPU callback wakes the pending shutdown retry");
	host.setShutdownCompletes(true);
	host.runFrame(0n);
	assert.equal(host.shutdownCalls(), 2, "next scheduled frame retries WebGPU teardown");
	assert.equal(host.schedulerCalls.dispose, 1, "completed retry disposes the scheduler");
}

(async () => {
	for (const test of [
		testWebGPUStartupExplainsUnavailableCapabilitiesBeforeLoadingWasm,
		testBrowserClipboardReadsAndWritesUnicodeText,
		testBrowserClipboardReportsPermissionAndUnsupportedResults,
		testBrowserClipboardBoundsReadsAndIgnoresLateSettlement,
		testAppearanceReportsKnownPreferencesOnceAndWakesOnlyOnChange,
		testCanvasLayoutChangeResizesWithoutAWindowResize,
		testAttributeSizedCanvasDoesNotFeedBack,
		testReadyMessageCanBeSuppressed,
		testAdapterFailureShowsActionableStatus,
		testRecoveryUsesBoundedLifecycleFramesAndReportsOutcome,
		testBackForwardCacheSuspendsAndResumesExistingHost,
		testOrdinaryPagehideRequestsShutdown,
		testPendingShutdownRetriesAfterGpuCompletionWake,
	]) {
		await test();
		console.log(`PASS ${test.name}`);
	}
})().catch(error => {
	console.error(error);
	process.exitCode = 1;
});
