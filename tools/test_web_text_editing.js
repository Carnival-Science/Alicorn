#!/usr/bin/env node
// Real-browser Text_Field editing acceptance for tests/fixtures/web_text_editing.
//
//   sh tests/fixtures/web_text_editing/build.sh
//   node tools/test_web_text_editing.js [--keyboard-focus] [directory-or-url]
//
// --keyboard-focus reaches fields with Tab instead of a click, so DOM focus and
// every edit are in the accessibility tree's own field rather than the hidden text
// input. The same checks must pass; only those about the pointer are skipped.
//
// Chrome is driven over the DevTools protocol with no npm dependencies. Every
// action is a browser input event, and every assertion reads the application's
// own value from the accessibility tree, so the page's shipped host decides
// what each event means. The reported platform is overridden per run so the
// host's real detection selects macOS or Windows/Linux conventions.
//
// CHROME_BIN picks the browser; CHROME_ARGS adds space-separated flags.
// This is Chromium evidence only: physical IME, physical permission prompts and
// other engines remain separate acceptance.

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const http = require('node:http');
const { spawn } = require('node:child_process');

const MOD = { alt: 1, control: 2, meta: 4, shift: 8 };
const PLATFORMS = {
	mac: { platform: 'MacIntel', brand: 'macOS', primary: MOD.meta, word: MOD.alt },
	windows: { platform: 'Win32', brand: 'Windows', primary: MOD.control, word: MOD.control },
	linux: { platform: 'Linux x86_64', brand: 'Linux', primary: MOD.control, word: MOD.control },
};
const KEYS = {
	Tab: ['Tab', 9],
	Backspace: ['Backspace', 8], Delete: ['Delete', 46], ArrowLeft: ['ArrowLeft', 37],
	ArrowRight: ['ArrowRight', 39], End: ['End', 35], Home: ['Home', 36],
	a: ['KeyA', 65], c: ['KeyC', 67], v: ['KeyV', 86], x: ['KeyX', 88], y: ['KeyY', 89], z: ['KeyZ', 90],
	F10: ['F10', 121], Escape: ['Escape', 27], ArrowDown: ['ArrowDown', 40], Enter: ['Enter', 13],
};

// The fixture lays out two 600x32 fields at fixed positions.
const field = { left: 20, right: 620, y: 67, lockedY: 140 };
const button = { x: 90, y: 300 };

const keyboardFocus = process.argv.includes('--keyboard-focus');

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

async function launch() {
	const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'alicorn-text-'));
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
	const logs = [];
	socket.onmessage = (event) => {
		const message = JSON.parse(event.data);
		if (message.id) {
			const { resolve, reject, method } = pending.get(message.id);
			pending.delete(message.id);
			if (message.error) reject(new Error(`${method}: ${message.error.message}`));
			else resolve(message.result);
		} else if (message.method === 'Runtime.exceptionThrown') {
			logs.push(message.params.exceptionDetails.exception?.description ?? message.params.exceptionDetails.text);
		} else if (message.method === 'Runtime.consoleAPICalled' && message.params.type === 'error') {
			logs.push(message.params.args.map((arg) => arg.value ?? arg.description).join(' '));
		}
	};
	// A call that never answers must fail the run, not hang it.
	const send = (method, params = {}, sessionId) => new Promise((resolve, reject) => {
		const id = ++next;
		const timer = setTimeout(() => {
			pending.delete(id);
			const detail = params.expression || params.type || '';
			reject(new Error(`${method} ${String(detail).slice(0, 120)} gave no answer in 30s, after "${lastCheck}"`));
		}, 30000);
		pending.set(id, {
			resolve: (result) => { clearTimeout(timer); resolve(result); },
			reject: (error) => { clearTimeout(timer); reject(error); },
			method,
		});
		socket.send(JSON.stringify({ id, method, params, sessionId }));
	});
	return {
		send, logs,
		close() {
			socket.close();
			chrome.kill();
			try { fs.rmSync(profile, { recursive: true, force: true }); } catch {}
		},
	};
}

async function openPage(browser, url, platform) {
	const origin = new URL(url).origin;
	await browser.send('Browser.grantPermissions', { origin, permissions: ['clipboardReadWrite', 'clipboardSanitizedWrite'] });
	const { targetId } = await browser.send('Target.createTarget', { url: 'about:blank' });
	const { sessionId } = await browser.send('Target.attachToTarget', { targetId, flatten: true });
	const send = (method, params) => browser.send(method, params, sessionId);
	await send('Runtime.enable');
	await send('Emulation.setFocusEmulationEnabled', { enabled: true });
	const agent = (await browser.send('Browser.getVersion')).userAgent;
	await send('Emulation.setUserAgentOverride', {
		userAgent: agent,
		platform: platform.platform,
		userAgentMetadata: { platform: platform.brand, platformVersion: '', architecture: '', model: '', mobile: false },
	});
	await send('Page.navigate', { url });

	const evaluate = async (expression) => {
		const result = await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true, userGesture: true });
		if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception?.description ?? expression);
		return result.result.value;
	};
	for (let attempt = 0; ; attempt += 1) {
		const text = await evaluate(`document.getElementById('alicorn-accessibility')?.textContent || ''`).catch(() => '');
		if (text.includes('renders=[')) break;
		if (attempt > 150) {
			const status = await evaluate(`document.getElementById('status')?.textContent`);
			throw new Error(`fixture did not start: ${status}\n${browser.logs.join('\n')}`);
		}
		await sleep(200);
	}
	await sleep(300);

	const value = async (name) => {
		const text = await evaluate(`document.getElementById('alicorn-accessibility').textContent`);
		const match = new RegExp(`${name}=\\[([\\s\\S]*?)\\]`).exec(text);
		if (!match) throw new Error(`no ${name} in ${text}`);
		return match[1];
	};
	const key = async (name, modifiers = 0, commands) => {
		const [code, virtual] = KEYS[name];
		const base = { key: name, code, windowsVirtualKeyCode: virtual, modifiers };
		await send('Input.dispatchKeyEvent', { type: 'rawKeyDown', ...base, ...(commands ? { commands } : {}) });
		await send('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
		await sleep(80);
	};
	const type = async (text) => {
		for (const char of text) {
			const space = char === ' ' ? { code: 'Space', windowsVirtualKeyCode: 32 } : {};
			await send('Input.dispatchKeyEvent', { type: 'keyDown', key: char, text: char, ...space });
			await send('Input.dispatchKeyEvent', { type: 'keyUp', key: char, ...space });
		}
		await sleep(150);
	};
	const mouse = (kind, x, y, clickCount = 1) =>
		send('Input.dispatchMouseEvent', { type: kind, x, y, button: 'left', buttons: kind === 'mouseReleased' ? 0 : 1, clickCount });
	const click = async (x, y, times = 1) => {
		for (let n = 1; n <= times; n += 1) {
			await mouse('mousePressed', x, y, n);
			await mouse('mouseReleased', x, y, n);
		}
		await sleep(120);
	};
	// Replace the Name field's value by ordinary editing, leaving the caret at
	// its end. The pause keeps this click out of a later multi-click sequence.
	const enter = async (name) => {
		if (!keyboardFocus) { await click(field.right - 10, name === 'locked' ? field.lockedY : field.y); return; }
		// Step out of the application, then come back in with the keyboard.
		await evaluate(`window.alicornAccessibilityLeave('alicorn-accessibility', true)`);
		await key('Tab');
		if (name === 'locked') await key('Tab');
		else await key('End');
	};
	const reset = async (text) => {
		await sleep(600);
		await enter('name');
		await key('a', platform.primary);
		await key('Backspace');
		if (text) await type(text);
		await sleep(600);
	};
	return { send, evaluate, value, key, type, click, mouse, enter, reset, field, close: () => browser.send('Target.closeTarget', { targetId }) };
}

const failures = [];
let checks = 0;
let lastCheck = 'start';
function expect(label, actual, expected) {
	checks += 1;
	lastCheck = label;
	if (actual === expected) return;
	failures.push(`${label}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
}

async function pointerEditing(page, is, value) {
	// The first word starts at the field's left edge.
	const x = page.field.left + 20;
	await page.reset('alpha beta');
	await page.click(x, page.field.y, 2);
	await page.type('X');
	expect(is('double-click selects a word'), await value(), 'X beta');

	await page.reset('alpha beta');
	await page.click(x, page.field.y, 3);
	await page.type('X');
	expect(is('triple-click selects the line'), await value(), 'X');

	await page.reset('alpha beta gamma');
	await page.mouse('mousePressed', x, page.field.y, 1);
	await page.mouse('mouseReleased', x, page.field.y, 1);
	await page.mouse('mousePressed', x, page.field.y, 2);
	await page.mouse('mouseMoved', x + 55, page.field.y, 2);
	await page.mouse('mouseReleased', x + 55, page.field.y, 2);
	await sleep(120);
	await page.type('X');
	expect(is('double-click drag selects whole words'), await value(), 'X gamma');

	await page.reset('alpha beta');
	await page.click(x, page.field.y);
	await sleep(700);
	await page.click(x, page.field.y);
	await page.type('X');
	expect(is('slow clicks do not select'), (await value()).length, 'alpha beta'.length + 1);
}

async function editing(page, platform, name) {
	const is = (label) => `${name}: ${label}`;
	const value = () => page.value('name');
	const mac = name === 'mac';

	await page.reset('one two three');
	expect(is('typing'), await value(), 'one two three');
	await page.key('Backspace', platform.word);
	expect(is('delete word backward'), await value(), 'one two ');
	await page.key('ArrowLeft', platform.word);
	await page.type('X');
	expect(is('word left'), await value(), 'one Xtwo ');

	await page.reset('one two');
	await page.key('Backspace', MOD.meta);
	if (mac) expect(is('Command+Backspace deletes to line start'), await value(), '');
	else expect(is('Meta+Backspace is a plain delete'), await value(), 'one tw');

	await page.reset('one two');
	if (mac) await page.key('ArrowLeft', MOD.meta); else await page.key('Home');
	await page.type('X');
	expect(is('line start'), await value(), 'Xone two');

	await page.reset('one two');
	await page.key('a', platform.primary);
	await page.type('Z');
	expect(is('select all'), await value(), 'Z');

	await page.reset('one two');
	await page.key('ArrowLeft', platform.word | MOD.shift);
	await page.type('2');
	expect(is('Shift extends by word'), await value(), 'one 2');

	if (!keyboardFocus) await pointerEditing(page, is, value);

	// Grapheme clusters delete whole.
	await page.reset('');
	await page.send('Input.insertText', { text: 'a👨‍👩‍👧é' });
	await sleep(150);
	await page.key('Backspace');
	expect(is('combining mark deletes with its base'), await value(), 'a👨‍👩‍👧');
	await page.key('Backspace');
	expect(is('emoji sequence deletes whole'), await value(), 'a');

	// Composition owns editing keys until it commits.
	await page.reset('ab ');
	await page.send('Input.imeSetComposition', { text: 'にほ', selectionStart: 2, selectionEnd: 2 });
	await sleep(150);
	await page.key('Backspace', platform.word);
	expect(is('composition keeps the committed value'), await value(), 'ab ');
	await page.send('Input.insertText', { text: '日本' });
	await sleep(200);
	expect(is('composition commits once'), await value(), 'ab 日本');
}

async function clipboardChecks(page, platform, name) {
	const is = (label) => `${name}: ${label}`;
	const value = () => page.value('name');
	const read = () => page.evaluate('navigator.clipboard.readText()');
	const write = (text) => page.evaluate(`navigator.clipboard.writeText(${JSON.stringify(text)})`);
	// A real paste: the browser performs its own editing command.
	const paste = () => page.key('v', platform.primary, ['paste']);

	await write('untouched');
	await page.reset('copy me');
	await page.key('c', platform.primary);
	expect(is('copy without a selection'), await read(), 'untouched');
	await page.key('a', platform.primary);
	await page.key('c', platform.primary);
	await sleep(150);
	expect(is('copy'), await read(), 'copy me');
	expect(is('copy keeps the value'), await value(), 'copy me');
	await page.key('x', platform.primary);
	await sleep(150);
	expect(is('cut removes'), await value(), '');
	expect(is('cut writes'), await read(), 'copy me');

	await page.reset('AB');
	await page.key('ArrowLeft');
	await write('ü 👍\r\nsecond\n');
	await paste();
	await sleep(150);
	expect(is('paste is single-line UTF-8'), await value(), 'Aü 👍 secondB');

	await page.reset('replace me');
	await page.key('a', platform.primary);
	await write('done');
	await paste();
	await sleep(150);
	expect(is('paste replaces the selection once'), await value(), 'done');

	// Denied and late browser answers.
	await page.evaluate(`window.__write = navigator.clipboard.writeText.bind(navigator.clipboard);
		navigator.clipboard.writeText = () => Promise.reject(new DOMException('no', 'NotAllowedError'))`);
	await page.reset('keep me');
	await page.key('a', platform.primary);
	await page.key('x', platform.primary);
	await sleep(200);
	expect(is('denied cut keeps the text'), await value(), 'keep me');

	await page.evaluate(`navigator.clipboard.writeText = () => new Promise((resolve) => { window.__resolve = resolve })`);
	await page.key('a', platform.primary);
	await page.key('x', platform.primary);
	await page.type('typed');
	await page.evaluate('window.__resolve()');
	await sleep(200);
	expect(is('late cut does not touch newer text'), await value(), 'typed');

	await page.key('a', platform.primary);
	await page.key('x', platform.primary);
	await page.enter('locked'); // the other field
	await page.evaluate('window.__resolve()');
	await sleep(200);
	expect(is('cut is dropped after focus moves'), await value(), 'typed');
	await page.evaluate('navigator.clipboard.writeText = window.__write');

	// The asynchronous read an application (or a menu) performs.
	await write('read back ✓');
	await page.click(button.x, button.y);
	await sleep(300);
	// The fixture does not invalidate from the completion; any input redraws.
	await page.click(field.right - 10, field.y);
	await sleep(200);
	expect(is('application clipboard read completes'), await page.value('read'), 'read back ✓');
}

async function historyChecks(page, platform, name) {
	const is = (label) => `${name}: ${label}`;
	const value = () => page.value('name');
	const undo = () => page.key('z', platform.primary);
	const redo = () => (name === 'mac' ? page.key('z', platform.primary | MOD.shift) : page.key('y', platform.primary));

	await page.reset('');
	await page.type('one two');
	await undo();
	expect(is('undo removes the last word'), await value(), 'one');
	await redo();
	expect(is('redo restores it'), await value(), 'one two');

	// History survives a visit to another control.
	await sleep(700);
	await page.enter('locked');
	await sleep(700);
	await page.enter('name');
	await undo();
	expect(is('undo after returning to the field'), await value(), 'one');
	await redo();

	await page.key('a', platform.primary);
	await page.key('x', platform.primary);
	await sleep(150);
	await undo();
	expect(is('undo restores a cut'), await value(), 'one two');
}

// Where the default menu's items sit relative to the point it opened at.
const ITEM = { undo: 23, redo: 55, cut: 96, copy: 128, paste: 160, delete: 192, selectAll: 233 };

async function menuChecks(page, platform, name) {
	const is = (label) => `${name}: ${label}`;
	const value = () => page.value('name');
	const read = () => page.evaluate('navigator.clipboard.readText()');
	const write = (text) => page.evaluate(`navigator.clipboard.writeText(${JSON.stringify(text)})`);
	const items = () => page.evaluate(`[...document.querySelectorAll('#alicorn-accessibility [role=menuitem]')]
		.map((e) => e.getAttribute('aria-label') || e.textContent).join('|')`);
	await page.evaluate(`window.__native = []; document.addEventListener('contextmenu', (e) => window.__native.push(e.defaultPrevented))`);
	const at = { x: field.left + 300, y: field.y };
	const open = async () => {
		await sleep(600);
		await page.send('Input.dispatchMouseEvent', { type: 'mousePressed', ...at, button: 'right', buttons: 2, clickCount: 1 });
		await page.send('Input.dispatchMouseEvent', { type: 'mouseReleased', ...at, button: 'right', buttons: 0, clickCount: 1 });
		await sleep(300);
	};
	const choose = async (item) => { await page.click(at.x + 60, at.y + ITEM[item]); await sleep(300); };
	const all = 'Undo|Redo|Cut|Copy|Paste|Delete|Select All';

	await page.reset('menu text');
	await open();
	expect(is('right-click opens the editing menu'), await items(), all);
	expect(is("the page's own menu is suppressed"), await page.evaluate('window.__native.at(-1)'), true);
	await choose('selectAll');
	expect(is('choosing closes the menu'), await items(), '');
	await write('');
	await open();
	await choose('cut');
	expect(is('menu cut'), await value(), '');
	expect(is('menu cut writes the clipboard'), await read(), 'menu text');
	await open();
	await choose('paste');
	expect(is('menu paste'), await value(), 'menu text');
	await open();
	await choose('undo');
	expect(is('menu undo'), await value(), '');
	await open();
	await choose('redo');
	expect(is('menu redo'), await value(), 'menu text');
	await page.type('!');
	expect(is('typing resumes in the field after the menu'), (await value()).includes('!'), true);

	await page.evaluate(`window.__read = navigator.clipboard.readText.bind(navigator.clipboard);
		navigator.clipboard.readText = () => Promise.reject(new DOMException('no', 'NotAllowedError'))`);
	const before = await value();
	await open();
	await choose('paste');
	expect(is('refused menu paste changes nothing'), await value(), before);
	await page.evaluate('navigator.clipboard.readText = window.__read');

	await sleep(600);
	await page.click(field.right - 10, field.y);
	await page.key('F10', MOD.shift);
	await sleep(300);
	expect(is('Shift+F10 opens the menu'), await items(), all);
	await page.key('Escape');
	await sleep(300);
	expect(is('Escape closes it'), await items(), '');

	await sleep(600);
	const held = name === 'mac';
	await page.send('Input.dispatchMouseEvent', { type: 'mousePressed', ...at, button: 'left', buttons: 1, clickCount: 1, modifiers: MOD.control });
	await page.send('Input.dispatchMouseEvent', { type: 'mouseReleased', ...at, button: 'left', buttons: 0, clickCount: 1, modifiers: MOD.control });
	await sleep(300);
	expect(is(held ? 'Control+click opens the menu' : 'Control+click is an ordinary click'), await items(), held ? all : '');
	if (held) await page.key('Escape');
}

async function ownershipChecks(page, platform, name) {
	const is = (label) => `${name}: ${label}`;
	await sleep(700);
	await page.enter('locked');
	await page.key('a', platform.primary);
	await page.key('x', platform.primary);
	await sleep(250);
	expect(is('application rejects a cut'), await page.value('locked'), 'locked value');
	await page.type('!');
	expect(is('application rejects typing'), await page.value('locked'), 'locked value');
	expect(is('focus stays on the text input'), await page.evaluate(keyboardFocus
		? `document.activeElement.getAttribute('aria-label')` : 'document.activeElement.id'),
		keyboardFocus ? 'Locked' : 'alicorn-text-input');
	if (keyboardFocus) {
		expect(is('the accessible field shows the accepted value'), await page.evaluate('document.activeElement.value'), 'locked value');
	}

	const renders = await page.value('renders');
	await sleep(1500);
	expect(is('idle after editing'), await page.value('renders'), renders);
}

async function main() {
	const target = process.argv.slice(2).find((argument) => argument !== '--keyboard-focus') || path.join(__dirname, '..', 'out', 'web_text_editing');
	const server = /^https?:/.test(target) ? null : await serve(path.resolve(target));
	const url = server ? `http://127.0.0.1:${server.address().port}/index.html` : target;
	const browser = await launch();
	try {
		for (const [name, platform] of Object.entries(PLATFORMS)) {
			const page = await openPage(browser, url, platform);
			await editing(page, platform, name);
			await clipboardChecks(page, platform, name);
			await historyChecks(page, platform, name);
			if (!keyboardFocus) await menuChecks(page, platform, name);
			await ownershipChecks(page, platform, name);
			await page.close();
		}
	} catch (error) {
		// Report what had already failed before the harness stopped.
		failures.push(String(error.stack || error));
	} finally {
		browser.close();
		server?.close();
	}
	if (browser.logs.length) failures.push('page errors:\n' + browser.logs.join('\n'));
	if (failures.length) {
		console.error(failures.join('\n'));
		console.error(`web text editing: FAIL (${failures.length} of ${checks})`);
		process.exit(1);
	}
	console.log(`web text editing${keyboardFocus ? ' after Tab' : ''}: PASS (${checks} checks on mac, windows and linux conventions)`);
	process.exit(0);
}

main().catch((error) => { console.error(error); process.exit(1); });
