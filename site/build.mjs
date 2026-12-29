// Bundles the page into dist/. --serve rebuilds on change at localhost:8124.
import { cp, mkdir, readFile, writeFile } from 'node:fs/promises';
import * as esbuild from 'esbuild';

await mkdir('dist', { recursive: true });
await cp('public', 'dist', { recursive: true, filter: (f) => !/\.(deps|map)$/.test(f) });
await cp('index.html', 'dist/index.html');
const stamp = Date.now().toString(36);
const options = {
  define: { BUILD: JSON.stringify(stamp) },
  entryPoints: { app: 'src/main.js', 'map-worker': 'node_modules/maplibre-gl/dist/maplibre-gl-worker.mjs' }, outdir: 'dist', bundle: true, minify: true, format: 'esm', target: 'es2022',
  loader: { '.woff2': 'file', '.svg': 'dataurl' }, assetNames: '[name]-[hash]', logLevel: 'info',
};
if (process.argv.includes('--serve')) {
  const c = await esbuild.context(options);
  await c.watch();
  await c.serve({ servedir: 'dist', port: 8124, host: '127.0.0.1' });
} else {
  await esbuild.build(options);
  // A new build must never be mixed with an old one still in someone's cache.
  const page = await readFile('dist/index.html', 'utf8');
  await writeFile('dist/index.html', page.replace('app.css', `app.css?${stamp}`).replace('app.js', `app.js?${stamp}`));
}
