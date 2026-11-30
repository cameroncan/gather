<script lang="ts">
	import { auth } from '#lib/auth.svelte.ts';
	import { supabase } from '#lib/supabase.ts';
	import { addDays, formatDay, formatTimeRange, formatWeek, todayInWard, weekStart } from '#lib/dates.ts';
	import YearNudge from '#lib/settings/YearNudge.svelte';

	type Group = { id: string; name: string; sort: number; community_id: string };
	type Gathering = {
		id: string;
		kind: 'activity' | 'lesson' | 'oneoff';
		date: string;
		start_time: string | null;
		end_time: string | null;
		title: string | null;
		lesson_url: string | null;
		place_name: string | null;
		status: 'planned' | 'cancelled' | 'merged';
		holds_gym: boolean;
		override_reason: string | null;
		location: { name: string } | null;
		gathering_groups: { group: Group }[];
		gathering_people: { slot: 'in_charge' | 'assisting'; sort: number; name: { display_name: string } }[];
	};

	const WEEKS = 8;
	const KIND_LABEL = { activity: 'Activity', lesson: 'Lesson', oneoff: 'Event' } as const;

	let myGroupIds = $state<string[]>([]);
	let scope = $state<'mine' | 'all'>('mine');
	let gatherings = $state<Gathering[]>([]);
	let loading = $state(true);
	let loadError = $state('');

	async function load(personId: string) {
		loading = true;
		loadError = '';
		const today = todayInWard();
		const [leaders, rows] = await Promise.all([
			supabase.from('group_leaders').select('group_id').eq('person_id', personId),
			supabase
				.from('gatherings')
				.select(
					`id, kind, date, start_time, end_time, title, lesson_url, place_name, status, holds_gym, override_reason,
					 location:locations(name),
					 gathering_groups(group:groups(id, name, sort, community_id)),
					 gathering_people(slot, sort, name:names(display_name))`
				)
				.gte('date', today)
				.lte('date', addDays(today, WEEKS * 7))
				.neq('status', 'merged')
				.order('date')
				.order('start_time', { nullsFirst: true })
				.returns<Gathering[]>()
		]);
		if (leaders.error || rows.error) {
			loadError = "Gatherings couldn't be loaded. Check your connection and reload the page.";
		} else {
			myGroupIds = leaders.data.map((r) => r.group_id);
			gatherings = rows.data;
			if (myGroupIds.length === 0) scope = 'all';
		}
		loading = false;
	}

	$effect(() => {
		if (auth.person) void load(auth.person.id);
	});

	const visible = $derived(
		scope === 'all'
			? gatherings
			: gatherings.filter((g) => g.gathering_groups.some((gg) => myGroupIds.includes(gg.group.id)))
	);

	const weeks = $derived.by(() => {
		const byWeek = new Map<string, Gathering[]>();
		for (const g of visible) {
			const key = weekStart(g.date);
			byWeek.set(key, [...(byWeek.get(key) ?? []), g]);
		}
		return [...byWeek.entries()];
	});

	function groupLabel(g: Gathering): string {
		return [...g.gathering_groups]
			.map((gg) => gg.group)
			.sort((a, b) => a.sort - b.sort)
			.map((gr) => gr.name)
			.join(' & ');
	}

	function people(g: Gathering, slot: 'in_charge' | 'assisting'): string {
		return g.gathering_people
			.filter((p) => p.slot === slot)
			.sort((a, b) => a.sort - b.sort)
			.map((p) => p.name.display_name)
			.join(', ');
	}

	function gaps(g: Gathering): string[] {
		if (g.status !== 'planned') return [];
		const missing: string[] = [];
		if (!g.title) missing.push(g.kind === 'lesson' ? 'lesson' : 'what');
		if (!g.location && !g.place_name) missing.push('where');
		if (!people(g, 'in_charge')) missing.push(g.kind === 'lesson' ? 'who teaches' : 'who’s in charge');
		return missing;
	}
</script>

{#if !auth.person}
	<section class="notice">
		<h1>You're signed in, but not on the list yet</h1>
		<p>
			Gather only works for leaders the ward admin has added. Ask them to add
			<b>{auth.session?.user.email}</b>, then reload this page.
		</p>
	</section>
{:else}
	{#if auth.person.is_admin}<YearNudge />{/if}
	<section class="head">
		<div>
			<h1>Upcoming</h1>
			<p class="muted">The next {WEEKS} weeks</p>
		</div>
		{#if myGroupIds.length > 0}
			<div class="seg" role="group" aria-label="Show">
				<button type="button" aria-pressed={scope === 'mine'} onclick={() => (scope = 'mine')}>My groups</button>
				<button type="button" aria-pressed={scope === 'all'} onclick={() => (scope = 'all')}>All groups</button>
			</div>
		{/if}
	</section>

	{#if loading}
		<p class="muted">Loading gatherings…</p>
	{:else if loadError}
		<p class="error" role="alert">{loadError}</p>
	{:else if weeks.length === 0}
		<p class="muted">Nothing is scheduled in the next {WEEKS} weeks.</p>
	{:else}
		{#each weeks as [week, items] (week)}
			<section class="week">
				<h2>{formatWeek(week)}</h2>
				<ul>
					{#each items as g (g.id)}
						{@const missing = gaps(g)}
						<li class:cancelled={g.status === 'cancelled'}>
							<div class="when">
								<span class="day">{formatDay(g.date)}</span>
								<span class="time">{formatTimeRange(g.start_time, g.end_time)}</span>
							</div>
							<div class="what">
								<p class="line1">
									<span class="kind">{KIND_LABEL[g.kind]}</span>
									<span class="groups">{groupLabel(g)}</span>
									{#if g.status === 'cancelled'}<span class="tag bad">Cancelled</span>{/if}
									{#if g.holds_gym}<span class="tag">Gym</span>{/if}
									{#if g.override_reason}<span class="tag warn" title={g.override_reason}>Override</span>{/if}
								</p>
								<p class="title" class:empty={!g.title}>
									{g.title ?? 'No details yet'}
									{#if g.kind === 'lesson' && g.lesson_url}
										<a class="lesson-link" href={g.lesson_url} target="_blank" rel="noopener noreferrer"
											title="Open the lesson in a new tab" aria-label="Open the lesson in a new tab">↗</a>
									{/if}
								</p>
								<p class="muted small">
									{g.location?.name ?? g.place_name ?? ''}
									{#if people(g, 'in_charge')} · {people(g, 'in_charge')}{/if}
								</p>
								{#if missing.length > 0}
									<p class="needs">Needs: {missing.join(', ')}</p>
								{/if}
							</div>
						</li>
					{/each}
				</ul>
			</section>
		{/each}
	{/if}
{/if}

<style>
	.lesson-link {
		color: var(--accent);
		text-decoration: none;
		font-size: 0.95rem;
		padding: 0 4px;
		border-radius: 4px;
	}
	.lesson-link:hover {
		background: var(--soft);
	}
	.notice {
		background: var(--surface);
		border: 1px solid var(--line);
		border-radius: 12px;
		padding: 20px;
		display: grid;
		gap: 10px;
	}
	.head {
		display: flex;
		flex-wrap: wrap;
		justify-content: space-between;
		align-items: end;
		gap: 12px;
	}
	.seg {
		display: flex;
		gap: 4px;
		background: var(--soft);
		padding: 3px;
		border-radius: 999px;
	}
	.seg button {
		font: inherit;
		font-size: 0.88rem;
		border: 0;
		border-radius: 999px;
		padding: 6px 12px;
		background: transparent;
		color: var(--fg);
		cursor: pointer;
	}
	.seg button[aria-pressed='true'] {
		background: var(--surface);
		box-shadow: 0 1px 2px rgb(0 0 0 / 0.12);
	}
	.week {
		display: grid;
		gap: 8px;
		margin-top: 22px;
	}
	.week h2 {
		font-size: 0.8rem;
		text-transform: uppercase;
		letter-spacing: 0.07em;
		color: var(--muted);
	}
	ul {
		list-style: none;
		margin: 0;
		padding: 0;
		background: var(--surface);
		border: 1px solid var(--line);
		border-radius: 12px;
	}
	li {
		display: grid;
		grid-template-columns: 6.5rem minmax(0, 1fr);
		gap: 12px;
		padding: 12px 14px;
		border-top: 1px solid var(--line);
	}
	li:first-child {
		border-top: 0;
	}
	li.cancelled .title {
		text-decoration: line-through;
	}
	.when {
		display: grid;
		font-variant-numeric: tabular-nums;
	}
	.day {
		font-weight: 600;
	}
	.time {
		font-size: 0.82rem;
		color: var(--muted);
	}
	.what {
		display: grid;
		gap: 2px;
		min-width: 0;
	}
	.line1 {
		display: flex;
		flex-wrap: wrap;
		gap: 6px;
		align-items: center;
		font-size: 0.82rem;
	}
	.kind {
		color: var(--muted);
	}
	.groups {
		font-weight: 600;
	}
	.title {
		font-size: 1rem;
	}
	.title.empty {
		color: var(--muted);
		font-style: italic;
	}
	.small {
		font-size: 0.85rem;
	}
	.tag {
		font-size: 0.72rem;
		padding: 1px 7px;
		border-radius: 999px;
		border: 1px solid var(--line);
		color: var(--muted);
	}
	.tag.warn {
		color: var(--warn);
		border-color: var(--warn);
	}
	.tag.bad {
		color: var(--bad);
		border-color: var(--bad);
	}
	.needs {
		font-size: 0.8rem;
		color: var(--warn);
	}
	.error {
		color: var(--bad);
	}
	@media (max-width: 420px) {
		li {
			grid-template-columns: minmax(0, 1fr);
			gap: 4px;
		}
		.when {
			grid-auto-flow: column;
			justify-content: start;
			gap: 8px;
			align-items: baseline;
		}
	}
</style>
