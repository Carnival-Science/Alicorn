#!/usr/bin/env node
// Real-browser keyboard-only acceptance (#308 trial 3) for tests/fixtures/web_keyboard.
//
//   sh tests/fixtures/web_keyboard/build.sh
//   node tools/test_web_keyboard.js [directory]
//
// Focus arrives with Tab, never with the pointer, so DOM focus is on a control in
// the accessibility tree. Neither the page nor the application has any browser
// code. Text editing in a Tab-focused field is covered in depth by
// `tools/test_web_text_editing.js --keyboard-focus`.
//
// This is Chromium evidence only. A screen reader and a physical input method
// remain separate acceptance.

'use strict';

const path = require('node:path');
const { launch, serve, sleep } = require('./web_test_browser.js');

const MOD = { alt: 1, control: 2, meta: 4, shift: 8 };
const KEYS = {
	Tab: 9, Enter: 13, Escape: 27, ' ': 32, End: 35, Home: 36,
	ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40, Backspace: 8,
};

const failures = [];
let checks = 0;
function expect(label, actual, expected) {
	checks += 1;
	if (actual !== expected) failures.push(`${label}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
}

async function openPage(browser, url) {
	const { targetId } = await browser.send('Target.createTarget', { url: 'about:blank' });
	const { sessionId } = await browser.send('Target.attachToTarget', { targetId, flatten: true });
	const send = (method, params) => browser.send(method, params, sessionId);
	await send('Runtime.enable');
	await send('Emulation.setFocusEmulationEnabled', { enabled: true });
	await send('Page.navigate', { url });
	const evaluate = async (expression) => {
		const result = await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
		if (result.exceptionDetails) throw new Error(result.exceptionDetails.exception?.description ?? expression);
		return result.result.value;
	};
	const tree = () => evaluate(`document.getElementById('alicorn-accessibility')?.textContent || ''`);
	for (let attempt = 0; !(await tree().catch(() => '')).includes('renders=['); attempt += 1) {
		if (attempt > 150) throw new Error(`fixture did not start: ${await evaluate(`document.getElementById('status')?.textContent`)}`);
		await sleep(200);
	}
	await sleep(400);
	const key = async (name, modifiers = 0) => {
		const base = { key: name, code: name === ' ' ? 'Space' : name, windowsVirtualKeyCode: KEYS[name], modifiers };
		// Enter and Space carry text, as a real keyboard's do.
		const text = name === 'Enter' ? { text: '\r' } : name === ' ' ? { text: ' ' } : {};
		await send('Input.dispatchKeyEvent', { type: text.text ? 'keyDown' : 'rawKeyDown', ...base, ...text });
		await send('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
		await sleep(120);
	};
	const type = async (text) => {
		for (const char of text) {
			await send('Input.dispatchKeyEvent', { type: 'keyDown', key: char, text: char });
			await send('Input.dispatchKeyEvent', { type: 'keyUp', key: char });
		}
		await sleep(200);
	};
	const value = async (name) => new RegExp(`${name}=\\[([^\\]]*)\\]`).exec(await tree())?.[1];
	const focused = () => evaluate(`(() => { const e = document.activeElement;
		if (e === document.body) return 'body';
		return e.id.startsWith('page-') || e.id === 'alicorn-canvas' || e.id === 'alicorn-text-input'
			? e.id : (e.getAttribute('aria-label') || e.textContent || e.id); })()`);
	const roles = (role) => evaluate(`document.querySelectorAll('#alicorn-accessibility [role=${role}]').length`);
	const click = async (x, y) => {
		for (const type of ['mouseMoved', 'mousePressed', 'mouseReleased']) {
			await send('Input.dispatchMouseEvent', { type, x, y, button: type === 'mouseMoved' ? 'none' : 'left', clickCount: 1 });
		}
		await sleep(150);
	};
	return { send, evaluate, key, type, value, focused, roles, click };
}

const ORDER = ['Name', 'Locked', 'Press', 'Check', 'Level', 'Mid', 'Options'];

async function order(page) {
	await page.evaluate(`document.getElementById('page-before').focus()`);
	for (const name of [...ORDER, 'page-after']) {
		await page.key('Tab');
		expect(`Tab reaches ${name}`, await page.focused(), name);
	}
	for (const name of [...[...ORDER].reverse(), 'page-before']) {
		await page.key('Tab', MOD.shift);
		expect(`Shift+Tab reaches ${name}`, await page.focused(), name);
	}
}

const tabTo = async (page, name) => {
	await page.evaluate(`document.getElementById('page-before').focus()`);
	for (let i = 0; i <= ORDER.indexOf(name); i += 1) await page.key('Tab');
	expect(`Tab to ${name}`, await page.focused(), name);
};

async function controls(page) {
	await tabTo(page, 'Name');
	await page.type('one two');
	expect('typing after Tab', await page.value('name'), 'one two');
	await page.key('Home');
	await page.type('X');
	expect('Home moves the caret', await page.value('name'), 'Xone two');
	expect('focus stays on the accessible field', await page.focused(), 'Name');
	expect('the accessible field shows the value', await page.evaluate('document.activeElement.value'), 'Xone two');
	expect('the accessible field shows the caret', await page.evaluate('document.activeElement.selectionStart'), 1);
	await page.key('Tab');
	await page.type('!');
	expect('an application can still refuse typing', await page.value('locked'), 'locked value');
	expect('a refused edit is not left in the accessible field', await page.evaluate('document.activeElement.value'), 'locked value');

	for (const [name, count] of [['Enter', '1'], [' ', '2']]) {
		await tabTo(page, 'Press');
		await page.key(name);
		expect(`${name === ' ' ? 'Space' : name} presses once`, await page.value('presses'), count);
		expect('focus stays on the button', await page.focused(), 'Press');
	}
	await page.evaluate('document.activeElement.click()');
	await sleep(200);
	expect('an assistive click presses once', await page.value('presses'), '3');

	await tabTo(page, 'Check');
	await page.key(' ');
	expect('Space toggles once', await page.value('checked'), 'true');
	expect('the accessible checkbox agrees', await page.evaluate('document.activeElement.checked'), true);
	await page.evaluate('document.activeElement.click()');
	await sleep(200);
	expect('an assistive click toggles once', await page.value('checked'), 'false');

	await tabTo(page, 'Level');
	await page.key('ArrowRight');
	expect('ArrowRight steps the slider once', await page.value('level'), '6');
	await page.key('End');
	expect('End sets the maximum', await page.value('level'), '10');

	await tabTo(page, 'Mid');
	await page.key('End');
	expect('End chooses the last option', await page.value('choice'), 'High');
	expect('focus follows the choice', await page.focused(), 'High');
	await page.key('Home');
	expect('Home chooses the first option', await page.value('choice'), 'Low');
	await page.key('ArrowRight');
	expect('ArrowRight moves one option', await page.value('choice'), 'Mid');
	await page.key('Tab');
	expect('Tab leaves the group', await page.focused(), 'Options');
	await page.key('Tab', MOD.shift);
	expect('Shift+Tab returns to the chosen option', await page.focused(), 'Mid');
}

async function overlays(page) {
	await tabTo(page, 'Options');
	await page.key('Enter');
	expect('Enter opens the menu', await page.roles('menuitem'), 2);
	await page.key('Escape');
	expect('Escape closes the menu', await page.roles('menuitem'), 0);
	expect('and returns to the opener', await page.focused(), 'Options');
	await page.key('Enter');
	await page.key('ArrowDown');
	await page.key('Enter');
	expect('arrows and Enter choose an item', await page.value('chosen'), 'rename');

	await page.key('Enter');
	await page.key('Enter');
	expect('a menu item opens the dialog', await page.roles('dialog'), 1);
	expect('focus moves into the dialog', await page.focused(), 'Cancel');
	for (const name of ['Confirm', 'Cancel', 'Confirm']) {
		await page.key('Tab');
		expect('Tab stays inside the dialog', await page.focused(), name);
	}
	await page.key('Escape');
	expect('Escape closes the dialog', await page.value('chosen'), 'escaped');
	expect('and returns to the opener', await page.focused(), 'Options');
	await page.key('Enter');
	await page.key('Enter');
	await page.key('Tab');
	await page.key('Enter');
	expect('Enter confirms once', await page.value('chosen'), 'confirmed');
	expect('the dialog is gone', await page.roles('dialog'), 0);
	expect('focus returns after confirming', await page.focused(), 'Options');
}

// What assistive technology does: it changes a control's value or selection, or
// clicks it, without any key event.
async function assistive(page) {
	const edit = (text) => page.evaluate(`(() => { const e = [...document.querySelectorAll('#alicorn-accessibility input')]
		.find((e) => e.getAttribute('aria-label') === 'Name'); e.focus(); e.value = ${JSON.stringify(text)};
		e.dispatchEvent(new InputEvent('input', { bubbles: true })); })()`).then(() => sleep(250));
	await edit('set 🐉 whole');
	expect('a value set directly is adopted', await page.value('name'), 'set 🐉 whole');
	await edit('set 🦊 whole');
	expect('a change inside a surrogate pair stays whole', await page.value('name'), 'set 🦊 whole');
	await edit('set whole');
	expect('a direct deletion is adopted', await page.value('name'), 'set whole');
	await page.evaluate('document.activeElement.setSelectionRange(4, 9)');
	await sleep(250);
	await page.type('up');
	expect('typing replaces a selection set directly', await page.value('name'), 'set up');
	await page.evaluate(`document.execCommand('insertText', false, '!')`);
	await sleep(250);
	expect('a browser editing command inserts once', await page.value('name'), 'set up!');
	await page.evaluate(`document.execCommand('undo')`);
	await sleep(250);
	expect("the browser's own undo uses the field's history", (await page.value('name')).includes('!'), false);

	await page.evaluate(`[...document.querySelectorAll('#alicorn-accessibility [role=option]')].find((e) => e.getAttribute('aria-label') === 'High').click()`);
	await sleep(250);
	expect('an option without a Tab stop can be chosen', await page.value('choice'), 'High');
	const slider = `document.querySelector('#alicorn-accessibility [role=slider]')`;
	await page.evaluate(`${slider}.value = '3'; ${slider}.dispatchEvent(new Event('input', { bubbles: true }))`);
	await sleep(250);
	expect('a slider value set directly is adopted', await page.value('level'), '3');
}

// A page may keep a key for itself, and applications written before the host
// handled these keys may still forward them to the canvas.
async function pageListeners(page) {
	await tabTo(page, 'Level');
	const level = await page.value('level');
	await page.evaluate(`window.__claim = (e) => { if (e.key === 'ArrowRight') e.preventDefault(); };
		window.addEventListener('keydown', window.__claim, true)`);
	await page.key('ArrowRight');
	expect('a key the page claimed is left alone', await page.value('level'), level);
	await page.evaluate(`window.removeEventListener('keydown', window.__claim, true);
		window.__forward = (e) => { const c = document.getElementById('alicorn-canvas');
			if (e.target !== c && !c.dispatchEvent(new KeyboardEvent('keydown', e))) e.preventDefault(); };
		window.addEventListener('keydown', window.__forward, true)`);
	await page.key('ArrowRight');
	expect('a forwarded key acts once', await page.value('level'), String(Number(level) + 1));
	await page.evaluate(`window.removeEventListener('keydown', window.__forward, true)`);
}

async function pointerThenKeyboard(page) {
	await page.evaluate(`document.getElementById('page-before').focus()`);
	const canvas = await page.evaluate(`(() => { const r = document.getElementById('alicorn-canvas').getBoundingClientRect(); return [r.left, r.top]; })()`);
	await page.click(canvas[0] + 600, canvas[1] + 67);
	await page.type('Y');
	expect('a clicked field edits as before', (await page.value('name')).includes('Y'), true);
	await page.key('Tab');
	expect('Tab after a click reaches the next control', await page.focused(), 'Locked');
	for (let i = 0; i < ORDER.length - 1; i += 1) await page.key('Tab');
	expect('Tab after a click can leave the application', await page.focused(), 'page-after');
	const renders = await page.value('renders');
	await sleep(1500);
	expect('idle after keyboard use', await page.value('renders'), renders);
}

(async () => {
	const server = await serve(path.resolve(process.argv[2] || 'out/web_keyboard'));
	const browser = await launch();
	try {
		const page = await openPage(browser, `http://127.0.0.1:${server.address().port}/index.html`);
		for (const part of [order, controls, overlays, assistive, pageListeners, pointerThenKeyboard]) await part(page);
	} catch (error) {
		failures.push(String(error.stack || error));
	} finally {
		browser.close();
		server.close();
	}
	if (browser.errors.length) failures.push('page errors: ' + browser.errors.join('\n'));
	for (const failure of failures) console.error(`FAIL ${failure}`);
	console.log(`[web-keyboard] ${failures.length ? `FAIL ${failures.length} of` : 'PASS'} ${checks} checks`);
	process.exit(failures.length ? 1 : 0);
})().catch((error) => { console.error(error); process.exit(1); });
