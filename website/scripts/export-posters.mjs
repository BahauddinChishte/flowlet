// Renders every poster to PNG with headless Chrome.
// Usage: npm run build && npm run preview (in another terminal), then: node scripts/export-posters.mjs
import { execFileSync } from 'node:child_process';
import { mkdirSync, copyFileSync, existsSync, rmSync } from 'node:fs';

const chrome = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const origin = process.env.ORIGIN || 'http://localhost:4321';
const out = new URL('../posters/', import.meta.url).pathname;
mkdirSync(out, { recursive: true });

const slides = [...['1', '2', '3', '4', '5', '6'].map((s) => [s, 1080, 1350]), ['og', 1200, 630], ['launch', 1080, 1350], ['story', 1080, 1920]];
for (const [slide, w, h] of slides) {
  const name = { og: 'link-preview', launch: 'launch', story: 'launch-story' }[slide] ?? `slide-${slide}`;
  const file = `${out}flowlet-${name}.png`;
  rmSync(file, { force: true });
  execFileSync(chrome, [
    '--headless=new', '--disable-gpu', '--hide-scrollbars', `--window-size=${w},${h}`,
    `--screenshot=${file}`, `${origin}/posters/${slide}/`,
  ], { stdio: 'ignore' });
  if (!existsSync(file)) throw new Error(`Chrome didn't write ${file}. Is the preview server running at ${origin}?`);
  console.log('wrote', file);
}
// The link preview is also what social sites show for the website itself.
copyFileSync(`${out}flowlet-link-preview.png`, new URL('../public/og.png', import.meta.url).pathname);
console.log('updated public/og.png');
