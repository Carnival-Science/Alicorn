#!/usr/bin/env node

// Load the staged examples/15_webgpu_feasibility page in headless Chromium,
// wait for the fixture's asynchronous readback matrix, and save the console
// log plus a screenshot. Chromium's WebGPU adapter availability depends on the
// host Vulkan setup, so try the configured profiles in order and report which
// one produced the matrix. This is feasibility evidence, not a GPU benchmark.

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const url = process.env.WEBGPU_URL || 'http://127.0.0.1:8765/';
const outDir = path.resolve(process.env.OUT_DIR || 'out/webgpu-browser');
const lavapipeIcd = process.env.LAVAPIPE_ICD || '';
const profileTimeoutMs = Number(process.env.WEBGPU_PROFILE_TIMEOUT_MS || 150000);

const markers = [
  ['adapter', 'browser adapter classification'],
  ['readback-core', 'async RGBA8 readback core PASS'],
  ['readback-compositor', 'async RGBA8 readback compositor PASS'],
  ['readback-effects', 'async RGBA8 readback effects PASS'],
  ['readback-material', 'rounded accessibility-material readback PASS'],
  ['readback-issue248', 'retained issue248 effect readback PASS'],
  ['readback-issue248-parity', 'issue248_webgpu_composition_parity RESULT PASS'],
  ['readback-issue248-gradient-oracle', 'issue248 gradient shader interior analytic RESULT PASS'],
  ['readback-issue248-close-stop', 'issue248 close-stop sample-coordinate RESULT PASS'],
  ['controlled-text-readback', 'controlled text field GPU readback PASS'],
];

function chromiumDir() {
  return path.dirname(chromium.executablePath());
}

function bundledSwiftshaderIcd() {
  const candidate = path.join(chromiumDir(), 'vk_swiftshader_icd.json');
  return fs.existsSync(candidate) ? candidate : '';
}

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

function profiles() {
  const list = [];
  if (lavapipeIcd) {
    list.push({
      name: 'lavapipe-vulkan',
      args: commonArgs,
      env: { VK_ICD_FILENAMES: lavapipeIcd },
    });
  }
  const swiftshader = bundledSwiftshaderIcd();
  list.push({
    name: 'chromium-swiftshader-vulkan',
    args: [...commonArgs, '--use-vulkan=swiftshader'],
    env: swiftshader ? { VK_ICD_FILENAMES: swiftshader } : {},
  });
  list.push({
    name: 'chromium-angle-swiftshader',
    args: [...commonArgs, '--use-angle=swiftshader', '--use-webgpu-adapter=swiftshader'],
    env: swiftshader ? { VK_ICD_FILENAMES: swiftshader } : {},
  });
  return list;
}

function timestamp() {
  return new Date().toISOString();
}

async function canvasBrightPixelCount(page, png) {
  return page.evaluate(async encoded => {
    const binary = atob(encoded);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    const bitmap = await createImageBitmap(new Blob([bytes], { type: 'image/png' }));
    const sample = document.createElement('canvas');
    sample.width = bitmap.width;
    sample.height = bitmap.height;
    const context = sample.getContext('2d', { willReadFrequently: true });
    context.drawImage(bitmap, 0, 0);
    const pixels = context.getImageData(0, 0, bitmap.width, bitmap.height).data;
    let bright = 0;
    for (let i = 0; i < pixels.length; i += 4) {
      if (Math.max(pixels[i], pixels[i + 1], pixels[i + 2]) > 96) bright++;
    }
    bitmap.close();
    return { width: sample.width, height: sample.height, bright };
  }, png.toString('base64'));
}

async function exerciseResize(page, outDir, pageErrors, lines) {
  await page.waitForFunction(
    () => document.querySelector('#status')?.textContent.startsWith('Settled: demand-driven idle'),
    null,
    { timeout: 30000 },
  );

  const canvas = page.locator('#wgpu-canvas');
  const button = page.getByRole('button', { name: 'Resize surface' });
  const results = [];
  for (const direction of ['shrink', 'restore']) {
    const before = await page.evaluate(() => {
      const canvas = document.querySelector('#wgpu-canvas');
      const rect = canvas.getBoundingClientRect();
      const probe = window.__alicornWebGPUResizeProbe;
      if (!probe) throw new Error('WebGPU resize counters were not installed');
      return {
        width: rect.width,
        height: rect.height,
        queueSubmits: probe.queueSubmits,
        surfaceConfigures: probe.surfaceConfigures,
      };
    });

    await button.click();
    await page.waitForFunction(
      ({ before, direction }) => {
        const canvas = document.querySelector('#wgpu-canvas');
        const rect = canvas.getBoundingClientRect();
        const probe = window.__alicornWebGPUResizeProbe;
        const resized = direction === 'shrink'
          ? rect.width < before.width - 40
          : rect.width > before.width + 40;
        return resized && canvas.width > 0 && canvas.height > 0 &&
          probe.surfaceConfigures > before.surfaceConfigures &&
          probe.queueSubmits > before.queueSubmits;
      },
      { before, direction },
      { timeout: 15000 },
    );
    await page.waitForFunction(
      () => document.querySelector('#status')?.textContent.startsWith('Settled: demand-driven idle'),
      null,
      { timeout: 15000 },
    );

    const status = await page.textContent('#status');
    if (/Browser runtime error|Browser async error|WebGPU fixture failed|device was lost/.test(status || '')) {
      throw new Error(`Browser fixture failed after ${direction} resize: ${status}`);
    }
    if (pageErrors.length) throw new Error(`Browser page errors after ${direction} resize: ${pageErrors.join('\n')}`);
    const recentFailure = lines.slice(-12).find(line =>
      /uncaptured GPU error|scheduled frame failed|Browser runtime error|device lost/i.test(line),
    );
    if (recentFailure) throw new Error(`Browser/GPU error after ${direction} resize: ${recentFailure}`);

    const screenshot = await canvas.screenshot({ path: path.join(outDir, `canvas-${direction}-resize.png`) });
    const pixels = await canvasBrightPixelCount(page, screenshot);
    if (pixels.bright < 100) {
      throw new Error(`Canvas appears blank after ${direction} resize: ${pixels.bright} bright pixels in ${pixels.width}x${pixels.height}`);
    }
    results.push({ direction, width: pixels.width, height: pixels.height, brightPixels: pixels.bright });
    lines.push(`[webgpu-browser] canvas ${direction} resize PASS: ${pixels.width}x${pixels.height}, ${pixels.bright} bright pixels`);
  }
  return results;
}

async function runProfile(profile) {
  const lines = [];
  const seen = new Map();
  const pageErrors = [];
  const browser = await chromium.launch({
    headless: true,
    args: profile.args,
    env: { ...process.env, ...profile.env },
  });
  const started = Date.now();
  try {
    const context = await browser.newContext({ viewport: { width: 1280, height: 800 } });
    const page = await context.newPage();
    page.on('console', (message) => {
      const line = `[${message.type()}] ${message.text()}`;
      lines.push(line);
      const text = message.text();
      for (const [name, marker] of markers) {
        if (!seen.has(name) && text.includes(marker)) seen.set(name, line);
      }
    });
    page.on('pageerror', (error) => {
      const detail = error.stack || error.message;
      pageErrors.push(detail);
      lines.push(`[pageerror] ${detail}`);
    });
    await page.goto(url, { waitUntil: 'load', timeout: 60000 });

    const deadline = Date.now() + profileTimeoutMs;
    while (Date.now() < deadline) {
      const missing = markers.filter(([name]) => !seen.has(name));
      if (missing.length === 0) break;
      const status = await page.textContent('#status').catch(() => '');
      if (/Browser runtime error|Browser async error|WebGPU fixture failed|device was lost/.test(status || '')) {
        lines.push(`[status] ${status}`);
        break;
      }
      await page.waitForTimeout(500);
    }

    const missing = markers.filter(([name]) => !seen.has(name));
    const status = await page.textContent('#status').catch(() => '');
    const elapsedMs = Date.now() - started;
    return {
      profile: profile.name,
      args: profile.args,
      env: profile.env,
      elapsedMs,
      status: status || '',
      missing: missing.map(([name]) => name),
      adapter: seen.get('adapter') || '',
      lines,
      pageErrors,
      page,
      browser,
    };
  } catch (error) {
    await browser.close().catch(() => {});
    throw error;
  }
}

async function main() {
  fs.mkdirSync(outDir, { recursive: true });
  const attempts = [];
  for (const profile of profiles()) {
    process.stdout.write(`[webgpu-browser] trying ${profile.name}\n`);
    let result;
    try {
      result = await runProfile(profile);
      attempts.push({ profile: profile.name, missing: result.missing, status: result.status, elapsedMs: result.elapsedMs });

      const logPath = path.join(outDir, `console-${profile.name}.txt`);
      fs.writeFileSync(
        logPath,
        [
          `# Chromium WebGPU feasibility capture (${timestamp()})`,
          `# URL: ${url}`,
          `# Profile: ${profile.name}`,
          `# Args: ${profile.args.join(' ')}`,
          `# Env: ${JSON.stringify(profile.env)}`,
          `# Status: ${result.status}`,
          `# Elapsed: ${result.elapsedMs} ms`,
          `# Missing markers: ${result.missing.length === 0 ? '(none)' : result.missing.join(', ')}`,
          '',
          ...result.lines,
          '',
        ].join('\n'),
      );

      if (result.missing.length === 0) {
        const resizeStarted = Date.now();
        const lineCountBeforeResize = result.lines.length;
        const resizeResults = await exerciseResize(result.page, outDir, result.pageErrors, result.lines);
        const resizeElapsedMs = Date.now() - resizeStarted;
        result.elapsedMs += resizeElapsedMs;
        result.status = await result.page.textContent('#status') || result.status;
        fs.appendFileSync(
          logPath,
          [
            '',
            `# Resize/re-present checks (${resizeElapsedMs} ms)`,
            ...result.lines.slice(lineCountBeforeResize),
            '',
          ].join('\n'),
        );
        await result.page.screenshot({ path: path.join(outDir, `screenshot-${profile.name}.png`) });
        fs.writeFileSync(
          path.join(outDir, 'result.txt'),
          [
            `profile=${profile.name}`,
            `elapsed_ms=${result.elapsedMs}`,
            `resize_elapsed_ms=${resizeElapsedMs}`,
            `status=${result.status.replace(/\s+/g, ' ').trim()}`,
            `adapter=${result.adapter}`,
            ...markers.map(([name]) => `${name}=${seenLine(result.lines, name)}`),
            ...resizeResults.map(sample => `resize_${sample.direction}=PASS ${sample.width}x${sample.height} bright_pixels=${sample.brightPixels}`),
            'resize_surface_reconfigure=PASS',
            'resize_followup_queue_submission=PASS',
            'resize_canvas_nonblank=PASS',
            'physical_browser_gpu=NOT_TESTED',
            '',
          ].join('\n'),
        );
        process.stdout.write(`${result.adapter}\n`);
        process.stdout.write(`[webgpu-browser] PASS via ${profile.name} in ${result.elapsedMs} ms: readbacks and resize/re-present\n`);
        await result.browser.close().catch(() => {});
        result = null;
        return 0;
      }
      process.stdout.write(
        `[webgpu-browser] ${profile.name} missing: ${result.missing.join(', ')}; status=${result.status}\n`,
      );
      const diagnostics = result.lines.filter((line) =>
        /\[webgpu-feasibility\].*(device lost|uncaptured GPU error|async RGBA8 readback|issue248)/i.test(line),
      );
      if (diagnostics.length > 0) {
        process.stdout.write(`[webgpu-browser] ${profile.name} diagnostics:\n${diagnostics.join('\n')}\n`);
      }
      await result.page.screenshot({ path: path.join(outDir, `failed-${profile.name}.png`) });
      await result.page.close().catch(() => {});
    } catch (error) {
      attempts.push({ profile: profile.name, error: String(error && error.message || error) });
      process.stdout.write(`[webgpu-browser] ${profile.name} failed: ${error}\n`);
    } finally {
      if (result && result.browser) await result.browser.close().catch(() => {});
    }
  }
  fs.writeFileSync(path.join(outDir, 'attempts.json'), JSON.stringify(attempts, null, 2) + '\n');
  process.stderr.write(`[webgpu-browser] no profile completed the readback matrix at ${url}\n`);
  return 1;
}

function seenLine(lines, name) {
  const marker = markers.find(([markerName]) => markerName === name)[1];
  return lines.find((line) => line.includes(marker)) || '(missing)';
}

main().then((code) => process.exit(code)).catch((error) => {
  process.stderr.write(`[webgpu-browser] fatal: ${error && error.stack || error}\n`);
  process.exit(2);
});
