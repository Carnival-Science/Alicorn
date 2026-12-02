#!/usr/bin/env node

// Exercise the browser-hosted AliKit example through its real WebGPU surface
// and semantic DOM. This proves the shared Odin components build, render, and
// route browser semantic actions; it is not physical-GPU or AT evidence.

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const url = process.env.ALIKIT_WEBGPU_URL || 'http://127.0.0.1:8766/';
const outDir = path.resolve(process.env.OUT_DIR || 'out/webgpu-alikit-browser');
const lavapipeIcd = process.env.LAVAPIPE_ICD || '';
const timeoutMs = Number(process.env.ALIKIT_WEBGPU_TIMEOUT_MS || 60000);

const commonArgs = [
  '--no-sandbox', '--disable-gpu-sandbox', '--disable-dev-shm-usage',
  '--ignore-gpu-blocklist', '--enable-unsafe-webgpu', '--enable-unsafe-swiftshader',
  '--enable-features=Vulkan', '--disable-vulkan-surface',
];

function swiftshaderIcd() {
  const candidate = path.join(path.dirname(chromium.executablePath()), 'vk_swiftshader_icd.json');
  return fs.existsSync(candidate) ? candidate : '';
}

function profiles() {
  const result = [];
  if (lavapipeIcd) result.push({ name: 'lavapipe-vulkan', args: commonArgs, env: { VK_ICD_FILENAMES: lavapipeIcd } });
  const swiftshader = swiftshaderIcd();
  result.push({
    name: 'chromium-swiftshader-vulkan',
    args: [...commonArgs, '--use-vulkan=swiftshader'],
    env: swiftshader ? { VK_ICD_FILENAMES: swiftshader } : {},
  });
  result.push({
    name: 'chromium-angle-swiftshader',
    args: [...commonArgs, '--use-angle=swiftshader', '--use-webgpu-adapter=swiftshader'],
    env: swiftshader ? { VK_ICD_FILENAMES: swiftshader } : {},
  });
  const selected = process.env.ALIKIT_WEBGPU_PROFILE;
  if (selected) {
    const match = result.find(profile => profile.name === selected);
    if (!match) throw new Error(`unsupported ALIKIT_WEBGPU_PROFILE: ${selected}`);
    return [match];
  }
  return result;
}

async function clickSemantic(page, selector) {
  const locator = page.locator(selector).first();
  await locator.waitFor({ state: 'attached', timeout: timeoutMs });
  await locator.evaluate(element => { element.focus(); element.click(); });
}

async function runProfile(profile) {
  const browser = await chromium.launch({
    headless: true,
    args: profile.args,
    env: { ...process.env, ...profile.env },
  });
  const messages = [];
  let page = null;
  let phase = 'create page';
  try {
    page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
    page.setDefaultTimeout(timeoutMs);
    page.setDefaultNavigationTimeout(timeoutMs);
    page.on('pageerror', error => messages.push(`[pageerror] ${error.stack || error.message}`));
    page.on('console', message => {
      if (message.type() === 'error') messages.push(`[console.error] ${message.text()}`);
    });
    phase = 'load showcase';
    await page.goto(url, { waitUntil: 'load', timeout: timeoutMs });

    phase = 'wait for initial tab list';
    await page.locator('#alicorn-accessibility [role="tablist"][aria-label="Signal workspace view"]')
      .waitFor({ state: 'attached', timeout: timeoutMs });
    phase = 'wait for initial quality group';
    await page.locator('#alicorn-accessibility [role="radiogroup"][aria-label="Render quality"]')
      .waitFor({ state: 'attached', timeout: timeoutMs });
    const progress = page.locator('#alicorn-accessibility [role="progressbar"][aria-label="Mixdown render progress"]');
    phase = 'wait for initial progress';
    await progress.waitFor({ state: 'attached', timeout: timeoutMs });
    phase = 'wait for initial selected view';
    await page.waitForFunction(() => document.querySelector('#alicorn-accessibility')?.textContent.includes('Selected view: Waveform'));

    phase = 'activate Spectrum tab';
    const spectrum = page.getByRole('tab', { name: 'Spectrum' });
    await spectrum.waitFor({ state: 'attached', timeout: timeoutMs });
    await spectrum.evaluate(element => element.click());
    phase = 'wait for Spectrum selection';
    await page.waitForFunction(() => document.querySelector('#alicorn-accessibility')?.textContent.includes('Selected view: Spectrum'));

    phase = 'activate Studio quality';
    const studio = page.getByRole('radio', { name: 'Studio' });
    await studio.waitFor({ state: 'attached', timeout: timeoutMs });
    await studio.evaluate(element => element.click());
    phase = 'wait for Studio selection';
    await page.waitForFunction(() => document.querySelector('#alicorn-accessibility')?.textContent.includes('Selected quality: Studio'));

    phase = 'check initial progress value';
    await progress.waitFor({ state: 'attached', timeout: timeoutMs });
    const initialProgress = Number(await progress.getAttribute('aria-valuenow'));
    if (!Number.isFinite(initialProgress) || Math.abs(initialProgress - 58) > 1e-6) {
      throw new Error(`expected initial progress near 58, got ${initialProgress}`);
    }
    phase = 'set progress slider';
    const slider = page.locator('#alicorn-accessibility [role="slider"][aria-label="Progress value"]');
    await slider.evaluate(element => {
      element.value = '72';
      element.dispatchEvent(new Event('input', { bubbles: true }));
    });
    phase = 'wait for progress update';
    await page.waitForFunction(() => {
      const element = document.querySelector('#alicorn-accessibility [role="progressbar"][aria-label="Mixdown render progress"]');
      const value = Number(element?.getAttribute('aria-valuenow'));
      return Number.isFinite(value) && Math.abs(value - 72) <= 1e-6;
    });

    phase = 'wait for ready notice';
    const notice = '#alicorn-accessibility [role="status"][aria-label="Mixdown ready"]';
    await page.locator(notice).waitFor({ state: 'attached', timeout: timeoutMs });
    phase = 'dismiss notice';
    await clickSemantic(page, '#alicorn-accessibility [aria-label="Dismiss notice"]');
    phase = 'wait for dismissed notice';
    await page.waitForFunction(() => !document.querySelector('#alicorn-accessibility [role="status"][aria-label="Mixdown ready"]'));
    phase = 'restore notice';
    await clickSemantic(page, '#alicorn-accessibility [aria-label="Restore notice"]');
    phase = 'wait for restored notice';
    await page.locator(notice).waitFor({ state: 'attached', timeout: timeoutMs });

    phase = 'open export dialog';
    await clickSemantic(page, '#alicorn-accessibility [aria-label="Review export settings"]');
    const dialog = page.locator('#alicorn-accessibility [role="dialog"]');
    phase = 'wait for export dialog semantics';
    await dialog.waitFor({ state: 'attached', timeout: timeoutMs });
    phase = 'activate Save preset';
    await clickSemantic(page, '#alicorn-accessibility [aria-label="Save preset"]');
    phase = 'wait for saved preset status';
    await page.waitForFunction(() => document.querySelector('#alicorn-accessibility')?.textContent.includes('Export preset saved for this session.'));
    phase = 'wait for dialog dismissal';
    await page.waitForFunction(() => document.querySelector('#alicorn-accessibility [role="dialog"]') === null);
    phase = 'verify dialog focus restoration';
    const focusLabel = await page.evaluate(() => document.activeElement?.getAttribute('aria-label') || '');
    if (focusLabel !== 'Review export settings') {
      throw new Error(`dialog focus did not return to its opener; active element label=${focusLabel}`);
    }

    if (messages.length) throw new Error(messages.join('\n'));
    await page.screenshot({ path: path.join(outDir, `screenshot-${profile.name}.png`) });
    const state = await page.locator('#alicorn-accessibility').innerText();
    return { browser, profile: profile.name, state };
  } catch (error) {
    const details = [`[phase] ${phase}`];
    if (page) {
      try {
        details.push(`[accessibility text] ${(await page.locator('#alicorn-accessibility').innerText()).replace(/\s+/g, ' ').trim()}`);
        details.push(`[semantic nodes] ${JSON.stringify(await page.locator('#alicorn-accessibility [id]').evaluateAll(elements => elements.map(element => ({
          role: element.getAttribute('role'),
          label: element.getAttribute('aria-label'),
          text: (element.innerText || '').slice(0, 100),
        }))))}`);
        await page.screenshot({ path: path.join(outDir, `failure-${profile.name}.png`) });
      } catch (diagnosticError) {
        details.push(`[diagnostic capture failed] ${diagnosticError && diagnosticError.message || diagnosticError}`);
      }
    }
    await browser.close().catch(() => {});
    if (error && typeof error === 'object') error.browserDiagnostics = [...details, ...messages];
    throw error;
  }
}

async function main() {
  fs.mkdirSync(outDir, { recursive: true });
  const failures = [];
  for (const profile of profiles()) {
    process.stdout.write(`[webgpu-alikit] trying ${profile.name}\n`);
    try {
      const result = await runProfile(profile);
      fs.writeFileSync(path.join(outDir, 'result.txt'),
        `profile=${result.profile}\nurl=${url}\nsemantic_actions=segmented,radio,slider,notice,dialog\nstate=${result.state.replace(/\s+/g, ' ').trim()}\n`);
      process.stdout.write(`[webgpu-alikit] PASS via ${result.profile}\n`);
      await result.browser.close().catch(() => {});
      return 0;
    } catch (error) {
      const detail = error && error.stack || String(error);
      const browserDiagnostics = error && error.browserDiagnostics;
      const diagnostics = browserDiagnostics && browserDiagnostics.length ? `\n${browserDiagnostics.join('\n')}` : '';
      failures.push(`${profile.name}: ${detail}${diagnostics}`);
      process.stdout.write(`[webgpu-alikit] ${profile.name} failed: ${error && error.message || error}${diagnostics}\n`);
    }
  }
  fs.writeFileSync(path.join(outDir, 'failures.txt'), failures.join('\n\n') + '\n');
  process.stderr.write(`[webgpu-alikit] all Chromium profiles failed at ${url}\n`);
  return 1;
}

main().then(code => process.exit(code)).catch(error => {
  process.stderr.write(`[webgpu-alikit] fatal: ${error && error.stack || error}\n`);
  process.exit(2);
});
