// Reads the youth Sunday lessons from the For the Strength of Youth guide ("FSY Sunday Lessons" in
// Gospel Library) and decides which Sunday each one belongs on. Plain JavaScript so it runs in both
// the Edge Function (weekly, automatic) and scripts/import-fsy-lessons.mjs (by hand, in Node).
//
// Placement, by Sunday of the month:
//   1st → Fast Sunday lesson (titled with the month's chapter), 2nd → second, 3rd → third,
//   4th → the Young Women / Aaronic Priesthood lessons. A 5th Sunday is left for leaders to fill.
// General Conference (the first Sunday of April and October) gets no lesson; the others stay put.

export const BASE = 'https://www.churchofjesuschrist.org/study/ftsoy';
const FIRST_MONTH = '2026-09'; // the guide's Sunday lessons began in September 2026
const MAX_MONTHS = 14;
const TITLE_MAX = 60;

/** Page text, or null when the page doesn't exist (a month that isn't published yet). The site
 * answers 401 rather than 404 for months it hasn't published. */
async function get(url) {
	const res = await fetch(url, { headers: { 'User-Agent': 'Mozilla/5.0 (compatible; Gather lesson import)' } });
	if (res.status === 404 || res.status === 401) return null;
	if (!res.ok) throw new Error(`${url}: HTTP ${res.status}`);
	return res.text();
}

const clean = (t) =>
	(t ?? '')
		.replace(/<[^>]+>/g, ' ')
		.replace(/&amp;/g, '&')
		.replace(/&#x27;|&#39;|&rsquo;/g, '’')
		.replace(/&quot;/g, '"')
		.replace(/&nbsp;/g, ' ')
		.replace(/\s+/g, ' ')
		.trim();
const ogTitle = (html) => clean(html.match(/property="og:title" content="([^"]*)"/)?.[1]);
const kicker = (html) => clean(html.match(/class="(?:kicker|title-number)[^"]*"[^>]*>([\s\S]*?)<\/p>/)?.[1]);
const clip = (t) => (t.length <= TITLE_MAX ? t : t.slice(0, TITLE_MAX - 1) + '…');

/** Which date each lesson number (1–4) goes on in a month; missing numbers get no date. */
export function lessonDates(year, month) {
	const sundays = [];
	for (let d = new Date(Date.UTC(year, month - 1, 1)); d.getUTCMonth() === month - 1; d.setUTCDate(d.getUTCDate() + 1)) {
		if (d.getUTCDay() === 0) sundays.push(d.toISOString().slice(0, 10));
	}
	const conference = month === 4 || month === 10 ? sundays[0] : null;
	const on = {};
	for (let n = 1; n <= 4; n++) {
		if (sundays[n - 1] && sundays[n - 1] !== conference) on[n] = sundays[n - 1];
	}
	return on;
}

/**
 * Every published lesson from `startMonth` ('YYYY-MM') on, stopping at the first month that isn't
 * published. Throws if a page fails to load or looks different than expected, so a partial read
 * never replaces good data.
 * @returns {Promise<{sunday: string, audience: string, title: string, url: string}[]>}
 */
export async function loadLessons(startMonth, log = () => {}) {
	let [year, month] = (startMonth > FIRST_MONTH ? startMonth : FIRST_MONTH).split('-').map(Number);
	const rows = [];
	for (let i = 0; i < MAX_MONTHS; i++) {
		const mm = String(month).padStart(2, '0');
		const dir = `${BASE}/${year}/${mm}/fsy-lessons`;
		const intro = await get(`${dir}/00-intro?lang=eng`);
		if (intro === null) {
			// Not published yet. The current month always is, so failing on it means the import is blocked.
			if (i === 0) throw new Error(`${dir}: couldn't read the current month. Is the site turning the import away?`);
			break;
		}
		const slugs = [
			...new Set([...intro.matchAll(new RegExp(`href="/study/ftsoy/${year}/${mm}/fsy-lessons/([^"?#]+)`, 'g'))].map((m) => m[1]))
		].filter((s) => /^0[1-4][ab]?-/.test(s));
		if (slugs.length < 5) throw new Error(`${year}-${mm}: expected 5 lessons, found ${slugs.length}. Has the page layout changed?`);
		const chapter = ogTitle(intro);
		const on = lessonDates(year, month);

		const pages = await Promise.all(
			slugs.map(async (slug) => {
				const n = Number(slug[1]);
				if (!on[n]) return null; // General Conference
				const url = `${dir}/${slug}?lang=eng`;
				const html = await get(url);
				if (html === null) throw new Error(`${url}: missing`);
				const title = ogTitle(html).replace(/^\d+\.\s*/, '');
				const who = kicker(html);
				const audience = /Young Women/i.test(who) ? 'young_women' : /Aaronic Priesthood/i.test(who) ? 'aaronic_priesthood' : 'all';
				if (n === 4 && audience === 'all') throw new Error(`${url}: can't tell whether this is for Young Women or quorums`);
				// Fast Sunday studies the chapter itself, so the chapter's name is the clearest title.
				const display = n === 1 && chapter ? chapter : title;
				if (!display) throw new Error(`${url}: no title`);
				return { sunday: on[n], audience, title: clip(display), url };
			})
		);
		const found = pages.filter(Boolean);
		rows.push(...found);
		log(`${year}-${mm}: ${chapter} (${found.length} lessons)`);
		month = month === 12 ? 1 : month + 1;
		if (month === 1) year++;
	}
	return rows;
}
