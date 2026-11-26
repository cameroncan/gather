<script lang="ts">
	// The page's save status, shown next to its title so rows never change size to say "Saved".
	import { onDestroy } from 'svelte';
	import { saveStatus } from './plan/saveStatus.svelte.ts';

	let now = $state(Date.now());
	const timer = setInterval(() => (now = Date.now()), 15000);
	onDestroy(() => {
		clearInterval(timer);
		saveStatus.reset();
	});

	const status = $derived.by(() => {
		if (saveStatus.pending > 0) return { cls: 'busy', text: 'Saving…' };
		if (saveStatus.error) return { cls: 'bad', text: 'Not saved' };
		if (saveStatus.lastSaved) {
			const secs = Math.round((now - saveStatus.lastSaved) / 1000);
			return { cls: 'ok', text: secs < 60 ? 'All changes saved' : `Saved ${Math.round(secs / 60)} min ago` };
		}
		return { cls: '', text: 'Changes save automatically' };
	});
</script>

<span class="save {status.cls}" role="status" aria-live="polite">
	{#if status.cls === 'ok'}✓ {:else if status.cls === 'bad'}⚠ {/if}{status.text}
</span>

<style>
	.save {
		font-size: 0.82rem;
		color: var(--muted);
		white-space: nowrap;
	}
	.save.ok {
		color: var(--good);
	}
	.save.bad {
		color: var(--bad);
		font-weight: 600;
	}
</style>
