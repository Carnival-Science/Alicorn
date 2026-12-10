#!/usr/bin/env node

// Exercise the production browser text-input proxy through a real Chromium
// page. Composition events are synthetic: this validates Alicorn's DOM to
// Hosted_Runtime path, not an operating-system IME or candidate window.

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const url = process.env.ALICORN_WEBGPU_URL || 'http://127.0.0.1:8767/';
const outDir = path.resolve(process.env.OUT_DIR || 'out/webgpu-browser-input');
const resultPath = path.resolve(process.env.WEBGPU_RESULT || 'out/webgpu-browser/result.txt');
const lavapipeIcd = process.env.LAVAPIPE_ICD || '';
const commonArgs = [
  '--no-sandbox',
  '--disable-gpu-sandbox',
  '--disable-dev-shm-usage',
  '--ignore-gpu-blocklist',
  '--enable-unsafe-webgpu',
  '--enable-unsafe-swiftshader',
  '--enable-features=Vulkan',
  '--disable-vulkan-surface',
];

function selectedProfile() {
  const contents = fs.readFileSync(resultPath, 'utf8');
  const match = contents.match(/^profile=(.+)$/m);
  if (!match) throw new Error(`No browser profile recorded in ${resultPath}`);
  return match[1].trim();
}

function profileOptions(name) {
  if (name === 'lavapipe-vulkan') {
    if (!lavapipeIcd) throw new Error('The selected lavapipe profile has no ICD path');
    return { args: commonArgs, env: { VK_ICD_FILENAMES: lavapipeIcd } };
  }
  if (name === 'chromium-swiftshader-vulkan') {
    const icd = path.join(path.dirname(chromium.executablePath()), 'vk_swiftshader_icd.json');
    return {
      args: [...commonArgs, '--use-vulkan=swiftshader'],
      env: fs.existsSync(icd) ? { VK_ICD_FILENAMES: icd } : {},
    };
  }
  if (name === 'chromium-angle-swiftshader') {
    const icd = path.join(path.dirname(chromium.executablePath()), 'vk_swiftshader_icd.json');
    return {
      args: [...commonArgs, '--use-angle=swiftshader', '--use-webgpu-adapter=swiftshader'],
      env: fs.existsSync(icd) ? { VK_ICD_FILENAMES: icd } : {},
    };
  }
  throw new Error(`Unknown browser profile '${name}'`);
}

async function waitForValue(page, expected, description) {
  await page.waitForFunction(
    value => document.querySelector('#alicorn-accessibility [role="textbox"]')?.value === value,
    expected,
    { timeout: 10000 },
  ).catch(async error => {
    const actual = await page.locator('#alicorn-accessibility [role="textbox"]').inputValue().catch(() => null);
    throw new Error(`${description}: expected ${JSON.stringify(expected)}, observed ${JSON.stringify(actual)} (${error.message})`);
  });
}

async function expectStableValue(page, expected, description) {
  await page.waitForTimeout(120);
  const actual = await page.locator('#alicorn-accessibility [role="textbox"]').inputValue();
  if (actual !== expected) {
    throw new Error(`${description}: expected ${JSON.stringify(expected)}, observed ${JSON.stringify(actual)}`);
  }
}

async function dispatchComposition(page, text, { cancel = false, echoAfter = false } = {}) {
  await page.locator('#alicorn-text-input').evaluate((element, options) => {
    element.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true, data: '' }));
    element.value = options.text;
    element.setSelectionRange(element.value.length, element.value.length);
    element.dispatchEvent(new InputEvent('input', {
      bubbles: true,
      inputType: 'insertCompositionText',
      data: options.text,
      isComposing: true,
    }));
    if (options.cancel) {
      element.dispatchEvent(new KeyboardEvent('keydown', {
        bubbles: true,
        cancelable: true,
        key: 'Escape',
        code: 'Escape',
        isComposing: true,
      }));
    }
    element.dispatchEvent(new CompositionEvent('compositionend', {
      bubbles: true,
      data: options.text,
    }));
    if (options.echoAfter) {
      element.value = options.text;
      element.dispatchEvent(new InputEvent('input', {
        bubbles: true,
        inputType: 'insertText',
        data: options.text,
        isComposing: false,
      }));
    }
  }, { text, cancel, echoAfter });
}

async function main() {
  fs.mkdirSync(outDir, { recursive: true });
  const profile = selectedProfile();
  const options = profileOptions(profile);
  const browser = await chromium.launch({
    headless: true,
    args: options.args,
    env: { ...process.env, ...options.env },
  });
  const context = await browser.newContext({ viewport: { width: 1280, height: 800 } });
  const page = await context.newPage();
  const pageErrors = [];
  const consoleErrors = [];
  page.on('pageerror', error => pageErrors.push(error.stack || error.message));
  page.on('console', message => {
    if (message.type() === 'error') consoleErrors.push(message.text());
  });

  try {
    await context.grantPermissions(['clipboard-read', 'clipboard-write'], { origin: new URL(url).origin });
    await page.addInitScript(() => { window.__ALICORN_DEBUG_CLIPBOARD__ = true; });
    await page.goto(url, { waitUntil: 'load', timeout: 60000 });
    await page.waitForFunction(
      () => document.querySelector('#status')?.textContent.includes('WebGPU UI ready'),
      null,
      { timeout: 90000 },
    );
    await page.waitForFunction(
      () => {
        const field = document.querySelector('#alicorn-accessibility [role="textbox"]');
        return field && field.__alicornActions && field.__alicornActions.hasBounds;
      },
      null,
      { timeout: 15000 },
    );

    let lastSemanticClick = null;
    const clickSemanticButton = async label => {
      const point = await page.evaluate(buttonLabel => {
        const button = [...document.querySelectorAll('#alicorn-accessibility [role="button"]')]
          .find(element => element.getAttribute('aria-label') === buttonLabel ||
            element.textContent.trim() === buttonLabel);
        if (!button?.__alicornActions?.hasBounds) return null;
        const canvas = document.querySelector('#alicorn-canvas');
        const rect = canvas.getBoundingClientRect();
        const bounds = button.__alicornActions;
        return {
          x: rect.left + Number(bounds.boundsX) + Number(bounds.boundsWidth) / 2,
          y: rect.top + Number(bounds.boundsY) + Number(bounds.boundsHeight) / 2,
          canvas: { left: rect.left, top: rect.top, width: rect.width, height: rect.height,
            backingWidth: canvas.width, backingHeight: canvas.height, devicePixelRatio: window.devicePixelRatio },
          bounds: { x: bounds.boundsX, y: bounds.boundsY, width: bounds.boundsWidth, height: bounds.boundsHeight },
        };
      }, label);
      if (!point) throw new Error(`The browser accessibility tree did not expose button bounds for '${label}'`);
      lastSemanticClick = { label, ...point };
      await page.mouse.click(point.x, point.y);
    };

    await clickSemanticButton('Increment');
    await page.waitForFunction(
      () => [...(document.querySelector('#alicorn-accessibility')?.querySelectorAll('*') || [])]
        .some(element => element.textContent?.includes('Button activations: 1')),
      null,
      { timeout: 5000 },
    ).catch(async error => {
      const diagnostic = await page.evaluate(() => ({
        canvas: (() => {
          const canvas = document.querySelector('#alicorn-canvas');
          const rect = canvas.getBoundingClientRect();
          return { left: rect.left, top: rect.top, width: rect.width, height: rect.height,
            backingWidth: canvas.width, backingHeight: canvas.height, devicePixelRatio: window.devicePixelRatio };
        })(),
        buttons: [...(document.querySelector('#alicorn-accessibility')?.querySelectorAll('[role="button"]') || [])]
          .map(element => ({ label: element.getAttribute('aria-label'), bounds: element.__alicornActions })),
      }));
      throw new Error(`Semantic click did not activate Increment: ${JSON.stringify({ click: lastSemanticClick, diagnostic })} (${error.message})`);
    });

    // Issue #303: a procedure-owned container (ui.panel_begin/panel_end) must
    // lay out, expose its children to the semantic tree and react to input in
    // the browser exactly like a lexical panel.
    await page.waitForFunction(
      () => [...(document.querySelector('#alicorn-accessibility')?.querySelectorAll('*') || [])]
        .some(element => element.textContent?.includes('Explicit scope card')),
      null,
      { timeout: 5000 },
    );
    await clickSemanticButton('Toggle card detail');
    await page.waitForFunction(
      () => [...(document.querySelector('#alicorn-accessibility')?.querySelectorAll('*') || [])]
        .some(element => element.textContent?.includes('Card detail visible')),
      null,
      { timeout: 5000 },
    );
    await clickSemanticButton('Toggle card detail');
    await page.waitForFunction(
      () => ![...(document.querySelector('#alicorn-accessibility')?.querySelectorAll('*') || [])]
        .some(element => element.textContent?.includes('Card detail visible')),
      null,
      { timeout: 5000 },
    );

    const clipboardInput = 'Browser clipboard round trip ✓ 🐉';
    await page.evaluate(value => navigator.clipboard.writeText(value), clipboardInput);
    await page.evaluate(() => {
      const clipboard = navigator.clipboard;
      const originalReadText = clipboard.readText.bind(clipboard);
      const debug = { calls: [], permission: 'unknown' };
      window.__alicornClipboardSmokeDebug = debug;
      navigator.permissions.query({ name: 'clipboard-read' }).then(permission => {
        debug.permission = permission.state;
      }, error => {
        debug.permission = `${error.name}: ${error.message}`;
      });
      Object.defineProperty(clipboard, 'readText', {
        configurable: true,
        value() {
          const call = { userActivation: navigator.userActivation?.isActive === true, outcome: 'pending' };
          debug.calls.push(call);
          let pending;
          try {
            pending = originalReadText();
          } catch (error) {
            call.outcome = 'threw';
            call.error = `${error.name}: ${error.message}`;
            throw error;
          }
          return Promise.resolve(pending).then(value => {
            call.outcome = 'resolved';
            call.characters = String(value).length;
            return value;
          }, error => {
            call.outcome = 'rejected';
            call.error = `${error.name}: ${error.message}`;
            throw error;
          });
        },
      });
    });
    await clickSemanticButton('Read clipboard');
    const readStatusHandle = await page.waitForFunction(
      () => {
        const root = document.querySelector('#alicorn-accessibility');
        const values = [...(root?.querySelectorAll('*') || [])].flatMap(element => [
          element.getAttribute('aria-label') || '',
          element.textContent || '',
          'value' in element ? element.value : '',
        ]).join('\n');
        const outcomes = [
          'Clipboard read complete.',
          'Clipboard permission was denied by the browser.',
          'This browser does not support clipboard access here.',
          'Browser clipboard is unavailable in this context.',
          'Clipboard request cancelled during shutdown.',
          'Clipboard request failed.',
        ];
        return outcomes.find(outcome => values.includes(outcome)) || null;
      },
      null,
      { timeout: 10000 },
    ).catch(async error => {
      const diagnostic = await page.evaluate(() => ({
        snapshot: [...(document.querySelector('#alicorn-accessibility')?.querySelectorAll('*') || [])]
          .map(element => ({
            role: element.getAttribute('role'),
            label: element.getAttribute('aria-label'),
            text: element.textContent,
            value: 'value' in element ? element.value : undefined,
          })),
        clipboard: window.__alicornClipboardSmokeDebug || null,
        clipboardTrace: window.__alicornWebGPUClipboardTrace || [],
      }));
      throw new Error(`Clipboard read did not update the semantic tree: ${JSON.stringify({ click: lastSemanticClick, ...diagnostic, consoleErrors })} (${error.message})`);
    });
    const readStatus = await readStatusHandle.jsonValue();
    if (readStatus !== 'Clipboard read complete.') {
      throw new Error(`Clipboard read returned an application error: ${readStatus}`);
    }
    const wakeDelivered = await page.evaluate(() => [...(document.querySelector('#alicorn-accessibility')?.querySelectorAll('*') || [])]
      .some(element => /Application wake callbacks: [1-9]\d*/.test(element.textContent || '')));
    if (!wakeDelivered) throw new Error('Clipboard completion did not deliver an application wake');
    const readValueVisible = await page.evaluate(expected => {
      const root = document.querySelector('#alicorn-accessibility');
      return [...(root?.querySelectorAll('*') || [])].some(element =>
        element.getAttribute('aria-label')?.includes(expected) || element.textContent?.includes(expected) ||
        ('value' in element && element.value?.includes(expected)));
    }, `Clipboard: ${clipboardInput}`);
    if (!readValueVisible) throw new Error('Clipboard read completed but the Unicode value was not reflected in the semantic tree');

    await clickSemanticButton('Copy sample text');
    const writeStatusHandle = await page.waitForFunction(
      () => {
        const root = document.querySelector('#alicorn-accessibility');
        const values = [...(root?.querySelectorAll('*') || [])].flatMap(element => [
          element.getAttribute('aria-label') || '',
          element.textContent || '',
          'value' in element ? element.value : '',
        ]).join('\n');
        return values.includes('Clipboard write complete.') ? 'Clipboard write complete.' : null;
      },
      null,
      { timeout: 10000 },
    );
    const writeStatus = await writeStatusHandle.jsonValue();
    if (writeStatus !== 'Clipboard write complete.') throw new Error(`Clipboard write failed: ${writeStatus}`);
    const clipboardOutput = await page.evaluate(() => navigator.clipboard.readText());
    const expectedClipboardOutput = 'Alicorn browser clipboard sample';
    if (clipboardOutput !== expectedClipboardOutput) {
      throw new Error(`Clipboard write mismatch: expected ${JSON.stringify(expectedClipboardOutput)}, observed ${JSON.stringify(clipboardOutput)}`);
    }

    const target = await page.evaluate(() => {
      const canvas = document.querySelector('#alicorn-canvas');
      const field = document.querySelector('#alicorn-accessibility [role="textbox"]');
      const bounds = field.__alicornActions;
      const rect = canvas.getBoundingClientRect();
      return {
        x: rect.left + Number(bounds.boundsX) + Number(bounds.boundsWidth) - 4,
        y: rect.top + Number(bounds.boundsY) + Number(bounds.boundsHeight) / 2,
        value: field.value,
      };
    });
    if (!target.value) throw new Error('The browser example text field did not expose its initial value');
    await page.mouse.click(target.x, target.y);
    await page.waitForFunction(
      () => document.activeElement?.id === 'alicorn-text-input',
      null,
      { timeout: 5000 },
    );

    const ordinary = 'λ';
    await page.keyboard.insertText(ordinary);
    const afterOrdinary = target.value + ordinary;
    await waitForValue(page, afterOrdinary, 'Ordinary Unicode text did not reach the retained text field');
    await expectStableValue(page, afterOrdinary, 'Ordinary Unicode input did not remain committed');

    const preedit = '仮';
    await dispatchComposition(page, preedit, { cancel: true });
    await page.waitForFunction(
      () => document.querySelector('#alicorn-text-input')?.value === '',
      null,
      { timeout: 5000 },
    );
    await expectStableValue(page, afterOrdinary, 'Escape-canceled composition changed committed text');

    const committed = 'かな';
    await dispatchComposition(page, committed, { echoAfter: true });
    const expected = afterOrdinary + committed;
    await waitForValue(page, expected, 'Composition commit did not reach the retained text field');
    await expectStableValue(page, expected, 'Post-composition input echo duplicated committed text');
    await expectStableValue(page, expected, 'Post-composition input echo duplicated committed text');

    if (pageErrors.length) throw new Error(`Browser page errors: ${pageErrors.join('\n')}`);
    await page.screenshot({ path: path.join(outDir, 'composition.png') });
    fs.writeFileSync(path.join(outDir, 'result.txt'), [
      `profile=${profile}`,
      'ordinary_unicode_input=PASS',
      'cancel=PASS',
      'commit=PASS',
      'duplicate_echo_suppression=PASS',
      'clipboard_read_round_trip=PASS',
      'clipboard_write_round_trip=PASS',
      'physical_ime=NOT_TESTED',
      '',
    ].join('\n'));
    process.stdout.write(`[webgpu-browser-input] PASS via ${profile}: Unicode input, composition, clipboard read/write round trips\n`);
  } catch (error) {
    if (pageErrors.length) process.stderr.write(`[webgpu-browser-input] page errors:\n${pageErrors.join('\n')}\n`);
    await page.screenshot({ path: path.join(outDir, 'failed.png') }).catch(() => {});
    throw error;
  } finally {
    await context.close();
    await browser.close();
  }
}

main().catch(error => {
  process.stderr.write(`[webgpu-browser-input] FAIL: ${error.stack || error}\n`);
  process.exitCode = 1;
});
