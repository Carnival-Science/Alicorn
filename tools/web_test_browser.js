// Shared by the real-browser tests: serve a folder and drive Chrome over the
// DevTools protocol, with no npm dependencies. CHROME_BIN picks the browser and
// CHROME_ARGS adds space-separated flags.

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const { spawn } = require('node:child_process');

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

module.exports = { launch, serve, sleep };
