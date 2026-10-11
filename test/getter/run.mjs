import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { chromium } from '../node_modules/playwright/index.mjs';

const bytes = await readFile(new URL('./_build/wasm-gc/release/build/dijdzv/websys-getter-tests/websys-getter-tests.wasm', import.meta.url));
const runtime = await readFile(new URL('./generated/runtime.mjs', import.meta.url), 'utf8');
const browser = await chromium.launch({ headless: true,
  executablePath: process.env.PLAYWRIGHT_CHROMIUM_EXECUTABLE_PATH || undefined });
try {
  const page = await browser.newPage();
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  const result = await page.evaluate(async ({ bytes, runtime }) => {
    const factory = new Function(runtime.replace('export function createImports', 'return function createImports'))();
    const { instance } = await WebAssembly.instantiate(new Uint8Array(bytes), factory(),
      { builtins: ['js-string'], importedStringConstants: '_' });
    const api = instance.exports;
    const blob = api.build_blob();
    const expected = [0, 1, 255, ...new TextEncoder().encode('日本語')];
    if (api.read_size(blob) !== 'ok:' + expected.length || String(new Uint8Array(await blob.arrayBuffer())) !== String(expected)) throw new Error('compound Blob constructor lost bytes/order');
    const url = api.create_url(blob);
    if (String(new Uint8Array(await (await fetch(url)).arrayBuffer())) !== String(expected)) throw new Error('static object URL lost Blob content');
    api.revoke_url(url);
    try { await fetch(url); throw new Error('revoked URL still fetched'); } catch (error) { if (error.message === 'revoked URL still fetched') throw error; }
    const view = new Uint8Array([1, 2, 3, 4]).subarray(1, 3);
    Object.defineProperty(view, 'length', { get() { throw new Error('mutable getter read'); } });
    if (api.bounded(view, 2) !== 'ok:2,3' || api.bounded(view, 1) !== 'large' || api.bounded(view, 0) !== 'large' || api.bounded(view, -1) !== 'invalid' || api.bounded(new Uint8Array(), 0) !== 'ok:' || api.bounded({}, 10) !== 'invalid') throw new Error('bounded view contract failed');
    const detached = new Uint8Array([1]); structuredClone(detached.buffer, { transfer: [detached.buffer] });
    if (api.bounded(detached, 10) !== 'invalid') throw new Error('detached view accepted');
    if (typeof SharedArrayBuffer !== 'undefined' && api.bounded(new Uint8Array(new SharedArrayBuffer(1)), 10) !== 'invalid') throw new Error('shared view accepted');
    if (api.bounded(new Uint8Array(new ArrayBuffer(1, { maxByteLength: 2 })), 10) !== 'invalid') throw new Error('resizable view accepted');
    const integerCases = [
      [0, 'ok:0', 'ok:0'], [-0, 'ok:0', 'ok:0'],
      [Number.MAX_SAFE_INTEGER, 'ok:9007199254740991', 'ok:9007199254740991'],
      [Number.MIN_SAFE_INTEGER, 'invalid', 'ok:-9007199254740991'],
      [-1, 'invalid', 'ok:-1'], [1.5, 'invalid', 'invalid'],
      [Number.MAX_SAFE_INTEGER + 1, 'invalid', 'invalid'],
      [Number.MIN_SAFE_INTEGER - 1, 'invalid', 'invalid'],
      [NaN, 'invalid', 'invalid'], [Infinity, 'invalid', 'invalid'],
      [-Infinity, 'invalid', 'invalid'], ['12', 'invalid', 'invalid'],
      [12n, 'invalid', 'invalid'], [null, 'invalid', 'invalid'],
      [undefined, 'invalid', 'invalid'], [true, 'invalid', 'invalid'],
      [{ valueOf() { throw new Error('must not coerce'); } }, 'invalid', 'invalid'],
    ];
    for (const [value, unsigned, signed] of integerCases) {
      let count = 0;
      if (api.read_size({ get size() { count++; return value; } }) !== unsigned ||
          api.read_integer({ get value() { count++; return value; } }) !== signed || count !== 2)
        throw new Error('integer conversion or single-read contract failed: ' + String(value));
    }
    if (api.read_size(new Blob([new Uint8Array([1, 2, 3])])) !== 'ok:3') throw new Error('real Blob size lost');
    if (api.read_size({ get size() { throw new TypeError('invalid size'); } }) !== 'invalid') throw new Error('integer declared error lost');
    if (api.read_integer({ get value() { throw new DOMException('denied', 'SecurityError'); } }) !== 'other:SecurityError') throw new Error('integer fallback lost');
    let reads = 0;
    const success = api.read_value({ get value() { reads++; return '日本語'; } });
    const denied = api.read_value({ get value() { reads++; throw new DOMException('denied', 'SecurityError'); } });
    const unexpected = api.read_value({ get value() { reads++; throw new TypeError('unexpected'); } });
    const empty = api.read_optional({ nullableValue: null });
    const optional = api.read_optional({ nullableValue: 'nullable 日本語' });
    const deniedOptional = api.read_optional({ get nullableValue() { reads++; throw new DOMException('denied', 'SecurityError'); } });
    const primitive = api.read_value({ get value() { reads++; throw 42; } });
    const recovered = api.read_value({ value: 'recovered' });
    let stored = 'previous', writes = 0, quota = true;
    const storage = {
      setItem(key, value) {
        if (key !== 'memo') throw new Error('wrong key');
        writes++;
        if (quota) throw new DOMException('full', 'QuotaExceededError');
        stored = value;
      },
      getItem() { return stored; },
    };
    const failedSave = api.save(storage, '日本語');
    if (failedSave !== 'quota' || stored !== 'previous' || writes !== 1) throw new Error('failed save changed storage');
    quota = false;
    if (api.save(storage, '日本語') !== 'saved' || api.load(storage) !== '日本語' || writes !== 2) throw new Error('retry failed');
    if (api.load({ getItem() { return null; } }) !== 'missing') throw new Error('nullable result lost');
    if (api.load({ getItem() { throw new DOMException('denied', 'SecurityError'); } }) !== 'denied') throw new Error('declared read failure lost');
    if (api.save({ setItem() { throw new TypeError('unexpected'); } }, 'value') !== 'other:TypeError') throw new Error('fallback lost');
    return { success, denied, unexpected, empty, optional, deniedOptional, primitive, recovered, reads };
  }, { bytes: [...bytes], runtime });
  assert.deepEqual(result, {
    success: 'ok:日本語', denied: 'denied', unexpected: 'other:TypeError', empty: 'none',
    optional: 'ok:nullable 日本語', deniedOptional: 'denied', primitive: 'other:', recovered: 'ok:recovered', reads: 5,
  });
  assert.deepEqual(errors, []);
  console.log('GETTER_METHOD_ERRORS_WASM_OK success denied fallback nullable single_call quota retry strict_i64_u64 blob_size');
} finally {
  await browser.close();
}
