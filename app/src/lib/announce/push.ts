// Web Push on this device: subscribing, saving the subscription, and keeping it alive.
//
// A browser can end a subscription on its own (it renews them, site data gets cleared, an iPhone
// Home Screen app is removed and added again). The push service then answers "410 Gone" and the
// server forgets the device, so notifications would silently stop. syncPush() runs whenever Gather
// opens: if notifications are allowed here, it makes sure there is a live subscription and that the
// server has it. Turning notifications off on this device is remembered, so they stay off.
import { PUBLIC_VAPID_KEY } from '$app/env/public';
import { supabase } from '../supabase.ts';
import { errorMessage } from '../groups.ts';

const OFF_KEY = 'gather-push-off';

export const pushSupported = () =>
	typeof window !== 'undefined' &&
	'serviceWorker' in navigator &&
	'PushManager' in window &&
	'Notification' in window &&
	!!PUBLIC_VAPID_KEY;

export const isIos = () =>
	/iPhone|iPad|iPod/.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);

export const isInstalled = () =>
	matchMedia('(display-mode: standalone)').matches || (navigator as Navigator & { standalone?: boolean }).standalone === true;

/** "iPhone", "Android", "Chrome on Mac", … */
export function deviceLabel(): string {
	const ua = navigator.userAgent;
	const os = /iPhone/.test(ua) ? 'iPhone' : /iPad/.test(ua) || isIos() ? 'iPad' : /Android/.test(ua) ? 'Android'
		: /Mac OS X/.test(ua) ? 'Mac' : /Windows/.test(ua) ? 'Windows' : /CrOS/.test(ua) ? 'Chromebook' : /Linux/.test(ua) ? 'Linux' : 'Device';
	if (os === 'iPhone' || os === 'iPad' || os === 'Android') return os;
	const browser = /Edg\//.test(ua) ? 'Edge' : /Firefox\//.test(ua) ? 'Firefox' : /Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : 'Browser';
	return `${browser} on ${os}`;
}

/** The VAPID key as bytes, as pushManager.subscribe wants it. */
function keyBytes(base64url: string): Uint8Array<ArrayBuffer> {
	const b64 = (base64url + '='.repeat((4 - (base64url.length % 4)) % 4)).replace(/-/g, '+').replace(/_/g, '/');
	const raw = atob(b64);
	const out = new Uint8Array(new ArrayBuffer(raw.length));
	for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
	return out;
}

function remember(off: boolean) {
	try {
		if (off) localStorage.setItem(OFF_KEY, '1');
		else localStorage.removeItem(OFF_KEY);
	} catch {
		// Private browsing: nothing to remember with
	}
}
function turnedOffHere(): boolean {
	try {
		return localStorage.getItem(OFF_KEY) === '1';
	} catch {
		return false;
	}
}

/** Saves this device's subscription for whoever is signed in (also moves it if someone else was). */
export async function saveSubscription(sub: PushSubscription) {
	const json = sub.toJSON();
	const { error } = await supabase.rpc('save_push_subscription', {
		p_endpoint: sub.endpoint,
		p_p256dh: json.keys?.p256dh ?? '',
		p_auth: json.keys?.auth ?? '',
		p_device: deviceLabel()
	});
	if (error) throw new Error(errorMessage(error));
}

/** The live subscription, making a new one if the browser dropped the old. Needs permission already. */
async function liveSubscription(): Promise<PushSubscription> {
	const reg = await navigator.serviceWorker.ready;
	return (
		(await reg.pushManager.getSubscription()) ??
		(await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: keyBytes(PUBLIC_VAPID_KEY) }))
	);
}

/** "Turn on": asks for permission if needed. Returns the permission the browser gave. */
export async function turnOnPush(): Promise<NotificationPermission> {
	const permission = await Notification.requestPermission();
	if (permission !== 'granted') return permission;
	await saveSubscription(await liveSubscription());
	remember(false);
	return permission;
}

/** "Turn off" on this device. */
export async function turnOffPush() {
	remember(true);
	const reg = await navigator.serviceWorker.ready;
	const sub = await reg.pushManager.getSubscription();
	if (sub) {
		await supabase.from('push_subscriptions').delete().eq('endpoint', sub.endpoint);
		await sub.unsubscribe();
	}
}

/** Is a subscription live on this device right now (and notifications allowed)? */
export async function currentEndpoint(): Promise<string | null> {
	if (!pushSupported() || Notification.permission !== 'granted') return null;
	const reg = await navigator.serviceWorker.ready;
	return (await reg.pushManager.getSubscription())?.endpoint ?? null;
}

/**
 * Keeps notifications working on this device without asking anything: only where they were allowed
 * before and not turned off here. Safe to call on every page load; failures are ignored (the
 * Announcements page shows the real state).
 */
export async function syncPush(): Promise<void> {
	if (!pushSupported() || Notification.permission !== 'granted' || turnedOffHere()) return;
	try {
		await saveSubscription(await liveSubscription());
	} catch (e) {
		console.warn('Couldn’t refresh notifications on this device', e);
	}
}
