<script lang="ts">
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { auth } from '#lib/auth.svelte.ts';
	import { supabase } from '#lib/supabase.ts';
	import { addDays, todayInWard } from '#lib/dates.ts';
	import { errorMessage, loadAllGroups, loadPlannableGroups, type GroupInfo } from '#lib/groups.ts';
	import { loadNamesByYear, yearOf } from '#lib/plan/names.ts';
	import SaveIndicator from '#lib/SaveIndicator.svelte';
	import type { Blackout, GroupSet, Location, Mode } from '#lib/plan/types.ts';
	import GatheringGrid from '#lib/plan/GatheringGrid.svelte';
	import AssignmentsGrid from '#lib/plan/AssignmentsGrid.svelte';

	const STEP_DAYS = 28; // "Plan 4 more weeks"
	const MAX_DAYS = 366; // the database allows planning up to a year ahead
	const from = todayInWard();
	let to = $state(addDays(from, 91)); // 13 weeks

	let groups = $state<GroupInfo[]>([]);
	let allGroups = $state<GroupInfo[]>([]);
	let groupSets = $state<GroupSet[]>([]);
	let locations = $state<Location[]>([]);
	let blackouts = $state<Blackout[]>([]);
	let names = $state<Map<number, string[]>>(new Map());
	let ready = $state(false);
	let loadError = $state('');
	let moreError = $state('');

	const selectedId = $derived(page.url.searchParams.get('group') ?? groups[0]?.id ?? null);
	const selected = $derived(groups.find((g) => g.id === selectedId) ?? groups[0] ?? null);

	const modes = $derived.by(() => {
		const list: { id: Mode; label: string }[] = [{ id: 'activity', label: 'Activities' }];
		if (selected?.community.has_sunday) list.push({ id: 'lesson', label: 'Lessons' }, { id: 'assignments', label: 'Assignments' });
		list.push({ id: 'oneoff', label: 'Events' });
		return list;
	});
	const mode = $derived.by((): Mode => {
		const m = page.url.searchParams.get('mode') as Mode | null;
		return modes.some((x) => x.id === m) ? m! : 'activity';
	});

	async function refreshNames() {
		const years = [...new Set([yearOf(from), yearOf(to)])];
		names = await loadNamesByYear(years);
	}

	$effect(() => {
		const person = auth.person;
		if (!person) return;
		void (async () => {
			try {
				const [mine, every, locs, sets] = await Promise.all([
					loadPlannableGroups(person),
					loadAllGroups(),
					supabase.from('locations').select('id, name, is_gym, in_building').eq('active', true).order('name'),
					supabase.from('group_sets').select('id, name, sort, community_id, group_set_members(group_id)').order('sort'),
					refreshNames()
				]);
				groups = mine;
				allGroups = every;
				locations = locs.data ?? [];
				groupSets = (sets.data ?? []).map((s) => ({
					id: s.id,
					name: s.name,
					sort: s.sort,
					community_id: s.community_id,
					members: s.group_set_members.map((m) => m.group_id)
				}));
				ready = true;
			} catch (e) {
				loadError = errorMessage(e as Error);
			}
		})();
	});

	$effect(() => {
		const community = selected?.community.id;
		const until = to;
		if (!community) return;
		void supabase
			.from('blackouts')
			.select('date, reason, applies_to')
			.gte('date', from)
			.lte('date', until)
			.or(`community_id.is.null,community_id.eq.${community}`)
			.order('date')
			.then(({ data }) => (blackouts = data ?? []));
	});

	const canMore = $derived(to < addDays(from, MAX_DAYS));
	async function more() {
		moreError = '';
		const next = addDays(to, STEP_DAYS) > addDays(from, MAX_DAYS) ? addDays(from, MAX_DAYS) : addDays(to, STEP_DAYS);
		const { error } = await supabase.rpc('plan_ahead', { p_until: next });
		if (error) {
			moreError = errorMessage(error);
			return;
		}
		to = next;
		if (yearOf(next) !== yearOf(from)) void refreshNames();
	}

	function go(params: { group?: string; mode?: Mode }) {
		const q = new URLSearchParams(page.url.search);
		if (params.group) q.set('group', params.group);
		if (params.mode) q.set('mode', params.mode);
		void goto(`/plan?${q}`, { replace: true, reset: false });
	}

	const untilLabel = $derived(
		new Date(to + 'T12:00:00').toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: yearOf(to) !== yearOf(from) ? 'numeric' : undefined })
	);
</script>

<div class="plan-page">
	{#if !auth.person}
		<p class="muted">Sign in to plan.</p>
	{:else if loadError}
		<p class="error" role="alert">{loadError}</p>
	{:else if !ready}
		<p class="muted">Loading…</p>
	{:else if groups.length === 0}
		<p class="muted">You aren't a leader of any group yet. Ask the ward admin to add you to your group.</p>
	{:else if selected}
		<section class="head">
			<div class="titleline">
				<h1>Plan</h1>
				<SaveIndicator />
			</div>
			<p class="muted small">{selected.name} · through {untilLabel}</p>
		</section>

		<div class="bar">
			{#if groups.length > 1}
				<div class="chips" role="group" aria-label="Group">
					{#each groups as g (g.id)}
						<button type="button" aria-pressed={g.id === selected.id} onclick={() => go({ group: g.id })}>{g.name}</button>
					{/each}
				</div>
			{/if}
			<div class="tabs" role="tablist" aria-label="What to plan">
				{#each modes as m (m.id)}
					<button type="button" role="tab" aria-selected={m.id === mode} onclick={() => go({ mode: m.id })}>{m.label}</button>
				{/each}
			</div>
		</div>

		<section class="grid-area" role="tabpanel">
			{#if moreError}<p class="pg-banner bad" role="alert">{moreError}</p>{/if}
			{#key `${selected.id}-${mode}`}
				{#if mode === 'assignments'}
					<AssignmentsGrid group={selected} {from} {to} {blackouts} {names} onNamesChanged={refreshNames}
						onMore={canMore ? more : null} />
				{:else}
					<GatheringGrid group={selected} kind={mode} {from} {to} {locations} {blackouts} {allGroups} {groupSets} {names}
						onNamesChanged={refreshNames} onMore={canMore ? more : null} />
				{/if}
			{/key}
		</section>
	{/if}
</div>

<style>
	/* On this page the header, title and tabs stay put; only the grid scrolls. */
	:global(body .shell:has(.plan-page)) {
		max-width: 1400px;
		height: 100dvh;
		box-sizing: border-box;
		grid-template-rows: auto minmax(0, 1fr);
		padding-bottom: 12px;
		gap: 12px;
	}
	:global(body .shell:has(.plan-page) > main) {
		min-height: 0;
		display: grid;
	}
	.plan-page {
		display: grid;
		grid-template-rows: auto auto minmax(0, 1fr);
		gap: 10px;
		min-height: 0;
	}
	.head {
		display: grid;
		gap: 0;
	}
	.titleline {
		display: flex;
		align-items: baseline;
		gap: 12px;
		flex-wrap: wrap;
	}
	.small {
		font-size: 0.86rem;
	}
	.bar {
		display: grid;
		gap: 8px;
	}
	.chips {
		display: flex;
		flex-wrap: wrap;
		gap: 6px;
	}
	.chips button {
		font: inherit;
		font-size: 0.86rem;
		padding: 5px 12px;
		border-radius: 999px;
		border: 1px solid var(--line);
		background: var(--surface);
		color: var(--fg);
		cursor: pointer;
	}
	.chips button[aria-pressed='true'] {
		background: var(--accent);
		border-color: var(--accent);
		color: var(--accent-fg);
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
	/* Phones and small tablets: the dates are cards (grid.css) and the whole page scrolls */
	@media (max-width: 760px) {
		:global(body .shell:has(.plan-page)) {
			height: auto;
		}
	}
	@media (max-width: 600px) {
		.chips {
			flex-wrap: nowrap;
			overflow-x: auto;
			scrollbar-width: none;
		}
		.chips::-webkit-scrollbar {
			display: none;
		}
		.chips button {
			white-space: nowrap;
		}
		.tabs button {
			padding: 8px 10px;
		}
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
		box-shadow: inset 0 -2px 0 var(--accent);
		font-weight: 600;
	}
	.grid-area {
		display: flex;
		flex-direction: column;
		gap: 8px;
		min-height: 0;
		min-width: 0;
	}
</style>
