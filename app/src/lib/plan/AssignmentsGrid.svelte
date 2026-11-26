<script lang="ts">
	// Sunday assignments for one group: a row per Sunday, a column per role (Passing, Bread, …).
	// Each cell saves when you leave it. Rows can be dragged (or moved with ▲▼) to swap Sundays.
	// Every 15 s it picks up other leaders' changes, leaving the cell you're in alone.
	import './grid.css';
	import { onMount, untrack } from 'svelte';
	import { supabase } from '../supabase.ts';
	import { addDays, formatDay } from '../dates.ts';
	import { errorMessage, type GroupInfo } from '../groups.ts';
	import { yearOf } from './names.ts';
	import { poll, saveStatus } from './saveStatus.svelte.ts';
	import PeopleInput from './PeopleInput.svelte';
	import type { Blackout } from './types.ts';

	type Props = {
		group: GroupInfo;
		from: string;
		to: string;
		blackouts: Blackout[];
		names: Map<number, string[]>;
		onNamesChanged: () => void;
		onMore: (() => Promise<void>) | null;
	};
	let { group, from, to, blackouts, names, onNamesChanged, onMore }: Props = $props();

	type Role = { id: string; name: string; slots: number };
	type Cell = { value: string; orig: string; flash: boolean };
	type Row = { date: string; cells: Record<string, Cell> };
	type Loaded = { date: string; assignment_role_id: string; sort: number; name: { display_name: string } | null };

	let roles = $state<Role[]>([]);
	let rows = $state<Row[]>([]);
	let loading = $state(true);
	let gridError = $state('');
	let gridNote = $state('');
	let focusKey: string | null = null; // `${date}|${roleId}` of the cell being edited
	const saving = new Set<string>();

	function sundays(start: string, end: string): string[] {
		const out: string[] = [];
		const dow = new Date(start + 'T12:00:00Z').getUTCDay();
		for (let d = addDays(start, (7 - dow) % 7); d <= end; d = addDays(d, 7)) out.push(d);
		return out;
	}

	let first = true;
	async function refresh() {
		const r = await supabase
			.from('assignment_roles')
			.select('id, name, slots')
			.eq('group_id', group.id)
			.eq('active', true)
			.order('sort');
		if (r.error) {
			gridError = errorMessage(r.error);
			loading = false;
			return;
		}
		roles = r.data ?? [];
		let data: Loaded[] = [];
		if (roles.length) {
			const a = await supabase
				.from('assignments')
				.select('date, assignment_role_id, sort, name:names(display_name)')
				.in('assignment_role_id', roles.map((x) => x.id))
				.gte('date', from)
				.lte('date', to)
				.order('sort')
				.returns<Loaded[]>();
			if (a.error) {
				gridError = errorMessage(a.error);
				loading = false;
				return;
			}
			data = a.data ?? [];
		}
		const old = new Map(rows.map((row) => [row.date, row]));
		rows = sundays(from, to).map((date) => {
			const prev = old.get(date);
			const cells: Record<string, Cell> = {};
			for (const role of roles) {
				const text = data
					.filter((x) => x.date === date && x.assignment_role_id === role.id && x.name)
					.map((x) => x.name!.display_name)
					.join(', ');
				const key = `${date}|${role.id}`;
				const p = prev?.cells[role.id];
				const editing = p && (focusKey === key || saving.has(key) || p.value !== p.orig);
				cells[role.id] = editing ? p : { value: text, orig: text, flash: !first && !!p && p.orig !== text };
			}
			return { date, cells };
		});
		if (rows.some((row) => Object.values(row.cells).some((c) => c.flash))) {
			setTimeout(() => rows.forEach((row) => Object.values(row.cells).forEach((c) => (c.flash = false))), 2400);
		}
		first = false;
		loading = false;
	}

	$effect(() => {
		void to;
		untrack(() => void refresh());
	});
	onMount(() => poll(() => void refresh()));

	const blackoutOn = (date: string) =>
		blackouts.find((b) => b.date === date && (b.applies_to === 'sunday' || b.applies_to === 'all')) ?? null;

	async function commit(row: Row, role: Role, list: string[]) {
		const cell = row.cells[role.id];
		const text = list.join(', ');
		if (text === cell.orig) return;
		if (list.length > role.slots) {
			gridError = `${formatDay(row.date)}: ${role.name} has ${role.slots} spot${role.slots === 1 ? '' : 's'}; ${list.length} names were entered.`;
			cell.value = cell.orig;
			return;
		}
		const key = `${row.date}|${role.id}`;
		saving.add(key);
		saveStatus.begin();
		const { error } = await supabase.rpc('set_assignment_names', { p_role: role.id, p_date: row.date, p_names: list });
		saving.delete(key);
		if (error) {
			gridError = `${formatDay(row.date)}: ${errorMessage(error)}`;
			cell.value = cell.orig;
			saveStatus.end(errorMessage(error));
			return;
		}
		gridError = '';
		cell.orig = text;
		saveStatus.end();
		const known = new Set((names.get(yearOf(row.date)) ?? []).map((n) => n.toLowerCase()));
		if (list.some((n) => !known.has(n.toLowerCase()))) onNamesChanged();
	}

	async function swap(a: Row, b: Row) {
		if (a.date === b.date) return;
		gridError = '';
		gridNote = '';
		saveStatus.begin();
		const { error } = await supabase.rpc('swap_assignments', { p_group: group.id, p_a: a.date, p_b: b.date });
		if (error) {
			gridError = `Couldn’t swap ${formatDay(a.date)} and ${formatDay(b.date)}: ${errorMessage(error)}`;
			saveStatus.end(errorMessage(error));
			return;
		}
		saveStatus.end();
		gridNote = `Swapped assignments for ${formatDay(a.date)} and ${formatDay(b.date)}.`;
		await refresh();
	}

	let dragDate = $state<string | null>(null);
	let overDate = $state<string | null>(null);
	const columns = $derived(roles.length + 1);

	let more = $state(false);
	async function loadMore() {
		if (!onMore) return;
		more = true;
		await onMore();
		more = false;
	}
</script>

<div class="pg-toolbar">
	<span class="pg-help">Type names separated by commas; each cell saves when you leave it. Drag ⠿ or use ▲▼ to swap two Sundays.</span>
</div>
{#if gridError}<p class="pg-banner bad" role="alert">{gridError}</p>{/if}
{#if gridNote}<p class="pg-banner" role="status">{gridNote}</p>{/if}

{#if loading}
	<p class="muted">Loading…</p>
{:else if roles.length === 0}
	<p class="muted">{group.name} has no Sunday assignments set up. The ward admin can add them (e.g. Passing ×4).</p>
{:else}
	<div class="pg-scroll">
		<table class="pg-table">
			<thead>
				<tr>
					<th class="pg-date">Sunday</th>
					{#each roles as role (role.id)}<th>{role.name} <span class="spots">×{role.slots}</span></th>{/each}
				</tr>
			</thead>
			<tbody>
				{#each rows as row, i (row.date)}
					{@const blackout = blackoutOn(row.date)}
					{#if blackout}
						<tr class="pg-blackout">
							<td class="pg-date"><span class="pg-day">{formatDay(row.date)}</span></td>
							<td colspan={columns - 1}>No Sunday classes · {blackout.reason}</td>
						</tr>
					{:else}
						<!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
						<tr
							class:pg-dragover={overDate === row.date}
							ondragover={(e) => {
								if (dragDate && dragDate !== row.date) {
									e.preventDefault();
									overDate = row.date;
								}
							}}
							ondragleave={() => {
								if (overDate === row.date) overDate = null;
							}}
							ondrop={(e) => {
								e.preventDefault();
								const src = rows.find((r) => r.date === dragDate);
								dragDate = null;
								overDate = null;
								if (src) void swap(src, row);
							}}
						>
							<td class="pg-date">
								<div class="pg-handle">
									<span class="pg-grip" draggable="true" role="button" tabindex="-1"
										aria-label="Drag onto another Sunday to swap" title="Drag onto another Sunday to swap"
										ondragstart={(e) => {
											dragDate = row.date;
											e.dataTransfer?.setData('text/plain', row.date);
										}}
										ondragend={() => {
											dragDate = null;
											overDate = null;
										}}>⠿</span>
									<span class="pg-moves">
										<button type="button" class="pg-move" aria-label={`Swap ${formatDay(row.date)} with the Sunday above`}
											disabled={i === 0} onclick={() => swap(row, rows[i - 1])}>▲</button>
										<button type="button" class="pg-move" aria-label={`Swap ${formatDay(row.date)} with the Sunday below`}
											disabled={i === rows.length - 1} onclick={() => swap(row, rows[i + 1])}>▼</button>
									</span>
									<span class="pg-day">{formatDay(row.date)}</span>
								</div>
							</td>
							{#each roles as role (role.id)}
								{@const cell = row.cells[role.id]}
								{@const count = cell.value.split(',').filter((s) => s.trim()).length}
								<td class="pg-w-md pg-c-role" class:flash={cell.flash} data-label={`${role.name} ×${role.slots}`}
									onfocusin={() => (focusKey = `${row.date}|${role.id}`)}
									onfocusout={() => (focusKey = null)}>
									<PeopleInput label={`${role.name} on ${formatDay(row.date)}`} bind:value={cell.value}
										suggestions={names.get(yearOf(row.date)) ?? []} gap={count < role.slots}
										placeholder={role.slots > 1 ? `${role.slots} names` : 'Name'}
										onCommit={(list) => commit(row, role, list)} />
								</td>
							{/each}
						</tr>
					{/if}
				{/each}
			</tbody>
		</table>
		{#if onMore}
			<div class="pg-foot">
				<button type="button" class="btn" disabled={more} onclick={loadMore}>{more ? 'Adding weeks…' : '+ Plan 4 more weeks'}</button>
			</div>
		{/if}
	</div>
{/if}

<style>
	.spots {
		font-weight: 400;
		text-transform: none;
	}
	td.flash {
		animation: pg-flash 2.4s ease-out;
	}
</style>
