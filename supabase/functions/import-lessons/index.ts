// Weekly lesson import. pg_cron calls this (public.request_lesson_import); it reads the published For
// the Strength of Youth lessons and hands them to public.import_lessons, which stores them and fills
// empty lesson slots. Safe to run any number of times.
//
// Needs the function secret LESSON_IMPORT_SECRET (the same value is in Vault as
// gather_lesson_import_secret). JWT checking is off for this function; the secret replaces it.
import { loadLessons } from './fsy.js';

function sameSecret(a: string, b: string) {
	if (a.length !== b.length) return false;
	let diff = 0;
	for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
	return diff === 0;
}

Deno.serve(async (req) => {
	const secret = Deno.env.get('LESSON_IMPORT_SECRET');
	if (!secret || !sameSecret(req.headers.get('x-import-secret') ?? '', secret)) {
		return new Response('Forbidden', { status: 403 });
	}
	const url = Deno.env.get('SUPABASE_URL');
	const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
	if (!url || !key) return Response.json({ error: 'SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY is missing' }, { status: 500 });

	try {
		const month = new Date().toLocaleDateString('en-CA', { timeZone: 'America/Chicago' }).slice(0, 7);
		const lessons = await loadLessons(month, (line: string) => console.log(line));
		if (!lessons.length) return Response.json({ lessons: 0, filled: 0 });

		const headers: Record<string, string> = { apikey: key, 'Content-Type': 'application/json' };
		if (!key.startsWith('sb_')) headers.Authorization = `Bearer ${key}`; // legacy JWT key
		const res = await fetch(`${url}/rest/v1/rpc/import_lessons`, {
			method: 'POST',
			headers,
			body: JSON.stringify({ p_rows: lessons })
		});
		if (!res.ok) throw new Error(`import_lessons: HTTP ${res.status} ${await res.text()}`);
		const filled = await res.json();
		console.log(`${lessons.length} lessons, ${filled} lesson slots updated`);
		return Response.json({ lessons: lessons.length, filled });
	} catch (e) {
		console.error(e);
		return Response.json({ error: String(e) }, { status: 500 });
	}
});
