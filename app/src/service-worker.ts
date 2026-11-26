/// <reference types="@sveltejs/kit" />
/// <reference no-default-lib="true"/>
/// <reference lib="esnext" />
/// <reference lib="webworker" />

// Gather's service worker only shows push notifications ("Youth reminder is ready to send") and
// opens the right page when one is tapped. It caches nothing: Gather always needs live data.

const sw = self as unknown as ServiceWorkerGlobalScope;

type Payload = { title?: string; body?: string; url?: string | null; tag?: string };

sw.addEventListener('install', () => {
	void sw.skipWaiting();
});

sw.addEventListener('activate', (event) => {
	event.waitUntil(sw.clients.claim());
});

sw.addEventListener('push', (event) => {
	let data: Payload = {};
	try {
		data = event.data?.json() ?? {};
	} catch {
		data = { body: event.data?.text() };
	}
	event.waitUntil(
		sw.registration.showNotification(data.title ?? 'Gather', {
			body: data.body ?? '',
			tag: data.tag,
			icon: '/icons/icon-192.png',
			badge: '/icons/badge-96.png',
			data: { url: data.url ?? '/announce' }
		})
	);
});

sw.addEventListener('notificationclick', (event) => {
	event.notification.close();
	const url = new URL((event.notification.data as { url?: string } | null)?.url ?? '/announce', sw.location.origin);
	event.waitUntil(
		(async () => {
			// Use an open Gather window if there is one, so the app doesn't pile up tabs
			if (url.origin === sw.location.origin) {
				const windows = await sw.clients.matchAll({ type: 'window', includeUncontrolled: true });
				for (const w of windows) {
					if (new URL(w.url).origin !== url.origin) continue;
					try {
						const focused = await w.focus();
						await focused.navigate(url.href); // only works for windows this worker controls
						return;
					} catch {
						break;
					}
				}
			}
			await sw.clients.openWindow(url.href);
		})()
	);
});
