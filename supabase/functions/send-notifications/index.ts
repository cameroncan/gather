// Delivers the notifications outbox: an email, and a push to each of the person's phones (Web Push),
// telling an announcer a message is ready to send.
// public.announce_tick() queues them and calls this function through public.request_notification_send().
// Safe to call any number of times: each email is claimed once and retried up to 5 times on failure.
//
// Function secrets:
//   NOTIFY_SECRET   same value as gather_notify_secret in Vault (JWT checking is off; this replaces it)
//   SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS, SMTP_FROM
//     Production: Resend (smtp.resend.com, port 465, user "resend", password = API key).
//     Locally: the Mailpit container ("inbucket", port 1025, no user).
//   VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT (https://gather.<domain>)
//     The key pair that signs pushes. Without them, only emails go out.
import { lookup } from 'node:dns/promises';
import nodemailer from 'npm:nodemailer@6.9.16';
import webpush from 'npm:web-push@3.6.7';

type Device = { endpoint: string; p256dh: string; auth: string };
type Notice = {
	id: number;
	email: string;
	name: string;
	subject: string;
	body: string;
	url: string | null;
	announcement_id: string | null;
	send_email: boolean;
	devices: Device[];
};

function sameSecret(a: string, b: string) {
	if (a.length !== b.length) return false;
	let diff = 0;
	for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
	return diff === 0;
}

function escapeHtml(s: string) {
	return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
}

/** What the email's button says, from where it leads. */
function buttonLabel(url: string) {
	if (/\/a\/[^/]+$/.test(url)) return 'Open the message';
	if (/\/login(\?|$)/.test(url)) return 'Sign in to Gather';
	return 'Open Gather';
}

/** The plain text, with the link turned into a big button. */
function html(n: Notice) {
	const paragraphs = n.body
		.split('\n\n')
		.map((p) => (n.url ? p.replace(n.url, '').replace(/:\s*$/, '.').trim() : p))
		.filter(Boolean)
		.map((p) => `<p style="margin:0 0 14px">${escapeHtml(p).replace(/\n/g, '<br>')}</p>`);
	const button = n.url
		? `<p style="margin:18px 0"><a href="${escapeHtml(n.url)}" style="background:#1b2647;color:#fff4e0;padding:12px 20px;border-radius:8px;text-decoration:none;font-weight:600;display:inline-block">${buttonLabel(n.url)}</a></p>`
		: '';
	const signoff = paragraphs.pop() ?? '';
	return `<div style="font-family:system-ui,-apple-system,'Segoe UI',Roboto,sans-serif;font-size:16px;line-height:1.5;color:#17212c;max-width:520px">${paragraphs.join('')}${button}${signoff}</div>`;
}

Deno.serve(async (req) => {
	const secret = Deno.env.get('NOTIFY_SECRET');
	if (!secret || !sameSecret(req.headers.get('x-notify-secret') ?? '', secret)) {
		return new Response('Forbidden', { status: 403 });
	}
	const url = Deno.env.get('SUPABASE_URL');
	const key = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
	const host = Deno.env.get('SMTP_HOST');
	const from = Deno.env.get('SMTP_FROM');
	if (!url || !key || !host || !from) {
		return Response.json({ error: 'SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, SMTP_HOST or SMTP_FROM is missing' }, { status: 500 });
	}

	const headers: Record<string, string> = { apikey: key, 'Content-Type': 'application/json' };
	if (!key.startsWith('sb_')) headers.Authorization = `Bearer ${key}`; // legacy JWT key
	const rpc = async (name: string, body: unknown) => {
		const res = await fetch(`${url}/rest/v1/rpc/${name}`, { method: 'POST', headers, body: JSON.stringify(body) });
		if (!res.ok) throw new Error(`${name}: HTTP ${res.status} ${await res.text()}`);
		return res.status === 204 ? null : res.json();
	};

	const port = Number(Deno.env.get('SMTP_PORT') ?? '465');
	const user = Deno.env.get('SMTP_USER');
	// nodemailer's own DNS lookup (resolve4) fails under Deno, so look the address up with the
	// system resolver and keep the name for TLS.
	const { address } = await lookup(host);
	const transport = nodemailer.createTransport({
		host: address,
		port,
		secure: port === 465,
		tls: { servername: host },
		auth: user ? { user, pass: Deno.env.get('SMTP_PASS') ?? '' } : undefined
	});

	const vapidPublic = Deno.env.get('VAPID_PUBLIC_KEY');
	const vapidPrivate = Deno.env.get('VAPID_PRIVATE_KEY');
	const canPush = !!(vapidPublic && vapidPrivate);
	if (canPush) webpush.setVapidDetails(Deno.env.get('VAPID_SUBJECT') ?? 'mailto:gather@localhost', vapidPublic, vapidPrivate);

	/** Pushes to each device; true if at least one took it. Devices that are gone are forgotten. */
	async function push(n: Notice): Promise<boolean> {
		if (!canPush || !n.devices.length) return false;
		const payload = JSON.stringify({
			title: n.subject,
			body: n.announcement_id ? 'Tap to check it and send it in WhatsApp.' : n.body,
			url: n.url,
			tag: n.announcement_id ?? `gather-${n.id}`
		});
		let delivered = false;
		for (const d of n.devices) {
			try {
				await webpush.sendNotification({ endpoint: d.endpoint, keys: { p256dh: d.p256dh, auth: d.auth } }, payload, {
					TTL: 6 * 60 * 60, // a phone that's off for longer gets the email instead
					urgency: 'high'
				});
				delivered = true;
				await rpc('push_result', { p_endpoint: d.endpoint, p_gone: false });
			} catch (e) {
				const status = (e as { statusCode?: number }).statusCode;
				console.error(`push for notification ${n.id} (HTTP ${status ?? '?'}):`, String(e).slice(0, 300));
				if (status === 404 || status === 410) await rpc('push_result', { p_endpoint: d.endpoint, p_gone: true });
			}
		}
		return delivered;
	}

	let sent = 0;
	let pushed = 0;
	let failed = 0;
	try {
		const notices = (await rpc('claim_notifications', { p_limit: 25 })) as Notice[];
		for (const n of notices) {
			try {
				const delivered = await push(n);
				if (delivered) pushed++;
				if (n.send_email) {
					await transport.sendMail({ from, to: { name: n.name, address: n.email }, subject: n.subject, text: n.body, html: html(n) });
				} else if (!delivered) {
					throw new Error(canPush ? 'No device took the push' : 'Push isn\'t set up (VAPID keys missing)');
				}
				await rpc('finish_notification', { p_id: n.id, p_error: null });
				sent++;
			} catch (e) {
				failed++;
				console.error(`notification ${n.id}:`, e);
				await rpc('finish_notification', { p_id: n.id, p_error: String(e).slice(0, 500) });
			}
		}
		console.log(`${sent} sent (${pushed} pushed), ${failed} failed`);
		return Response.json({ sent, pushed, failed });
	} catch (e) {
		console.error(e);
		return Response.json({ error: String(e), sent, failed }, { status: 500 });
	}
});
