(function (root) {
	"use strict";

	function initializationFailureMessage(code) {
		switch (Number(code)) {
		case 1: return "WebGPU could not create an instance.";
		case 2: return "WebGPU could not create a presentation surface for this canvas.";
		case 3: return "No compatible WebGPU adapter is available. Check browser GPU support, drivers, and permissions.";
		case 4: return "The browser failed to request a WebGPU adapter. Check browser settings and the console.";
		case 5: return "The browser does not support presenting WebGPU to this canvas.";
		case 6: return "The browser could not create a WebGPU device. Check GPU settings and the console.";
		case 7: return "The WebGPU device did not provide a submission queue.";
		case 8: return "Alicorn could not initialize its WebGPU renderer for this canvas.";
		default: return "WebGPU initialization failed. Check browser compatibility and the console.";
		}
	}

	// observeAppearance reports the user's preferences now and whenever one
	// changes. It only listens: nothing polls, and an unchanged result is dropped.
	function observeAppearance(root, deliver) {
		if (typeof root.matchMedia !== "function") return { report() {} };
		const media = query => root.matchMedia(query);
		const dark = media("(prefers-color-scheme: dark)");
		const light = media("(prefers-color-scheme: light)");
		// Each entry is [bit, query that turns it on, queries that prove support].
		// A browser without the feature matches none of them, which stays unknown.
		// The bits are Accessibility_Appearance_Field values. There is no browser
		// feature for "differentiate without color".
		const fields = [
			[0, media("(prefers-contrast: more)"), media("(prefers-contrast: no-preference)"),
				media("(prefers-contrast: less)"), media("(prefers-contrast: custom)"), media("(forced-colors: active)")],
			[1, media("(prefers-reduced-motion: reduce)"), media("(prefers-reduced-motion: no-preference)")],
			[2, media("(prefers-reduced-transparency: reduce)"), media("(prefers-reduced-transparency: no-preference)")],
		];
		const forcedColors = fields[0][5];

		// "medium" is the browser's own default text size, 16px when untouched. It
		// is in CSS pixels, so page zoom and device-pixel ratio do not change it,
		// and unlike 1rem the page's own styles cannot either. A page that declares
		// <meta name="text-scale" content="scale"> also gets the system text size
		// here. Multiplying by env(preferred-text-scale) would count that twice.
		let probe = null;
		if (root.document.createElement && root.document.body && typeof root.getComputedStyle === "function") {
			probe = root.document.createElement("div");
			probe.setAttribute("aria-hidden", "true");
			probe.style.cssText = "all:initial;position:fixed;top:0;left:0;width:1em;height:0;visibility:hidden;pointer-events:none;font:medium sans-serif";
			root.document.body.appendChild(probe);
		}
		const textScale = () => {
			if (!probe) return 0;
			const scale = Math.round(parseFloat(root.getComputedStyle(probe).fontSize)/16*100)/100;
			return scale > 0 ? scale : 0;
		};

		let last = "";
		const report = () => {
			let known = 0, values = 0;
			for (const [bit, ...queries] of fields) {
				if (queries.some(query => query.matches)) known |= 1 << bit;
				if (queries[0].matches) values |= 1 << bit;
			}
			// Windows contrast themes report forced colors with a custom contrast.
			if (forcedColors.matches) values |= 1;
			const colorScheme = dark.matches ? 2 : light.matches ? 1 : 0;
			const scale = textScale();
			const next = [colorScheme, known, values, scale].join();
			if (next === last) return;
			last = next;
			deliver(colorScheme, known, values, scale);
		};
		for (const query of [dark, light, ...fields.flatMap(([, ...queries]) => queries)]) {
			query.addEventListener("change", report);
		}
		if (probe && typeof root.ResizeObserver === "function") new root.ResizeObserver(report).observe(probe);
		return { report };
	}

	async function start(wasmUrl, options = {}) {
		if (!root.isSecureContext) {
			throw new Error("WebGPU requires a secure context. Serve this app over HTTPS or localhost.");
		}
		if (!root.navigator || !root.navigator.gpu) {
			throw new Error("This browser does not expose WebGPU. Use a WebGPU-capable browser.");
		}
		if (!root.odin || !root.AlicornDemandScheduler) {
			throw new Error("Load Odin's wasm JavaScript and AlicornDemandScheduler before starting the app.");
		}
		const memoryInterface = new root.odin.WasmMemoryInterface();
		memoryInterface.setIntSize(4);
		const wgpuInterface = new root.odin.WebGPUInterface(memoryInterface);
		const wgpuImports = wgpuInterface.getInterface();
		const imports = {
			...root.odin.setupDefaultImports(memoryInterface, null, memoryInterface.memory),
			wgpu: wgpuImports,
		};
		const response = await root.fetch(wasmUrl, { cache: "no-store" });
		if (!response.ok) throw new Error("WASM request failed: " + response.status);
		const { instance } = await root.WebAssembly.instantiate(await response.arrayBuffer(), imports);
		const exports = instance.exports;
		memoryInterface.setExports(exports);
		if (exports.memory) memoryInterface.setMemory(exports.memory);
		const context = exports.default_context_ptr();
		const clipboardResult = {
			success: 0,
			unsupported: 1,
			permissionDenied: 2,
			unavailable: 3,
			tooLarge: 4,
			cancelled: 5,
			failed: 6,
		};
		const clipboardLimit = 1024 * 1024;
		const clipboardTrace = root.__ALICORN_DEBUG_CLIPBOARD__ === true
			? (root.__alicornWebGPUClipboardTrace = [])
			: null;
		const traceClipboard = entry => {
			if (!clipboardTrace) return;
			if (clipboardTrace.length === 16) clipboardTrace.shift();
			clipboardTrace.push(entry);
		};
		const clipboardFailureResult = error => {
			const name = String(error && error.name || "");
			if (name === "NotAllowedError" || name === "SecurityError") return clipboardResult.permissionDenied;
			if (name === "NotSupportedError" || name === "NotFoundError") return clipboardResult.unavailable;
			return clipboardResult.failed;
		};
		const clipboardComplete = (token, result, byteLength = 0) => {
			traceClipboard({ kind: "complete", token, result, byteLength });
			try {
				// Odin takes its context as the last argument.
				exports.alicorn_browser_clipboard_complete(token, result, byteLength, context);
			} catch (error) {
				root.console.error("[alicorn-webgpu] clipboard completion failed", error);
			}
		};
		root.__alicornWebGPUClipboard = {
			readText(token) {
				const api = root.navigator && root.navigator.clipboard;
				if (!api || typeof api.readText !== "function") {
					clipboardComplete(token, clipboardResult.unsupported);
					return;
				}
				let pending;
				try {
					// Invoke before returning to preserve the caller's transient user activation.
					pending = api.readText();
				} catch (error) {
					clipboardComplete(token, clipboardFailureResult(error));
					return;
				}
				Promise.resolve(pending).then(value => {
					try {
						const text = String(value);
						const scratch = new Uint8Array(clipboardLimit + 4);
						const encoded = new root.TextEncoder().encodeInto(text, scratch);
						if (encoded.read !== text.length || encoded.written > clipboardLimit) {
							clipboardComplete(token, clipboardResult.tooLarge);
							return;
						}
						if (encoded.written === 0) {
							clipboardComplete(token, clipboardResult.success);
							return;
						}
						const pointer = exports.alicorn_browser_clipboard_read_buffer(token, encoded.written, context);
						traceClipboard({ kind: "read-buffer", token, byteLength: encoded.written, pointer });
						if (!pointer) {
							clipboardComplete(token, clipboardResult.unavailable);
							return;
						}
						memoryInterface.loadBytes(Number(pointer) >>> 0, encoded.written).set(scratch.subarray(0, encoded.written));
						clipboardComplete(token, clipboardResult.success, encoded.written);
					} catch (error) {
						clipboardComplete(token, clipboardFailureResult(error));
					}
				}, error => clipboardComplete(token, clipboardFailureResult(error)));
			},
			writeText(token, pointer, byteLength) {
				const api = root.navigator && root.navigator.clipboard;
				if (!api || typeof api.writeText !== "function") {
					clipboardComplete(token, clipboardResult.unsupported);
					return;
				}
				if (byteLength > clipboardLimit) {
					clipboardComplete(token, clipboardResult.tooLarge);
					return;
				}
				let pending;
				try {
					const text = memoryInterface.loadString(Number(pointer) >>> 0, byteLength);
					// Start the permission-gated operation in the originating event stack.
					pending = api.writeText(text);
				} catch (error) {
					clipboardComplete(token, clipboardFailureResult(error));
					return;
				}
				Promise.resolve(pending).then(
					() => clipboardComplete(token, clipboardResult.success),
					error => clipboardComplete(token, clipboardFailureResult(error)),
				);
			},
		};
		const status = options.statusElement || null;
		// A page that shows only problems passes readyMessage: "".
		const readyMessage = options.readyMessage ?? "WebGPU UI ready. Resize, click, or type to exercise the retained host.";
		const recoveringMessage = "WebGPU device lost. Rebuilding presentation while preserving retained UI state…";
		let disposed = false;
		const scheduler = new root.AlicornDemandScheduler({
			visible: !root.document.hidden,
			runFrame: nowNs => {
				const state = exports.alicorn_browser_status(context);
				if (state === -2) {
					disposed = true;
					scheduler.dispose();
					return { hasMoreWork: false, nextWakeNs: 0n, notifyIdle: false };
				}
				if (state === 3) {
					const hasMoreWork = !!exports.alicorn_browser_frame(nowNs, context);
					const nextState = exports.alicorn_browser_status(context);
					if (nextState === -2) {
						disposed = true;
						scheduler.dispose();
					}
					return { hasMoreWork, nextWakeNs: 0n, notifyIdle: false };
				}
				if (state < 0) {
					if (status) {
						status.textContent = state === -3
							? "WebGPU recovery failed. Reload the page to restart."
							: initializationFailureMessage(exports.alicorn_browser_failure_code
								? exports.alicorn_browser_failure_code()
								: 0);
					}
					return { hasMoreWork: false, nextWakeNs: 0n, notifyIdle: false };
				}
				if (state === 2) {
					if (status) status.textContent = "The WebGPU device was explicitly destroyed or its loss callback was cancelled; automatic recovery is disabled.";
					return { hasMoreWork: false, nextWakeNs: 0n, notifyIdle: false };
				}
				if (state === 4) {
					if (status && status.textContent !== recoveringMessage) status.textContent = recoveringMessage;
					const hasMoreWork = !!exports.alicorn_browser_frame(nowNs, context);
					return {
						hasMoreWork,
						nextWakeNs: exports.alicorn_browser_next_wake_ns(context),
						notifyIdle: false,
					};
				}
				if (state !== 1) return { hasMoreWork: false, nextWakeNs: 0n, notifyIdle: false };
				if (status && status.textContent !== readyMessage) status.textContent = readyMessage;
				const hasMoreWork = !!exports.alicorn_browser_frame(nowNs, context);
				return {
					hasMoreWork,
					nextWakeNs: exports.alicorn_browser_next_wake_ns(context),
				};
			},
			onError: error => {
				if (status) status.textContent = "Browser runtime error: " + String(error && error.message || error);
				root.console.error("[alicorn-webgpu] scheduled frame failed", error);
			},
		});
		root.__alicornDemandScheduler = scheduler;
		if (status) status.textContent = "Starting the retained runtime and requesting a WebGPU device…";
		const dispatchCallback = wgpuInterface.callCallback.bind(wgpuInterface);
		wgpuInterface.callCallback = (callback, args) => {
			try { dispatchCallback(callback, args); }
			finally { scheduler.wake(); }
		};
		const canvas = root.document.getElementById(options.canvasId || "alicorn-canvas");
		if (!canvas) throw new Error("The page must contain the configured Alicorn canvas.");
		// The canvas can change size without the window doing so, for example when a
		// status line below it disappears. Without this the old frame is stretched
		// and pointer positions miss their targets.
		const canvasSize = () => {
			const rect = canvas.getBoundingClientRect();
			return rect.width + "x" + rect.height;
		};
		const resize = () => {
			exports.alicorn_browser_resize(context);
			scheduler.wake();
		};
		root.addEventListener("resize", resize);
		if (typeof root.ResizeObserver === "function") {
			let seen = canvasSize();
			const observer = new root.ResizeObserver(() => {
				const size = canvasSize();
				if (disposed || size === seen) return;
				resize();
				seen = canvasSize();
				// Resizing sets the canvas's width and height attributes. If that moved
				// its layout too, no CSS sizes this canvas, and observing would feed back.
				if (seen !== size) observer.disconnect();
			});
			observer.observe(canvas);
		}
		root.document.addEventListener("visibilitychange", () => scheduler.setVisible(!root.document.hidden));
		root.addEventListener("pagehide", event => {
			if (disposed) return;
			// A page entering the back/forward cache keeps its JS/WASM state alive.
			// Suspend demand-driven work, then resume the same WebGPU host on pageshow.
			if (event && event.persisted) {
				scheduler.setVisible(false);
				return;
			}
			if (exports.alicorn_browser_shutdown(context)) {
				disposed = true;
				scheduler.dispose();
			}
		});
		root.addEventListener("pageshow", () => {
			if (!disposed) scheduler.setVisible(!root.document.hidden);
		});
		const appearance = observeAppearance(root, (colorScheme, known, values, textScale) => {
			// An application built before this export existed keeps working.
			if (disposed || !exports.alicorn_browser_appearance) return;
			if (exports.alicorn_browser_appearance(colorScheme, known, values, textScale, context)) scheduler.wake();
		});
		root.addEventListener("error", event => {
			if (status) status.textContent = "Browser runtime error: " + String(event.message || event.error || "unknown error");
		}, { once: true });
		exports._start();
		// Device setup is asynchronous, so this arrives before the first description.
		appearance.report();
		scheduler.wake();
		return { instance, exports, scheduler };
	}

	root.AlicornWebGPUHost = { start };
})(globalThis);
