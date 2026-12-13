#!/usr/bin/env node
// Real-browser preference acceptance (#310) for tests/fixtures/web_appearance.
//
//   sh tests/fixtures/web_appearance/build.sh
//   node tools/test_web_appearance.js [directory]
//
// Chrome is driven over the DevTools protocol with no npm dependencies. Media
// preferences and font sizes change through the browser, never through page
// script, and every assertion reads what the application saw.
//
// CHROME_BIN picks the browser; CHROME_ARGS adds flags. SCREENSHOT_DIR saves one
// light and one dark capture. This is Chromium evidence only; other engines and
// the operating system's own settings remain separate acceptance.

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const { spawn } = require('node:child_process');

const root = path.resolve(process.argv[2] || 'out/web_appearance');
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function chromeBinary() {
	const candidates = [
		process.env.CHROME_BIN,
		'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
		'/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser',
	];
	const found = candidates.find((candidate) => candidate && fs.existsSync(candidate));
	if (!found) throw new Error('No Chrome found; set CHROME_BIN');
	return found;
}

function serve(directory) {
	const types = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm' };
	const server = http.createServer((request, response) => {
		const name = path.basename(new URL(request.url, 'http://x').pathname) || 'index.html';
		fs.readFile(path.join(directory, name), (error, data) => {
			if (error) { response.writeHead(404); response.end(); return; }
			response.writeHead(200, { 'content-type': types[path.extname(name)] || 'application/octet-stream' });
			response.end(data);
		});
	});
	return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

// preferences is written to the profile before launch, as Chrome's own settings
// page would have left it.
async function launch(preferences) {
	const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'alicorn-appearance-'));
	if (preferences) {
		fs.mkdirSync(path.join(profile, 'Default'));
		fs.writeFileSync(path.join(profile, 'Default', 'Preferences'), JSON.stringify(preferences));
	}
	const extra = (process.env.CHROME_ARGS || '').split(' ').filter(Boolean);
	const chrome = spawn(chromeBinary(), [
		'--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
		'--enable-unsafe-webgpu', '--ignore-gpu-blocklist', '--window-size=1000,700',
		'--no-first-run', ...extra, 'about:blank',
	], { stdio: ['ignore', 'ignore', 'pipe'] });
	const endpoint = await new Promise((resolve, reject) => {
		let log = '';
		chrome.stderr.on('data', (data) => {
			log += data;
			const match = /DevTools listening on (ws:\S+)/.exec(log);
			if (match) resolve(match[1]);
		});
		chrome.on('exit', () => reject(new Error('Chrome exited: ' + log.slice(-2000))));
	});
	const socket = new WebSocket(endpoint);
	await new Promise((resolve) => { socket.onopen = resolve; });
	let next = 0;
	const pending = new Map();
	const errors = [];
	socket.onmessage = (event) => {
		const message = JSON.parse(event.data);
		if (message.method === 'Runtime.exceptionThrown') {
			errors.push(message.params.exceptionDetails.exception?.description ?? message.params.exceptionDetails.text);
		}
		if (!message.id) return;
		const { resolve, reject, method, timer } = pending.get(message.id);
		pending.delete(message.id);
		clearTimeout(timer);
		if (message.error) reject(new Error(`${method}: ${message.error.message}`));
		else resolve(message.result);
	};
	const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
		const id = ++next;
		const timer = setTimeout(() => { pending.delete(id); reject(new Error(`${method} gave no answer in 30s`)); }, 30000);
		pending.set(id, { resolve, reject, method, timer });
		socket.send(JSON.stringify({ id, method, params, sessionId }));
	});
	return {
		send, errors,
		close() {
			socket.close();
			chrome.kill();
			try { fs.rmSync(profile, { recursive: true, force: true }); } catch {}
		},
	};
}

async function openPage(browser, url, media) {
	const { targetId } = await browser.send('Target.createTarget', { url: 'about:blank' });
	const { sessionId } = await browser.send('Target.attachToTarget', { targetId, flatten: true });
	const send = (method, params) => browser.send(method, params, sessionId);
	await send('Runtime.enable');
	await send('Page.enable');
	const setMedia = (features) => send('Emulation.setEmulatedMedia', {
		features: Object.entries(features).map(([name, value]) => ({ name, value })),
	});
	await setMedia(media);
	await send('Page.navigate', { url });
	const evaluate = async (expression) => {
		const result = await send('Runtime.evaluate', { expression, returnByValue: true });
		if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception?.description ?? expression);
		return result.result.value;
	};
	const tree = () => evaluate(`document.getElementById('alicorn-accessibility')?.textContent || ''`);
	for (let attempt = 0; !(await tree().catch(() => '')).includes('renders=['); attempt += 1) {
		if (attempt > 150) {
			throw new Error(`fixture did not start: ${await evaluate(`document.getElementById('status')?.textContent`)}`);
		}
		await sleep(200);
	}
	await sleep(500);
	const value = async (name) => new RegExp(`${name}=\\[([^\\]]*)\\]`).exec(await tree())?.[1];
	const wait = async (name, expected) => {
		for (let attempt = 0; attempt < 50; attempt += 1) {
			if (await value(name) === expected) break;
			await sleep(100);
		}
		return value(name);
	};
	const capture = async (name) => {
		if (!process.env.SCREENSHOT_DIR) return;
		const { data } = await send('Page.captureScreenshot', { format: 'png' });
		fs.mkdirSync(process.env.SCREENSHOT_DIR, { recursive: true });
		fs.writeFileSync(path.join(process.env.SCREENSHOT_DIR, `${name}.png`), Buffer.from(data, 'base64'));
	};
	return { send, setMedia, evaluate, value, wait, capture };
}

const failures = [];
let checks = 0;
function expect(label, actual, expected) {
	checks += 1;
	if (actual !== expected) failures.push(`${label}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
}

async function livePreferences(url) {
	const browser = await launch();
	try {
		const dark = {
			'prefers-color-scheme': 'dark', 'prefers-reduced-motion': 'no-preference',
			'prefers-contrast': 'no-preference', 'prefers-reduced-transparency': 'no-preference',
		};
		const page = await openPage(browser, url, dark);
		expect('on_initialize sees the scheme', await page.value('initialized'), 'Dark');
		expect('first description sees the scheme', await page.value('first'), 'Dark');
		expect('browser fields are known, non-color is not', await page.value('known'), '7');
		expect('default text size, despite the page root size', await page.value('scale'), '1.00');
		expect('contrast off', await page.value('contrast'), 'false');
		// The status line collapses once the application is ready, so the canvas
		// grows without a window resize.
		expect('the canvas follows its own layout', await page.evaluate(`(() => {
			const canvas = document.getElementById('alicorn-canvas');
			return Math.abs(canvas.height - canvas.getBoundingClientRect().height * devicePixelRatio) < 1
				&& canvas.getBoundingClientRect().height === innerHeight;
		})()`), true);
		await page.capture('dark');

		const settled = await page.value('renders');
		await sleep(1500);
		expect('a settled page describes nothing', await page.value('renders'), settled);

		const step = async (label, change, name, expected) => {
			const before = Number(await page.value('renders'));
			Object.assign(dark, change);
			await page.setMedia(dark);
			expect(label, await page.wait(name, expected), expected);
			await sleep(300);
			expect(`${label}: one description`, Number(await page.value('renders')) - before, 1);
		};
		await step('live light', { 'prefers-color-scheme': 'light' }, 'scheme', 'Light');
		await page.capture('light');
		await step('live reduced motion', { 'prefers-reduced-motion': 'reduce' }, 'motion', 'true');
		await step('live contrast', { 'prefers-contrast': 'more' }, 'contrast', 'true');
		await step('live transparency', { 'prefers-reduced-transparency': 'reduce' }, 'transparency', 'true');
		await step('contrast back off', { 'prefers-contrast': 'no-preference' }, 'contrast', 'false');
		await step('forced colors count as contrast', { 'forced-colors': 'active' }, 'contrast', 'true');

		const before = Number(await page.value('renders'));
		await page.send('Page.setFontSizes', { fontSizes: { standard: 24 } });
		expect('live browser text size', await page.wait('scale', '1.50'), '1.50');
		await sleep(300);
		expect('live browser text size: one description', Number(await page.value('renders')) - before, 1);
		expect('other preferences survive a text size change', await page.value('motion'), 'true');

		await page.send('Emulation.setDeviceMetricsOverride', { width: 1000, height: 700, deviceScaleFactor: 2, mobile: false });
		await sleep(600);
		expect('device-pixel ratio changed', await page.evaluate('devicePixelRatio'), 2);
		expect('device-pixel ratio does not scale text', await page.value('scale'), '1.50');
		// The page's text-scale declaration adds the operating system's text size.
		const system = await page.send('Emulation.setEmulatedOSTextScale', { scale: 2 }).then(() => true, () => false);
		if (system) expect('system text size through the text-scale declaration', await page.wait('scale', '3.00'), '3.00');
		else console.log('[web-appearance] SKIP system text size: this browser cannot emulate it');
		expect('page errors', browser.errors.join('; '), '');
	} finally { browser.close(); }
}

// Browser settings chosen before the page opened: 24px text and 150% page zoom.
async function savedSettings(url) {
	const zoomLevel = Math.log(1.5) / Math.log(1.2);
	const browser = await launch({
		webkit: { webprefs: { default_font_size: 24 } },
		partition: { default_zoom_level: { x: zoomLevel } },
	});
	try {
		const page = await openPage(browser, url, { 'prefers-color-scheme': 'light' });
		const medium = await page.evaluate(`(() => { const probe = document.createElement('div');
			probe.style.cssText = 'font:medium sans-serif'; document.body.append(probe);
			const size = getComputedStyle(probe).fontSize; probe.remove(); return size; })()`);
		const zoom = await page.evaluate('outerWidth / innerWidth');
		if (medium !== '24px') {
			console.log(`[web-appearance] SKIP saved settings: this browser ignored the profile (text ${medium})`);
			return;
		}
		expect('saved page zoom applied', zoom.toFixed(1), '1.5');
		expect('saved browser text size, without the page zoom', await page.value('scale'), '1.50');
		console.log(`[web-appearance] saved settings: text ${medium}, page zoom ${zoom.toFixed(2)}`);
	} finally { browser.close(); }
}

(async () => {
	const server = await serve(root);
	const url = `http://127.0.0.1:${server.address().port}/index.html`;
	try {
		await livePreferences(url);
		await savedSettings(url);
	} finally { server.close(); }
	for (const failure of failures) console.error(`FAIL ${failure}`);
	console.log(`[web-appearance] ${failures.length ? 'FAIL' : 'PASS'} ${checks} checks`);
	process.exit(failures.length ? 1 : 0);
})().catch((error) => { console.error(error); process.exit(1); });
