// Calendar feed for a parent link: GET /cal/<token>.ics
//
// A Cloudflare Pages Function (Cloudflare runs files under app/functions/ next to the static app).
// It asks the database for the link's schedule with the public key, the same way the page does,
// and turns it into a calendar parents can subscribe to. Uses the project's PUBLIC_SUPABASE_URL
// and PUBLIC_SUPABASE_PUBLISHABLE_KEY variables (Cloudflare → Settings → Variables and Secrets).
import { buildCalendar } from '../../src/lib/public/ics.ts';
import type { PublicSchedule } from '../../src/lib/public/schedule.ts';

type Env = { PUBLIC_SUPABASE_URL?: string; PUBLIC_SUPABASE_PUBLISHABLE_KEY?: string };
type Context = { request: Request; params: { token?: string | string[] }; env: Env };

const plain = (status: number, text: string) =>
	new Response(text, { status, headers: { 'Content-Type': 'text/plain; charset=utf-8', 'X-Robots-Tag': 'noindex' } });

export async function onRequestGet({ request, params, env }: Context): Promise<Response> {
	const raw = Array.isArray(params.token) ? params.token.join('/') : (params.token ?? '');
	const token = raw.replace(/\.ics$/i, '');
	if (!/^[A-Za-z0-9_-]{16,64}$/.test(token)) return plain(404, 'No calendar here.');
	if (!env.PUBLIC_SUPABASE_URL || !env.PUBLIC_SUPABASE_PUBLISHABLE_KEY) return plain(500, 'The calendar isn’t set up yet.');

	// The database clamps the range: 60 days back, a year ahead
	const res = await fetch(`${env.PUBLIC_SUPABASE_URL}/rest/v1/rpc/public_schedule`, {
		method: 'POST',
		headers: { apikey: env.PUBLIC_SUPABASE_PUBLISHABLE_KEY, 'Content-Type': 'application/json' },
		body: JSON.stringify({ p_token: token, p_from: '2000-01-01', p_to: '2100-01-01' })
	});
	if (!res.ok) return plain(502, 'The calendar couldn’t be loaded. Try again later.');
	const schedule = (await res.json()) as PublicSchedule | null;
	if (!schedule) return plain(404, 'This calendar link no longer works. Ask your leaders for the new one.');

	const origin = new URL(request.url).origin;
	return new Response(buildCalendar(schedule, `${origin}/p/${token}`), {
		headers: {
			'Content-Type': 'text/calendar; charset=utf-8',
			'Content-Disposition': `inline; filename="${schedule.title.replace(/[^A-Za-z0-9 -]/g, '')}.ics"`,
			'Cache-Control': 'public, max-age=900',
			'X-Robots-Tag': 'noindex'
		}
	});
}
