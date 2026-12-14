// keyboard_journey.js WEB_DIR LABEL WIDTH HEIGHT TEXT_PX SCHEME [SHOT_DIR]
// The Kiln Desk brief, exercised in Chrome with the keyboard only. No pointer
// event is sent. State is read from the accessibility tree.
'use strict';
const fs = require('node:fs'), path = require('node:path');
const { launch, serve, sleep } = require('../../../../tools/web_test_browser.js');
const [dir, label, width, height, textPx, scheme, shots] = process.argv.slice(2);
const V = { Tab: 9, Enter: 13, Escape: 27, ' ': 32, End: 35, Home: 36, ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40, PageDown: 34 };
const failures = []; let checks = 0;
const expect = (what, actual, expected) => { checks += 1; if (JSON.stringify(actual) !== JSON.stringify(expected)) failures.push(`${what}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`); };
(async () => {
	const server = await serve(path.resolve(dir));
	const browser = await launch({ webkit: { webprefs: { default_font_size: Number(textPx) } } });
	try {
		const { targetId } = await browser.send('Target.createTarget', { url: 'about:blank' });
		const { sessionId } = await browser.send('Target.attachToTarget', { targetId, flatten: true });
		const send = (m, p) => browser.send(m, p, sessionId);
		await send('Runtime.enable');
		await send('Emulation.setFocusEmulationEnabled', { enabled: true });
		await send('Emulation.setDeviceMetricsOverride', { width: +width, height: +height, deviceScaleFactor: 2, mobile: false });
		const media = (value) => send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value }] });
		await media(scheme);
		await send('Page.navigate', { url: `http://127.0.0.1:${server.address().port}/index.html` });
		const ev = async (expression) => { const r = await send('Runtime.evaluate', { expression, returnByValue: true }); if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || expression); return r.result.value; };
		const all = (selector) => ev(`[...document.querySelectorAll('#alicorn-accessibility ${selector}')].map((e) => e.getAttribute('aria-label') || e.textContent)`);
		const text = () => ev(`document.getElementById('alicorn-accessibility')?.textContent || ''`);
		for (let i = 0; i < 60 && !(await text()).includes('Archive ready: 2500 firings'); i += 1) await sleep(150);
		expect('the archive becomes ready', (await text()).includes('Archive ready: 2500 firings'), true);
		expect('the free-tonight line is shown', (await text()).includes('The kiln is free tonight'), true);
		const key = async (k, modifiers = 0) => {
			const base = { key: k, code: k === ' ' ? 'Space' : k, windowsVirtualKeyCode: V[k], modifiers };
			const t = k === 'Enter' ? { text: '\r' } : k === ' ' ? { text: ' ' } : {};
			await send('Input.dispatchKeyEvent', { type: t.text ? 'keyDown' : 'rawKeyDown', ...base, ...t });
			await send('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
			await sleep(130);
		};
		const type = async (s) => { for (const c of s) { await send('Input.dispatchKeyEvent', { type: 'keyDown', key: c, text: c }); await send('Input.dispatchKeyEvent', { type: 'keyUp', key: c }); } await sleep(200); };
		const active = () => ev(`(() => { const e = document.activeElement; return e.getAttribute('aria-label') || e.tagName; })()`);
		const order = () => all('[role=checkbox]');
		const checked = async (name) => ev(`[...document.querySelectorAll('#alicorn-accessibility [role=checkbox]')].find((e) => e.getAttribute('aria-label') === ${JSON.stringify(name)})?.checked`);
		const priority = async () => /Priority: (none|Moon jar|Wall tiles|Celadon bowl|Tea set|Tall vase)/.exec(await text())?.[1];
		// Tab until a control is reached, as a person would; never longer than the app.
		const tabTo = async (name, modifiers = 0) => {
			for (let i = 0; i < 40; i += 1) { if (await active() === name) return; await key('Tab', modifiers); }
			throw new Error(`Tab never reached ${name}; focus is on ${await active()}`);
		};
		const shot = async (name) => { if (!shots) return; fs.mkdirSync(shots, { recursive: true }); fs.writeFileSync(path.join(shots, `${label}-${name}.png`), Buffer.from((await send('Page.captureScreenshot', { format: 'png' })).data, 'base64')); };

		await tabTo('Potter');
		await key('End');
		await type(' — José');
		expect('typing in Potter', await ev('document.activeElement.value'), 'Ana Müller — Studio 2 — José');
		await send('Input.imeSetComposition', { text: 'とう', selectionStart: 2, selectionEnd: 2 });
		await sleep(150);
		await send('Input.insertText', { text: '陶' });
		await sleep(250);
		expect('composed text', await ev('document.activeElement.value'), 'Ana Müller — Studio 2 — José陶');

		await key('Tab');
		expect('Tab reaches the chosen Cone option', await active(), 'Mid');
		const cone = () => ev(`[...document.querySelectorAll('#alicorn-accessibility [role=option]')].filter((e) => e.getAttribute('aria-selected') === 'true').map((e) => e.getAttribute('aria-label'))`);
		await key('End'); expect('End selects High', await cone(), ['High']);
		await key('Home'); expect('Home selects Low', await cone(), ['Low']);
		await key('ArrowRight'); expect('ArrowRight selects Mid', await cone(), ['Mid']);
		await key('Tab');
		expect('Tab leaves Cone', ['Low', 'Mid', 'High'].includes(await active()), false);

		expect('queue order', await order(), ['Moon jar', 'Wall tiles', 'Celadon bowl', 'Tea set', 'Tall vase']);
		await tabTo('Celadon bowl'); await key(' ');
		expect('Space glazes a piece once', await checked('Celadon bowl'), true);
		await tabTo('Move Celadon bowl up'); await key('Enter');
		expect('moving keeps the order and state', [await order(), await checked('Celadon bowl'), await checked('Wall tiles')],
			[['Moon jar', 'Celadon bowl', 'Wall tiles', 'Tea set', 'Tall vase'], true, false]);

		await tabTo('Options for Tea set'); await key('Enter');
		expect('the menu opens', await all('[role=menuitem]'), ['Mark as priority', 'Remove piece…']);
		await shot('menu');
		await media(scheme === 'light' ? 'dark' : 'light'); await sleep(300);
		expect('a live scheme change keeps the menu open', (await all('[role=menuitem]')).length, 2);
		await shot('menu-other-scheme');
		await media(scheme); await sleep(300);
		await key('Escape');
		expect('Escape closes the menu and returns focus', [await all('[role=menuitem]'), await active()], [[], 'Options for Tea set']);
		await key('Enter'); await key('Enter');
		expect('marking a priority', await priority(), 'Tea set');

		await tabTo('Options for Tea set'); await key('Enter'); await key('ArrowDown'); await key('Enter'); await sleep(250);
		expect('the confirmation opens', [(await all('[role=dialog]')).length, (await all('[role=button]')).filter((n) => n === 'Cancel' || n === 'Remove')], [1, ['Cancel', 'Remove']]);
		await shot('dialog');
		await key('Escape'); await sleep(200);
		expect('Escape cancels and returns focus', [(await all('[role=dialog]')).length, (await order()).length, await active()], [0, 5, 'Options for Tea set']);
		await key('Enter'); await key('ArrowDown'); await key('Enter'); await sleep(250);
		await tabTo('Remove'); await key('Enter'); await sleep(250);
		expect('the piece is removed', [await order(), await priority()], [['Moon jar', 'Celadon bowl', 'Wall tiles', 'Tall vase'], 'none']);
		await tabTo('Undo remove'); await key('Enter'); await sleep(250);
		expect('undo restores place and glaze', [await order(), await checked('Tea set'), (await all('[role=button]')).includes('Undo remove')],
			[['Moon jar', 'Celadon bowl', 'Wall tiles', 'Tea set', 'Tall vase'], true, false]);

		// Tab onward must leave the application for the page.
		let left = false;
		for (let i = 0; i < 40 && !left; i += 1) { await key('Tab'); left = await ev(`!document.getElementById('alicorn-accessibility').contains(document.activeElement) && document.activeElement.tagName !== 'CANVAS' && document.activeElement.tagName !== 'TEXTAREA'`); }
		expect('Tab leaves the application', left, true);
		expect('page errors', browser.errors, []);
		await shot('end');
	} catch (error) { failures.push(String(error.message || error)); } finally { browser.close(); server.close(); }
	for (const f of failures) console.log(`  FAIL ${f}`);
	console.log(`${label} ${width}x${height} ${textPx}px ${scheme}: ${failures.length ? 'FAIL' : 'PASS'} ${checks} checks`);
	process.exit(failures.length ? 1 : 0);
})();
