// Draws Gather's icon ("Gathered round": five people round a fire, on night blue) and writes every
// icon file the app uses. Run after changing the drawing:
//
//   npm i --no-save playwright-core          (once; it drives an installed Chrome to make the PNGs)
//   node scripts/make-icons.mjs [path to Chrome]
//
// Writes app/src/lib/assets/favicon.svg (browser tab) and app/static/icons/*.png (Home Screen icons
// for Android and iPhone, and the one-colour status-bar badge for notifications).
import { writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { chromium } from 'playwright-core';

const ROOT = fileURLToPath(new URL('..', import.meta.url));
const CHROME = process.argv[2] ?? '/usr/bin/google-chrome';

const NIGHT = '#1b2647';
const PEOPLE = '#fff4e0';
const FLAME = '#f58a2a';
const CORE = '#ffd36b';

// On a 100×100 tile
const FLAME_D = 'M50 18c5 12 19 20 19 36a19 19 0 0 1-38 0c0-8 4-13 8-17 1 7 4 10 8 12-2-12 0-22 3-31z';
const CORE_D = 'M50 42c4 7 9 10 9 17a9 9 0 0 1-18 0c0-7 5-10 9-17z';
const FIRE_AT = 'translate(50 38) scale(.74) translate(-50 -42)';
const PEOPLE_AT = [[82, 60], [69.5, 76], [50, 82], [30.5, 76], [18, 60]];
const HEAD_R = 7.5;

/** The drawing, scaled by `scale` around its centre and nudged up so it sits optically centred. */
function glyph({ scale = 1, mono = false }) {
	const fire = mono
		? `<path transform="${FIRE_AT}" fill-rule="evenodd" fill="#fff" d="${FLAME_D} ${CORE_D}"/>` // core as a hole
		: `<g transform="${FIRE_AT}"><path fill="${FLAME}" d="${FLAME_D}"/><path fill="${CORE}" d="${CORE_D}"/></g>`;
	const people = PEOPLE_AT.map(([x, y]) => `<circle cx="${x}" cy="${y}" r="${HEAD_R}"/>`).join('');
	return `<g transform="translate(50 52) scale(${scale}) translate(-50 -55)">${fire}<g fill="${mono ? '#fff' : PEOPLE}">${people}</g></g>`;
}

function svg({ tile = 'rounded', scale = 1, mono = false } = {}) {
	const bg = tile === 'none' ? '' : `<rect width="100" height="100"${tile === 'rounded' ? ' rx="22"' : ''} fill="${NIGHT}"/>`;
	return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">${bg}${glyph({ scale, mono })}</svg>`;
}

writeFileSync(`${ROOT}app/src/lib/assets/favicon.svg`, svg() + '\n');

const browser = await chromium.launch({ executablePath: CHROME, headless: true });
const page = await browser.newPage();
async function png(name, size, opts) {
	await page.setViewportSize({ width: size, height: size });
	await page.setContent(`<html><body style="margin:0;background:transparent">${svg(opts).replace('<svg ', `<svg width="${size}" height="${size}" `)}</body></html>`);
	await page.screenshot({ path: `${ROOT}app/static/icons/${name}`, omitBackground: true });
}
await png('icon-192.png', 192, { tile: 'rounded' });
await png('icon-512.png', 512, { tile: 'rounded' });
await png('icon-maskable-512.png', 512, { tile: 'square', scale: 0.84 }); // inside Android's safe circle
await png('apple-touch-icon.png', 180, { tile: 'square', scale: 0.94 }); // iOS rounds the corners itself
await png('badge-96.png', 96, { tile: 'none', scale: 1.1, mono: true }); // status bar: white on transparent
await browser.close();
console.log('Icons written.');
