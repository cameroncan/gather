<script lang="ts">
	import { onMount } from 'svelte';
	import { supabase } from '../supabase.ts';
	import { errorMessage } from '../groups.ts';
	import { formatDay, todayInWard } from '../dates.ts';
	import { saving, type Community } from './save.ts';

	type Scope = 'all' | 'activity' | 'sunday';
	type Blackout = { id: string; date: string; reason: string; applies_to: Scope; community_id: string | null };
	type Leftover = { kind: string; title: string | null; groups: string[] };

	let { communities, onChanged }: { communities: Community[]; onChanged: () => void } = $props();

	const today = todayInWard();
	let rows = $state<Blackout[]>([]);
	let loadError = $state('');
	let rowError = $state<Record<string, string>>({});
	let draft = $state({ date: '', reason: '', applies_to: 'all' as Scope, community_id: '' });
	let addError = $state('');
	let leftover = $state<{ date: string; items: Leftover[] } | null>(null);

	const SCOPES: { id: Scope; label: string }[] = [
		{ id: 'all', label: 'Activities and Sundays' },
		{ id: 'activity', label: 'Activities only' },
		{ id: 'sunday', label: 'Sundays only' }
	];

	async function load() {
		const { data, error } = await supabase
			.from('blackouts')
			.select('id, date, reason, applies_to, community_id')
			.gte('date', today)
			.order('date');
		if (error) loadError = errorMessage(error);
		else rows = data ?? [];
	}
	onMount(load);

	const communityName = (id: string | null) => (id ? (communities.find((c) => c.id === id)?.name ?? '') : 'Whole ward');

	/** What leaders already planned on a newly blacked-out date (those stay until a leader decides). */
	async function stillPlanned(b: Omit<Blackout, 'id'>): Promise<Leftover[]> {
		const kinds: ('activity' | 'lesson' | 'oneoff')[] = b.applies_to === 'sunday' ? ['lesson'] : b.applies_to === 'activity' ? ['activity', 'oneoff'] : ['activity', 'lesson', 'oneoff'];
		const { data } = await supabase
			.from('gatherings')
			.select('kind, title, gathering_groups(group:groups(name, sort, community_id))')
			.eq('date', b.date)
			.eq('status', 'planned')
			.in('kind', kinds);
		return (data ?? [])
			.map((g) => ({
				kind: g.kind,
				title: g.title,
				groups: g.gathering_groups
					.map((x) => x.group)
					.filter((gr): gr is NonNullable<typeof gr> => !!gr && (!b.community_id || gr.community_id === b.community_id))
					.sort((a, c) => a.sort - c.sort)
					.map((gr) => gr.name)
			}))
			.filter((g) => g.groups.length > 0);
	}

	async function add(e: SubmitEvent) {
		e.preventDefault();
		addError = '';
		leftover = null;
		if (!draft.date || !draft.reason.trim()) return;
		if (draft.date < today) {
			addError = 'Pick today or a later date.';
			return;
		}
		const b = { date: draft.date, reason: draft.reason.trim(), applies_to: draft.applies_to, community_id: draft.community_id || null };
		const err = await saving(supabase.from('blackouts').insert(b));
		if (err) {
			addError = err;
			return;
		}
		const items = await stillPlanned(b);
		if (items.length) leftover = { date: b.date, items };
		draft = { date: '', reason: '', applies_to: draft.applies_to, community_id: draft.community_id };
		await load();
		onChanged();
	}

	async function change(b: Blackout, patch: Partial<Blackout>) {
		if (patch.reason !== undefined) {
			patch.reason = patch.reason.trim();
			if (!patch.reason || patch.reason === b.reason) return;
		}
		if (patch.date !== undefined && patch.date < today) {
			rowError[b.id] = 'Pick today or a later date.';
			rows = [...rows];
			return;
		}
		const err = await saving(supabase.from('blackouts').update(patch).eq('id', b.id));
		rowError[b.id] = err;
		if (!err) {
			Object.assign(b, patch);
			const items = await stillPlanned(b);
			leftover = items.length ? { date: b.date, items } : null;
		}
		await load();
		onChanged();
	}

	async function remove(b: Blackout) {
		const err = await saving(supabase.from('blackouts').delete().eq('id', b.id));
		rowError[b.id] = err;
		if (!err) {
			rows = rows.filter((x) => x.id !== b.id);
			if (leftover?.date === b.date) leftover = null;
			onChanged();
		}
	}
</script>

{#if loadError}
	<p class="st-msg bad" role="alert">{loadError}</p>
{:else}
	<section class="st-card">
		<header>
			<h2>No-meeting dates</h2>
			<p class="st-sub">General Conference, stake conference, holidays. Unplanned activities or lessons on these dates come off the calendar; removing a date puts them back.</p>
		</header>

		<form class="st-add" onsubmit={add}>
			<div class="field narrow">
				<label for="bo-date">Date</label>
				<input id="bo-date" type="date" class:empty={!draft.date} min={today} bind:value={draft.date} required />
			</div>
			<div class="field">
				<label for="bo-reason">Why</label>
				<input id="bo-reason" bind:value={draft.reason} maxlength="80" placeholder="Stake conference" required />
			</div>
			<div class="field">
				<label for="bo-scope">Cancels</label>
				<select id="bo-scope" bind:value={draft.applies_to}>
					{#each SCOPES as s (s.id)}<option value={s.id}>{s.label}</option>{/each}
				</select>
			</div>
			<div class="field">
				<label for="bo-who">For</label>
				<select id="bo-who" bind:value={draft.community_id}>
					<option value="">Whole ward</option>
					{#each communities as c (c.id)}<option value={c.id}>{c.name}</option>{/each}
				</select>
			</div>
			<button class="btn primary" type="submit">Add date</button>
		</form>
		{#if addError}<p class="st-msg bad" role="alert">{addError}</p>{/if}
		{#if leftover}
			<div class="st-msg warn" role="status">
				Still planned on {formatDay(leftover.date)}. Leaders already planned these, so they stay until they move or cancel them:
				<ul>
					{#each leftover.items as it, i (i)}
						<li>{it.groups.join(' & ')}: {it.title ?? (it.kind === 'lesson' ? 'lesson' : 'activity')}</li>
					{/each}
				</ul>
			</div>
		{/if}

		{#if rows.length}
			<div class="st-scroll">
				<table class="st-table cards dates">
					<thead><tr><th>Date</th><th>Why</th><th>Cancels</th><th>For</th><th></th></tr></thead>
					<tbody>
						{#each rows as b (b.id)}
							<tr>
								<td class="st-c-date">
									<input type="date" aria-label="Date" min={today} value={b.date} onchange={(e) => change(b, { date: e.currentTarget.value })} />
								</td>
								<td class="wide st-c-why">
									<input aria-label="Why" value={b.reason} maxlength="80" onchange={(e) => change(b, { reason: e.currentTarget.value })} />
									{#if rowError[b.id]}<p class="error small" role="alert">{rowError[b.id]}</p>{/if}
								</td>
								<td class="st-c-cancels">
									<select aria-label="Cancels" value={b.applies_to} onchange={(e) => change(b, { applies_to: e.currentTarget.value as Scope })}>
										{#each SCOPES as s (s.id)}<option value={s.id}>{s.label}</option>{/each}
									</select>
								</td>
								<td class="st-c-for">
									<select aria-label="For" value={b.community_id ?? ''} onchange={(e) => change(b, { community_id: e.currentTarget.value || null })}>
										<option value="">Whole ward</option>
										{#each communities as c (c.id)}<option value={c.id}>{c.name}</option>{/each}
									</select>
								</td>
								<td class="st-c-x">
									<button type="button" class="st-x" aria-label="Remove {formatDay(b.date)} ({communityName(b.community_id)})"
										title="Remove" onclick={() => remove(b)}>✕</button>
								</td>
							</tr>
						{/each}
					</tbody>
				</table>
			</div>
		{:else}
			<p class="st-sub">No upcoming dates.</p>
		{/if}
	</section>
{/if}

<style>
	.small {
		font-size: 0.82rem;
	}
	.st-table td:first-child {
		width: 11rem;
	}
	@media (max-width: 640px) {
		.st-table td:first-child {
			width: auto;
		}
	}
</style>
