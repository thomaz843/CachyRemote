// Builds the self-contained noVNC page used by WKWebView.
//
// noVNC is bundled to a single ES module and inlined into index.html, so the
// page needs no network access for its own code and works from file:// without
// module/CORS restrictions.
import { build } from 'esbuild';
import { readFile, writeFile, mkdir } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, '..');
const tmp = resolve(root, 'web/.build/novnc.bundle.mjs');
const out = resolve(root, 'App/Resources/web/index.html');

await mkdir(dirname(tmp), { recursive: true });
await build({
  entryPoints: [resolve(here, 'entry.js')],
  bundle: true,
  minify: true,
  format: 'esm',
  target: ['safari16'],
  outfile: tmp,
  logLevel: 'warning'
});

const bundle = await readFile(tmp, 'utf8');
const template = await readFile(resolve(here, 'index.template.html'), 'utf8');
const marker = '/*__NOVNC_BUNDLE__*/';
if (!template.includes(marker)) {
  throw new Error('index.template.html is missing the bundle marker');
}
const html = template.replace(marker, bundle);
await mkdir(dirname(out), { recursive: true });
await writeFile(out, html);
console.log(`wrote ${out} (${(html.length / 1024).toFixed(0)} KB)`);
