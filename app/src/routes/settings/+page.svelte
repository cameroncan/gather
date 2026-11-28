<script lang="ts">
	import '#lib/settings/settings.css';
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { auth } from '#lib/auth.svelte.ts';
	import { supabase } from '#lib/supabase.ts';
	import { errorMessage, loadAllGroups, type GroupInfo } from '#lib/groups.ts';
	import type { Community } from '#lib/settings/save.ts';
	import SaveIndicator from '#lib/SaveIndicator.svelte';
	import PeopleTab from '#lib/settings/PeopleTab.svelte';
	import GroupsTab from '#lib/settings/GroupsTab.svelte';
	import CalendarTab from '#lib/settings/CalendarTab.svelte';
	import YearTab from '#lib/settings/YearTab.svelte';
	import LinksTab from '#lib/settings/LinksTab.svelte';
	import NamesTab from '#lib/settings/NamesTab.svelte';

	type Tab = 'people' | 'groups' | 'dates' | 'year' | 'names' | 'links';
	const TABS: { id: Tab; label: string }[] = [
		{ id: 'people', label: 'People' },
		{ id: 'groups', label: 'Groups' },
		{ id: 'dates', label: 'No-meeting dates' },
		{ id: 'year', label: 'Program year' },
		{ id: 'names', label: 'Names' },
		{ id: 'links', label: 'Parent links' }
	];
	const tab = $derived.by((): Tab => {
		const t = page.url.searchParams.get('tab') as Tab | null;
		return TABS.some((x) => x.id === t) ? t! : 'people';
	});
	function go(t: Tab) {
		void goto(`/settings?tab=${t}`, { replace: true, reset: false });
	}

	let communities = $state<Community[]>([]);
	let groups = $state<GroupInfo[]>([]);
	let loadError = $state('');
	let ready = $state(false);

	async function loadShared() {
		const [c, g] = await Promise.all([
			supabase.from('communities').select('id, name, sort, has_sunday').order('sort'),
			loadAllGroups()
		]);
		if (c.error) throw c.error;
		communities = c.data ?? [];
		groups = g;
	}

	$effect(() => {
		if (!auth.person?.is_admin) return;
		loadShared()
			.then(() => (ready = true))
			.catch((e) => (loadError = errorMessage(e as Error)));
	});

	const refresh = () => void loadShared().catch(() => {});
</script>

<div class="settings-page">
	{#if !auth.person}
		<p class="muted">Sign in to continue.</p>
	{:else if !auth.person.is_admin}
		<p class="muted">Only admins can change settings. Ask an admin if something needs changing.</p>
	{:else}
		<div class="titleline">
			<h1>Settings</h1>
			<SaveIndicator />
		</div>
		<div class="tabs" role="tablist" aria-label="Settings">
			{#each TABS as t (t.id)}
				<button type="button" role="tab" aria-selected={t.id === tab} onclick={() => go(t.id)}>{t.label}</button>
			{/each}
		</div>
		<section role="tabpanel">
			{#if loadError}
				<p class="error" role="alert">{loadError}</p>
			{:else if !ready}
				<p class="muted">Loading…</p>
			{:else if tab === 'people'}
				<PeopleTab {groups} {communities} />
			{:else if tab === 'groups'}
				<GroupsTab {communities} onChanged={refresh} />
			{:else if tab === 'dates'}
				<CalendarTab {communities} onChanged={refresh} />
			{:else if tab === 'names'}
				<NamesTab />
			{:else if tab === 'links'}
				<LinksTab {communities} />
			{:else}
				<YearTab {communities} onChanged={refresh} />
			{/if}
		</section>
	{/if}
</div>

<style>
	:global(body .shell:has(.settings-page)) {
		max-width: 980px;
	}
	.settings-page {
		display: grid;
		gap: 14px;
	}
	.titleline {
		display: flex;
		align-items: baseline;
		gap: 12px;
		flex-wrap: wrap;
	}
	.tabs {
		display: flex;
		gap: 2px;
		border-bottom: 1px solid var(--line);
		overflow-x: auto;
		scrollbar-width: none;
	}
	.tabs::-webkit-scrollbar {
		display: none;
	}
	.tabs button {
		font: inherit;
		font-size: 0.95rem;
		padding: 8px 14px;
		border: 0;
		background: none;
		color: var(--muted);
		cursor: pointer;
		white-space: nowrap;
	}
	.tabs button[aria-selected='true'] {
		color: var(--fg);
		box-shadow: inset 0 -2px 0 var(--flame);
		font-weight: 600;
	}
	@media (max-width: 600px) {
		.tabs button {
			padding: 8px 10px;
		}
	}
</style>
