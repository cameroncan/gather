<script lang="ts">
	// "Notifications on this phone": turns Web Push on or off for this device, so the announcer hears
	// the moment a message is ready. iPhones only allow it once Gather is on the Home Screen.
	import { onMount } from 'svelte';
	import { supabase } from '../supabase.ts';
	import { errorMessage } from '../groups.ts';
	import { currentEndpoint, isInstalled, isIos, pushSupported, turnOffPush, turnOnPush } from './push.ts';

	type Device = { id: string; endpoint: string; device: string | null; created_at: string };
	type Status = 'loading' | 'unsupported' | 'install' | 'blocked' | 'off' | 'on';

	let status = $state<Status>('loading');
	let endpoint = $state<string | null>(null);
	let devices = $state<Device[]>([]);
	let busy = $state(false);
	let message = $state<{ ok: boolean; text: string } | null>(null);

	async function loadDevices() {
		const { data } = await supabase.from('push_subscriptions').select('id, endpoint, device, created_at').order('created_at');
		devices = data ?? [];
	}

	// The layout has already refreshed this device's subscription (syncPush), so this only reads.
	async function refresh() {
		if (!pushSupported()) {
			status = isIos() && !isInstalled() ? 'install' : 'unsupported';
			return;
		}
		if (Notification.permission === 'denied') {
			status = 'blocked';
			return;
		}
		endpoint = await currentEndpoint();
		await loadDevices();
		status = endpoint && devices.some((d) => d.endpoint === endpoint) ? 'on' : 'off';
	}

	onMount(() => {
		refresh().catch((e) => {
			console.error(e);
			status = 'unsupported';
		});
	});

	async function turnOn() {
		busy = true;
		message = null;
		try {
			const permission = await turnOnPush();
			if (permission !== 'granted') {
				status = permission === 'denied' ? 'blocked' : 'off';
				return;
			}
			endpoint = await currentEndpoint();
			await loadDevices();
			status = 'on';
			message = { ok: true, text: 'Notifications are on for this device.' };
		} catch (e) {
			message = { ok: false, text: `Couldn’t turn them on: ${errorMessage(e as Error)}` };
		} finally {
			busy = false;
		}
	}

	async function turnOff() {
		busy = true;
		message = null;
		try {
			await turnOffPush();
			endpoint = null;
			await loadDevices();
			status = 'off';
		} catch (e) {
			message = { ok: false, text: errorMessage(e as Error) };
		} finally {
			busy = false;
		}
	}

	async function test() {
		busy = true;
		message = null;
		const { error } = await supabase.rpc('send_test_push');
		busy = false;
		message = error
			? { ok: false, text: errorMessage(error) }
			: { ok: true, text: 'Sent. It should arrive in a few seconds.' };
	}

	async function removeDevice(d: Device) {
		const { error } = await supabase.from('push_subscriptions').delete().eq('id', d.id);
		if (error) message = { ok: false, text: errorMessage(error) };
		await loadDevices();
	}

	const others = $derived(devices.filter((d) => d.endpoint !== endpoint));
</script>

<section class="push" aria-labelledby="push-title">
	<div class="text">
		<h2 id="push-title">Notifications on this {isIos() || /Android/.test(navigator.userAgent) ? 'phone' : 'device'}</h2>
		{#if status === 'loading'}
			<p class="muted small">Checking…</p>
		{:else if status === 'on'}
			<p class="small"><span class="on">● On.</span> You’ll get a notification here when an announcement is ready, as well as the email.</p>
		{:else if status === 'off'}
			<p class="small">Get a notification here the moment an announcement is ready to send, as well as the email.</p>
		{:else if status === 'install'}
			<p class="small">
				On iPhone, add Gather to your Home Screen first: tap <strong>Share</strong>, then
				<strong>Add to Home Screen</strong>. Open Gather from there and turn notifications on.
			</p>
		{:else if status === 'blocked'}
			<p class="small">
				Notifications are blocked for Gather in this browser. Allow them in the browser’s site settings
				(the icon next to the address), then come back.
			</p>
		{:else}
			<p class="muted small">This browser can’t show notifications. You’ll still get the emails.</p>
		{/if}
		{#if others.length}
			<p class="muted small devices">
				Also on:
				{#each others as d, i (d.id)}{i ? ', ' : ''}{d.device ?? 'another device'}
					<button class="link small" type="button" aria-label="Turn off for {d.device ?? 'that device'}" onclick={() => removeDevice(d)}>(turn off)</button>{/each}
			</p>
		{/if}
		{#if message}<p class="small" class:bad={!message.ok} role="status">{message.text}</p>{/if}
	</div>
	<div class="buttons">
		{#if status === 'off'}
			<button class="btn primary" type="button" disabled={busy} onclick={turnOn}>Turn on</button>
		{:else if status === 'on'}
			<button class="btn" type="button" disabled={busy} onclick={test}>Send a test</button>
			<button class="btn" type="button" disabled={busy} onclick={turnOff}>Turn off</button>
		{/if}
	</div>
</section>

<style>
	.push {
		background: var(--surface);
		border: 1px solid var(--line);
		border-radius: 12px;
		padding: 14px 16px;
		display: flex;
		flex-wrap: wrap;
		gap: 10px 16px;
		align-items: center;
		justify-content: space-between;
	}
	.text {
		display: grid;
		gap: 4px;
		flex: 1 1 20rem;
	}
	h2 {
		font-size: 1rem;
	}
	.small {
		font-size: 0.88rem;
	}
	.on {
		color: var(--good);
		font-weight: 600;
	}
	.bad {
		color: var(--bad);
	}
	.buttons {
		display: flex;
		gap: 8px;
	}
	.devices .link {
		font-size: 0.82rem;
	}
</style>
