#!/usr/bin/env node
// Real-browser application-lifetime acceptance (#305) for tests/fixtures/web_lifetime.
//
//   for v in portable start_init stack_local; do sh tests/fixtures/web_lifetime/build.sh $v; done
//   node tools/test_web_lifetime.js [out/web_lifetime]
//
// Each case loads one built variant in headless Chromium, which runs the page's
// scenario.js against the shipped browser host (DOM events on the real canvas,
// the real pagehide handler, the host's own clipboard bridge) and reports
// window.__lifetime.result. No npm dependencies: Chrome is driven over the
// DevTools protocol. CHROME_BIN picks the browser; CHROME_ARGS adds flags.
// This is Chromium evidence only; Firefox, Safari and physical IME and
// permission prompts remain separate acceptance.

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const { spawn } = require('node:child_process');

const root = path.resolve(process.argv[2] || 'out/web_lifetime');
const CASES = [
	{ variant: 'portable', query: 'scenario=normal&clipboard=stub' },
	{ variant: 'start_init', query: 'scenario=normal&clipboard=stub' },
	{ variant: 'portable', query: 'scenario=init_failure&adapter=none' },
	{ variant: 'start_init', query: 'scenario=init_failure&adapter=none' },
	{ variant: 'stack_local', query: 'scenario=rejected' },
];

function chromeBinary() {
	const candidates = [
		process.env.CHROME_BIN,
		'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
		'/usr/bin/google-chrome', '/usr/bin/chromium', '/usr/bin/chromium-browser',
		'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
		'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
	];
	const found = candidates.find((candidate) => candidate && fs.existsSync(candidate));
	if (!found) throw new Error('No Chrome found; set CHROME_BIN');
	return found;
}

function serve(directory) {
	const types = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm' };
	const server = http.createServer((request, response) => {
		const relative = decodeURIComponent(new URL(request.url, 'http://x').pathname).replace(/^\/+/, '');
		const file = path.resolve(directory, relative);
		if (!file.startsWith(directory + path.sep)) { response.writeHead(403); response.end(); return; }
		fs.readFile(file, (error, data) => {
			if (error) { response.writeHead(404); response.end(); return; }
			response.writeHead(200, { 'content-type': types[path.extname(file)] || 'application/octet-stream' });
			response.end(data);
		});
	});
	return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

async function launch() {
	const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'alicorn-lifetime-'));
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
	socket.onmessage = (event) => {
		const message = JSON.parse(event.data);
		if (!message.id) return;
		const { resolve, reject, method } = pending.get(message.id);
		pending.delete(message.id);
		if (message.error) reject(new Error(`${method}: ${message.error.message}`));
		else resolve(message.result);
	};
	const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
		const id = ++next;
		const timer = setTimeout(() => { pending.delete(id); reject(new Error(`${method} gave no answer in 30s`)); }, 30000);
		pending.set(id, {
			resolve: (result) => { clearTimeout(timer); resolve(result); },
			reject: (error) => { clearTimeout(timer); reject(error); },
			method,
		});
		socket.send(JSON.stringify({ id, method, params, sessionId }));
	});
	return {
		send,
		close() {
			socket.close();
			chrome.kill();
			try { fs.rmSync(profile, { recursive: true, force: true }); } catch {}
		},
	};
}

async function runCase(browser, base, testCase) {
	const url = `${base}/${testCase.variant}/index.html?variant=${testCase.variant}&${testCase.query}`;
	const { targetId } = await browser.send('Target.createTarget', { url: 'about:blank' });
	const { sessionId } = await browser.send('Target.attachToTarget', { targetId, flatten: true });
	const send = (method, params) => browser.send(method, params, sessionId);
	try {
		await send('Runtime.enable');
		await send('Emulation.setFocusEmulationEnabled', { enabled: true });
		await send('Page.navigate', { url });
		const evaluate = async (expression) => {
			const result = await send('Runtime.evaluate', { expression, returnByValue: true });
			if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception?.description ?? expression);
			return result.result.value;
		};
		for (let attempt = 0; attempt < 400; attempt += 1) {
			const result = await evaluate('window.__lifetime && window.__lifetime.result ? JSON.stringify(window.__lifetime.result) : null').catch(() => null);
			if (result) return JSON.parse(result);
			await new Promise((resolve) => setTimeout(resolve, 100));
		}
		const state = await evaluate('JSON.stringify({status: document.getElementById("status")?.textContent, progress: window.__lifetime && window.__lifetime.progress})');
		return { passed: false, failures: [`no result within 40s: ${state}`], counters: null };
	} finally {
		await browser.send('Target.closeTarget', { targetId }).catch(() => {});
	}
}

(async () => {
	const server = await serve(root);
	const base = `http://127.0.0.1:${server.address().port}`;
	const browser = await launch();
	let failed = 0;
	try {
		for (const testCase of CASES) {
			const name = `${testCase.variant} ${testCase.query}`;
			const result = await runCase(browser, base, testCase);
			if (result.passed) {
				console.log(`[web-lifetime] PASS ${name}`);
			} else {
				failed += 1;
				console.log(`[web-lifetime] FAIL ${name}`);
				for (const failure of result.failures) console.log(`  - ${failure}`);
				if (result.counters) console.log(`  counters: ${JSON.stringify(result.counters)}`);
			}
		}
	} finally {
		browser.close();
		server.close();
	}
	console.log(failed === 0 ? '[web-lifetime] PASS all cases' : `[web-lifetime] ${failed} case(s) failed`);
	process.exit(failed === 0 ? 0 : 1);
})().catch((error) => { console.error(error); process.exit(1); });
