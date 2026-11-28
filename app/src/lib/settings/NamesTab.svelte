<script lang="ts">
	// Names typed into plans (who's in charge, teaching, Sunday assignments), one list per calendar
	// year. Admins fix spellings, merge a person typed two ways, or remove a name everywhere.
	import { onMount } from 'svelte';
	import { supabase } from '../supabase.ts';
	import { errorMessage } from '../groups.ts';
	import { todayInWard, formatDay } from '../dates.ts';
	import { saving } from './save.ts';
	import { likelyDoubles, type ListedName } from './names.ts';

	const thisYear = Number(todayInWard().slice(0, 4));
	const DISMISSED_KEY = 'gather-names-not-doubles';

	let years = $state<number[]>([thisYear]);
	let year = $state(thisYear);
	let names = $state<ListedName[]>([]);
	let loading = $state(true);
	let loadError = $state('');
	let error = $state<Record<string, string>>({});
	let filter = $state('');
	let target = $state<Record<string, string>>({}); // merge target per name
	let dismissed = $state<string[]>(readDismissed());

	function readDismissed(): string[] {
		try {
			return JSON.parse(localStorage.getItem(DISMISSED_KEY) ?? '[]');
		} catch {
			return [];
		}
	}
	function dismiss(group: ListedName[]) {
		dismissed = [...dismissed, groupKey(group)];
		try {
			localStorage.setItem(DISMISSED_KEY, JSON.stringify(dismissed));
		} catch {
			// Private browsing: it just comes back next time
		}
	}
	const groupKey = (group: ListedName[]) => group.map((n) => n.id).sort().join('+');

	async function load() {
		loadError = '';
		const [list, yrs] = await Promise.all([
			supabase.rpc('name_list', { p_year: year }),
			supabase.from('names').select('year').gte('year', thisYear - 1)
		]);
		loading = false;
		if (list.error) {
			loadError = errorMessage(list.error);
			return;
		}
		names = (list.data as unknown as ListedName[]) ?? [];
		years = [...new Set([thisYear, ...(yrs.data ?? []).map((r) => r.year)])].sort();
	}
	onMount(() => void load());

	function pick(y: number) {
		year = y;
		loading = true;
		void load();
	}

	const doubles = $derived(likelyDoubles(names).filter((g) => !dismissed.includes(groupKey(g))));
	const shown = $derived(
		filter.trim() ? names.filter((n) => n.name.toLowerCase().includes(filter.trim().toLowerCase())) : names
	);

	async function rename(n: ListedName, input: HTMLInputElement) {
		const value = input.value.trim();
		if (!value || value === n.name) {
			input.value = n.name;
			return;
		}
		error[n.id] = await saving(supabase.rpc('rename_name', { p_id: n.id, p_display: value }));
		if (error[n.id]) input.value = n.name;
		await load();
	}

	async function merge(from: ListedName, intoId: string) {
		const into = names.find((x) => x.id === intoId);
		if (!into) return;
		if (!confirm(`Merge “${from.name}” into “${into.name}”? Everywhere “${from.name}” is listed will say “${into.name}”.`)) return;
		error[from.id] = await saving(supabase.rpc('merge_names', { p_from: from.id, p_into: into.id }));
		await load();
	}

	async function remove(n: ListedName) {
		const where = n.uses ? ` It’s on ${n.uses} ${n.uses === 1 ? 'date or assignment' : 'dates and assignments'}, and comes off all of them.` : '';
		if (!confirm(`Remove “${n.name}”?${where}`)) return;
		error[n.id] = await saving(supabase.rpc('remove_name', { p_id: n.id }));
		await load();
	}

	const usesText = (n: ListedName) =>
		n.uses === 0 ? 'Not used' : `${n.uses} ${n.uses === 1 ? 'time' : 'times'}${n.groups.length ? ` · ${n.groups.join(', ')}` : ''}`;
</script>

<div class="st-stack">
	<section class="st-card">
		<header>
			<h2>Names</h2>
			<p class="st-sub">
				Everyone typed into the plans this year: who’s in charge, teaching, and Sunday assignments. Fix a spelling,
				merge someone typed two ways, or remove a name. Each calendar year starts a fresh list, and last year’s names
				are removed for good on January 31.
			</p>
		</header>
		{#if years.length > 1}
			<div class="st-chips" role="group" aria-label="Year">
				{#each years as y (y)}
					<button type="button" class="st-chip" aria-pressed={y === year} onclick={() => pick(y)}>{y}</button>
				{/each}
			</div>
		{/if}
	</section>

	{#if loadError}
		<p class="st-msg bad" role="alert">{loadError}</p>
	{:else if loading}
		<p class="muted">Loading…</p>
	{:else}
		{#if doubles.length}
			<section class="st-card">
				<header>
					<h2>Possibly the same person</h2>
					<p class="st-sub">These look like one person typed two ways. Merge them, or say they’re different people.</p>
				</header>
				<ul class="doubles">
					{#each doubles as group (groupKey(group))}
						<li>
							{#each group.slice(1) as n (n.id)}
								{@const into = target[n.id] ?? group[0].id}
								<div class="pair">
									<span><b>{n.name}</b> <span class="st-sub">({usesText(n)})</span></span>
									<span class="arrow">into</span>
									<select aria-label="Merge {n.name} into" value={into} onchange={(e) => (target[n.id] = e.currentTarget.value)}>
										{#each group.filter((x) => x.id !== n.id) as other (other.id)}
											<option value={other.id}>{other.name} ({usesText(other)})</option>
										{/each}
									</select>
									<button type="button" class="btn primary" onclick={() => merge(n, into)}>Merge</button>
								</div>
								{#if error[n.id]}<p class="st-msg bad" role="alert">{error[n.id]}</p>{/if}
							{/each}
							<button type="button" class="link small" onclick={() => dismiss(group)}>They’re different people</button>
						</li>
					{/each}
				</ul>
			</section>
		{/if}

		<section class="st-card">
			<header>
				<h2>{year} · {names.length} {names.length === 1 ? 'name' : 'names'}</h2>
				{#if names.length > 8}
					<input class="search" type="search" placeholder="Find a name" aria-label="Find a name" bind:value={filter} />
				{/if}
			</header>
			{#if names.length === 0}
				<p class="muted">No names yet for {year}.</p>
			{:else}
				<table class="st-table names">
					<thead>
						<tr><th>Name</th><th>Used</th><th>Last</th><th></th></tr>
					</thead>
					<tbody>
						{#each shown as n (n.id)}
							<tr>
								<td class="nm">
									<input aria-label="Name" value={n.name} maxlength="40"
										onchange={(e) => rename(n, e.currentTarget)}
										onkeydown={(e) => e.key === 'Enter' && e.currentTarget.blur()} />
									{#if error[n.id] && !doubles.some((g) => g.some((x) => x.id === n.id))}
										<p class="st-msg bad" role="alert">{error[n.id]}</p>
									{/if}
								</td>
								<td class="st-sub">{usesText(n)}</td>
								<td class="st-sub st-nowrap">{n.last ? formatDay(n.last) : ''}</td>
								<td><div class="acts">
									<select aria-label="Merge {n.name} into another name" value=""
										onchange={(e) => {
											const v = e.currentTarget.value;
											e.currentTarget.value = '';
											if (v) void merge(n, v);
										}}>
										<option value="">Merge into…</option>
										{#each names.filter((x) => x.id !== n.id) as other (other.id)}
											<option value={other.id}>{other.name}</option>
										{/each}
									</select>
									<button type="button" class="st-x" title="Remove {n.name}" aria-label="Remove {n.name}" onclick={() => remove(n)}>✕</button>
								</div></td>
							</tr>
						{/each}
					</tbody>
				</table>
			{/if}
		</section>
	{/if}
</div>

<style>
	.doubles {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
		gap: 12px;
	}
	.doubles li {
		display: grid;
		gap: 6px;
		padding-top: 12px;
		border-top: 1px solid var(--line);
	}
	.doubles li:first-child {
		padding-top: 0;
		border-top: 0;
	}
	.pair {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		gap: 6px 10px;
	}
	.arrow {
		color: var(--muted);
	}
	.pair select {
		width: auto;
		max-width: min(22rem, 100%);
	}
	.small {
		font-size: 0.86rem;
		justify-self: start;
	}
	.search {
		font: inherit;
		padding: 6px 10px;
		border-radius: 8px;
		border: 1px solid var(--line);
		background: var(--bg);
		color: var(--fg);
		min-width: 12rem;
	}
	.names .nm {
		min-width: 12rem;
	}
	.acts {
		display: flex;
		justify-content: flex-end;
		align-items: center;
		gap: 6px;
	}
	.acts select {
		width: auto;
		max-width: 11rem;
	}
</style>
