#!/usr/bin/env node
// browser_check.js FOLDER OUT_DIR [ACTIONS_JSON]: serve FOLDER, load it in Chrome with WebGPU,
// replay the actions, then write screenshot.png and report.json.
'use strict';
const fs = require('node:fs'), os = require('node:os'), path = require('node:path'), http = require('node:http');
const { spawn } = require('node:child_process');
const [folder, out, actionsText] = [path.resolve(process.argv[2]), path.resolve(process.argv[3]), process.argv[4] || '[]'];
const actions = JSON.parse(actionsText);
fs.mkdirSync(out, { recursive: true });
const types = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.css': 'text/css' };
const server = http.createServer((q, r) => {
	let rel = decodeURIComponent(new URL(q.url, 'http://x').pathname).replace(/^\/+/, '') || 'index.html';
	const file = path.resolve(folder, rel);
	if (!file.startsWith(folder + path.sep)) { r.writeHead(403); r.end(); return; }
	fs.readFile(file, (e, d) => { r.writeHead(e ? 404 : 200, { 'content-type': types[path.extname(file)] || 'application/octet-stream' }); r.end(e ? '' : d); });
});
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
(async () => {
	await new Promise((r) => server.listen(0, '127.0.0.1', r));
	const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'kiln-chrome-'));
	const chrome = spawn('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', ['--headless=new', '--remote-debugging-port=0',
		`--user-data-dir=${profile}`, '--enable-unsafe-webgpu', '--ignore-gpu-blocklist', '--no-first-run', 'about:blank'], { stdio: ['ignore', 'ignore', 'pipe'] });
	const report = { console: [], exceptions: [], missing: [], accessibility: [] };
	try {
		const endpoint = await new Promise((res, rej) => { let log = ''; chrome.stderr.on('data', (d) => { log += d; const m = /DevTools listening on (ws:\S+)/.exec(log); if (m) res(m[1]); }); chrome.on('exit', () => rej(new Error('Chrome exited'))); });
		const ws = new WebSocket(endpoint); await new Promise((r) => { ws.onopen = r; });
		let next = 0; const pending = new Map();
		ws.onmessage = (event) => {
			const m = JSON.parse(event.data);
			if (m.id) { const p = pending.get(m.id); pending.delete(m.id); m.error ? p[1](new Error(m.error.message)) : p[0](m.result); return; }
			if (m.method === 'Runtime.consoleAPICalled') report.console.push(m.params.type + ': ' + m.params.args.map((a) => a.value ?? a.description ?? '').join(' ').slice(0, 600));
			if (m.method === 'Runtime.exceptionThrown') report.exceptions.push((m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text).slice(0, 1200));
			if (m.method === 'Network.responseReceived' && m.params.response.status >= 400) report.missing.push(m.params.response.url);
		};
		const raw = (method, params = {}, sessionId) => new Promise((a, b) => { const id = ++next; pending.set(id, [a, b]); ws.send(JSON.stringify({ id, method, params, sessionId })); });
		const { targetId } = await raw('Target.createTarget', { url: 'about:blank' });
		const { sessionId } = await raw('Target.attachToTarget', { targetId, flatten: true });
		const send = (method, params) => raw(method, params, sessionId);
		for (const d of ['Runtime', 'Network', 'Page']) await send(d + '.enable');
		const size = actions.find((a) => a.size)?.size || [900, 820];
		await send('Emulation.setDeviceMetricsOverride', { width: size[0], height: size[1], deviceScaleFactor: 2, mobile: false });
		await send('Emulation.setFocusEmulationEnabled', { enabled: true });
		if (actions.some((a) => a.dark)) await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: 'dark' }] });
		await send('Page.navigate', { url: `http://127.0.0.1:${server.address().port}/index.html` });
		await sleep(5000);
		const tree = async () => (await send('Runtime.evaluate', { returnByValue: true, expression:
			`[...document.querySelectorAll('#alicorn-accessibility *')].map((e) => [e.getAttribute('role') || e.tagName.toLowerCase(), e.getAttribute('aria-label') || e.value || (e.children.length ? '' : e.textContent), e.getAttribute('aria-checked') || e.getAttribute('aria-selected') || e.getAttribute('aria-pressed') || ''].join(' | ')).filter((x) => x.replace(/[ |]/g, '').length > 0).slice(0, 200)` })).result.value;
		const mouse = (type, x, y, extra = {}) => send('Input.dispatchMouseEvent', { type, x, y, ...extra });
		const codes = { Escape: 27, Tab: 9, Enter: 13, Home: 36, End: 35, ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40, ' ': 32 };
		for (const a of actions) {
			if (a.click) { await mouse('mouseMoved', ...a.click); await mouse('mousePressed', ...a.click, { button: 'left', clickCount: 1 }); await mouse('mouseReleased', ...a.click, { button: 'left', clickCount: 1 }); }
			if (a.scroll) await mouse('mouseWheel', a.scroll[0], a.scroll[1], { deltaX: 0, deltaY: a.scroll[2] });
			if (a.key) for (const type of ['keyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type, key: a.key, code: a.key === ' ' ? 'Space' : a.key, windowsVirtualKeyCode: codes[a.key] || 0 });
			if (a.text) await send('Input.insertText', { text: a.text });
			await sleep(a.wait || 400);
			if (a.shot) fs.writeFileSync(path.join(out, path.basename(a.shot) + '.png'), Buffer.from((await send('Page.captureScreenshot')).data, 'base64'));
		}
		report.accessibility = await tree();
		fs.writeFileSync(path.join(out, 'screenshot.png'), Buffer.from((await send('Page.captureScreenshot')).data, 'base64'));
	} catch (error) { report.failure = String(error); } finally {
		fs.writeFileSync(path.join(out, 'report.json'), JSON.stringify(report, null, 2));
		console.log(JSON.stringify(report, null, 2));
		chrome.kill(); server.close(); setTimeout(() => { try { fs.rmSync(profile, { recursive: true, force: true }); } catch {} process.exit(0); }, 500);
	}
})();
