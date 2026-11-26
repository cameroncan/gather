<script lang="ts">
	import { onMount } from 'svelte';
	import { supabase } from '../supabase.ts';
	import { errorMessage } from '../groups.ts';
	import { saving, type Community } from './save.ts';

	type Group = { id: string; community_id: string; name: string; sort: number; active: boolean; lesson_audience: string | null };
	type Role = { id: string; group_id: string; name: string; slots: number; sort: number; active: boolean };
	type GroupSet = { id: string; community_id: string; name: string; sort: number; members: string[] };

	let { communities, onChanged }: { communities: Community[]; onChanged: () => void } = $props();

	let groups = $state<Group[]>([]);
	let roles = $state<Role[]>([]);
	let sets = $state<GroupSet[]>([]);
	let loadError = $state('');
	let errors = $state<Record<string, string>>({}); // by card
	let newGroup = $state<Record<string, string>>({});
	let newSet = $state<Record<string, string>>({});
	let newRole = $state<Record<string, { name: string; slots: number }>>({});

	async function load() {
		const [g, r, s] = await Promise.all([
			supabase.from('groups').select('id, community_id, name, sort, active, lesson_audience').order('sort'),
			supabase.from('assignment_roles').select('id, group_id, name, slots, sort, active').order('sort'),
			supabase.from('group_sets').select('id, community_id, name, sort, group_set_members(group_id)').order('sort')
		]);
		const err = g.error ?? r.error ?? s.error;
		if (err) {
			loadError = errorMessage(err);
			return;
		}
		groups = g.data ?? [];
		roles = r.data ?? [];
		sets = (s.data ?? []).map((x) => ({
			id: x.id,
			community_id: x.community_id,
			name: x.name,
			sort: x.sort,
			members: x.group_set_members.map((m) => m.group_id)
		}));
	}
	onMount(load);

	const inCommunity = (c: string) => groups.filter((g) => g.community_id === c).sort((a, b) => a.sort - b.sort || a.name.localeCompare(b.name));
	const youth = $derived(communities.filter((c) => c.has_sunday));

	async function update(card: string, table: 'groups' | 'assignment_roles' | 'group_sets', id: string, patch: Record<string, unknown>) {
		// Each caller sends only that table's columns.
		const err = await saving(supabase.from(table).update(patch as never).eq('id', id));
		errors[card] = err;
		if (err) await load();
		else onChanged();
		return err;
	}

	async function rename(card: string, table: 'groups' | 'assignment_roles' | 'group_sets', row: { id: string; name: string }, value: string) {
		value = value.trim();
		if (!value || value === row.name) return;
		const err = await update(card, table, row.id, { name: value });
		if (!err) row.name = value;
	}

	async function move(c: string, index: number, delta: number) {
		const list = inCommunity(c);
		const [item] = list.splice(index, 1);
		list.splice(index + delta, 0, item);
		list.forEach((g, i) => (g.sort = (i + 1) * 10));
		groups = [...groups];
		for (const g of list) {
			const err = await saving(supabase.from('groups').update({ sort: g.sort }).eq('id', g.id));
			if (err) {
				errors[c] = err;
				await load();
				return;
			}
		}
		onChanged();
	}

	async function setActive(c: string, g: Group, box: HTMLInputElement) {
		const active = box.checked;
		if (!active && !confirm(`Retire ${g.name}? Its unplanned dates leave the calendar. Anything a leader already planned stays.`)) {
			box.checked = true;
			return;
		}
		const err = await update(c, 'groups', g.id, { active });
		if (err) box.checked = !active; // the value didn't change, so Svelte won't reset the box itself
		else g.active = active;
	}

	async function addGroup(e: SubmitEvent, c: string) {
		e.preventDefault();
		const name = (newGroup[c] ?? '').trim();
		if (!name) return;
		const sort = Math.max(0, ...inCommunity(c).map((g) => g.sort)) + 10;
		const err = await saving(supabase.from('groups').insert({ community_id: c, name, sort }));
		errors[c] = err && /duplicate/i.test(err) ? `There’s already a group called ${name}.` : err;
		if (!err) {
			newGroup[c] = '';
			await load();
			onChanged();
		}
	}

	// ---------------------------------------------------------------- assignment roles
	const rolesOf = (g: string) => roles.filter((r) => r.group_id === g && r.active).sort((a, b) => a.sort - b.sort);

	async function addRole(e: SubmitEvent, g: Group) {
		e.preventDefault();
		const draft = newRole[g.id];
		const name = draft?.name.trim();
		if (!name) return;
		const slots = Math.min(12, Math.max(1, Number(draft.slots) || 1));
		const retired = roles.find((r) => r.group_id === g.id && r.name.toLowerCase() === name.toLowerCase());
		const sort = Math.max(0, ...rolesOf(g.id).map((r) => r.sort)) + 1;
		const err = await saving(
			retired
				? supabase.from('assignment_roles').update({ active: true, slots, sort }).eq('id', retired.id)
				: supabase.from('assignment_roles').insert({ group_id: g.id, name, slots, sort })
		);
		errors.roles = err;
		if (!err) {
			newRole[g.id] = { name: '', slots: 1 };
			await load();
		}
	}

	async function setSlots(r: Role, value: number) {
		const slots = Math.min(12, Math.max(1, Math.round(value) || 1));
		if (slots === r.slots) return;
		const err = await update('roles', 'assignment_roles', r.id, { slots });
		if (!err) r.slots = slots;
	}

	async function retireRole(r: Role) {
		if (!confirm(`Remove “${r.name}”? Past assignments are kept.`)) return;
		const err = await update('roles', 'assignment_roles', r.id, { active: false });
		if (!err) r.active = false;
	}

	// ---------------------------------------------------------------- group sets
	const setsIn = (c: string) => sets.filter((s) => s.community_id === c);

	async function toggleMember(s: GroupSet, g: Group) {
		const on = !s.members.includes(g.id);
		s.members = on ? [...s.members, g.id] : s.members.filter((x) => x !== g.id);
		const err = await saving(
			on
				? supabase.from('group_set_members').insert({ set_id: s.id, group_id: g.id })
				: supabase.from('group_set_members').delete().eq('set_id', s.id).eq('group_id', g.id)
		);
		errors[`sets-${s.community_id}`] = err;
		if (err) await load();
		else onChanged();
	}

	async function addSet(e: SubmitEvent, c: string) {
		e.preventDefault();
		const name = (newSet[c] ?? '').trim();
		if (!name) return;
		const sort = Math.max(0, ...setsIn(c).map((s) => s.sort)) + 1;
		const err = await saving(supabase.from('group_sets').insert({ community_id: c, name, sort }));
		errors[`sets-${c}`] = err && /duplicate/i.test(err) ? `There’s already a set called ${name}.` : err;
		if (!err) {
			newSet[c] = '';
			await load();
			onChanged();
		}
	}

	async function removeSet(s: GroupSet) {
		if (!confirm(`Remove “${s.name}”? Gatherings already combined stay combined.`)) return;
		const err = await saving(supabase.from('group_sets').delete().eq('id', s.id));
		errors[`sets-${s.community_id}`] = err;
		if (!err) {
			sets = sets.filter((x) => x.id !== s.id);
			onChanged();
		}
	}
</script>

{#if loadError}
	<p class="st-msg bad" role="alert">{loadError}</p>
{:else}
	<div class="st-stack">
		{#each communities as c (c.id)}
			{@const list = inCommunity(c.id)}
			<section class="st-card">
				<header>
					<h2>{c.name} groups</h2>
					<p class="st-sub">In the order they appear in announcements.</p>
				</header>
				<table class="st-table cards groups">
					<thead>
						<tr>
							<th></th><th>Name</th>
							{#if c.has_sunday}<th title="Which 4th-Sunday lesson they get">4th-Sunday lesson</th>{/if}
							<th class="st-center">Active</th>
						</tr>
					</thead>
					<tbody>
						{#each list as g, i (g.id)}
							<tr class:retired={!g.active}>
								<td class="st-nowrap st-c-move">
									<span class="st-move">
										<button type="button" aria-label="Move {g.name} up" disabled={i === 0} onclick={() => move(c.id, i, -1)}>▲</button>
										<button type="button" aria-label="Move {g.name} down" disabled={i === list.length - 1} onclick={() => move(c.id, i, 1)}>▼</button>
									</span>
								</td>
								<td class="st-c-name"><input aria-label="Group name" value={g.name} maxlength="40" onchange={(e) => rename(c.id, 'groups', g, e.currentTarget.value)} /></td>
								{#if c.has_sunday}
									<td class="st-c-lesson">
										<select aria-label="{g.name} 4th-Sunday lesson" value={g.lesson_audience ?? ''}
											onchange={(e) => update(c.id, 'groups', g.id, { lesson_audience: e.currentTarget.value || null }).then((err) => { if (!err) g.lesson_audience = e.currentTarget.value || null; })}>
											<option value="">Shared lessons only</option>
											<option value="young_women">Young Women</option>
											<option value="aaronic_priesthood">Aaronic Priesthood</option>
										</select>
									</td>
								{/if}
								<td class="st-center st-c-active">
									<label class="st-check">
										<input type="checkbox" aria-label="{g.name} active" checked={g.active} onchange={(e) => setActive(c.id, g, e.currentTarget)} />
										<span class="st-phone-only" aria-hidden="true">Active</span>
									</label>
								</td>
							</tr>
						{/each}
					</tbody>
				</table>
				{#if errors[c.id]}<p class="st-msg bad" role="alert">{errors[c.id]}</p>{/if}
				<form class="st-add" onsubmit={(e) => addGroup(e, c.id)}>
					<div class="field">
						<label for="ng-{c.id}">New group</label>
						<input id="ng-{c.id}" bind:value={newGroup[c.id]} maxlength="40" placeholder="e.g. Young Women 14–15" />
					</div>
					<button class="btn" type="submit">Add group</button>
				</form>
			</section>

			<section class="st-card">
				<header>
					<h2>{c.name} combine options</h2>
					<p class="st-sub">Shortcuts in a gathering’s ⋯ menu that add several groups at once.</p>
				</header>
				{#each setsIn(c.id) as s (s.id)}
					<div class="set">
						<div class="st-inline set-name">
							<input aria-label="Name" value={s.name} maxlength="40" onchange={(e) => rename(`sets-${c.id}`, 'group_sets', s, e.currentTarget.value)} />
							<button type="button" class="st-x" aria-label="Remove {s.name}" title="Remove {s.name}" onclick={() => removeSet(s)}>✕</button>
						</div>
						<div class="st-chips" role="group" aria-label="Groups in {s.name}">
							{#each list.filter((g) => g.active) as g (g.id)}
								<button type="button" class="st-chip" aria-pressed={s.members.includes(g.id)} onclick={() => toggleMember(s, g)}>{g.name}</button>
							{/each}
						</div>
					</div>
				{:else}
					<p class="st-sub">None yet.</p>
				{/each}
				{#if errors[`sets-${c.id}`]}<p class="st-msg bad" role="alert">{errors[`sets-${c.id}`]}</p>{/if}
				<form class="st-add" onsubmit={(e) => addSet(e, c.id)}>
					<div class="field">
						<label for="ns-{c.id}">New option</label>
						<input id="ns-{c.id}" bind:value={newSet[c.id]} maxlength="40" placeholder="e.g. All Primary" />
					</div>
					<button class="btn" type="submit">Add</button>
				</form>
			</section>
		{/each}

		{#if youth.length}
			<section class="st-card">
				<header>
					<h2>Sunday assignments</h2>
					<p class="st-sub">The jobs each group signs youth up for on Sundays, and how many people each needs.</p>
				</header>
				<div class="st-grid2">
					{#each youth as c (c.id)}
						{#each inCommunity(c.id).filter((g) => g.active) as g (g.id)}
							<div class="rolebox">
								<h3>{g.name}</h3>
								{#each rolesOf(g.id) as r (r.id)}
									<div class="st-inline role">
										<input aria-label="Assignment" value={r.name} maxlength="40" onchange={(e) => rename('roles', 'assignment_roles', r, e.currentTarget.value)} />
										<input class="st-num" type="number" min="1" max="12" aria-label="{r.name}: people needed" value={r.slots}
											onchange={(e) => setSlots(r, e.currentTarget.valueAsNumber)} />
										<button type="button" class="st-x" aria-label="Remove {r.name}" title="Remove {r.name}" onclick={() => retireRole(r)}>✕</button>
									</div>
								{:else}
									<p class="st-sub">No assignments.</p>
								{/each}
								<form class="st-inline role add" onsubmit={(e) => addRole(e, g)}>
									<input aria-label="New assignment for {g.name}" placeholder="Add…" maxlength="40"
										value={newRole[g.id]?.name ?? ''}
										oninput={(e) => (newRole[g.id] = { name: e.currentTarget.value, slots: newRole[g.id]?.slots ?? 1 })} />
									<input class="st-num" type="number" min="1" max="12" aria-label="People needed"
										value={newRole[g.id]?.slots ?? 1}
										oninput={(e) => (newRole[g.id] = { name: newRole[g.id]?.name ?? '', slots: e.currentTarget.valueAsNumber })} />
									<button class="btn" type="submit">Add</button>
								</form>
							</div>
						{/each}
					{/each}
				</div>
				{#if errors.roles}<p class="st-msg bad" role="alert">{errors.roles}</p>{/if}
			</section>
		{/if}
	</div>
{/if}

<style>
	tr.retired input:not([type='checkbox']),
	tr.retired select {
		color: var(--muted);
		text-decoration: line-through;
	}
	.set {
		display: grid;
		gap: 6px;
		padding-bottom: 10px;
		border-bottom: 1px solid var(--line);
	}
	.set-name {
		display: flex;
		align-items: center;
		gap: 4px;
		max-width: 22rem;
	}
	.set-name input {
		font-weight: 600;
	}
	.rolebox {
		display: grid;
		gap: 4px;
		align-content: start;
	}
	.role {
		display: flex;
		gap: 4px;
		align-items: center;
	}
	.role input:first-child {
		flex: 1;
		min-width: 0;
	}
	.role.add input {
		background: var(--bg);
		border-color: var(--line);
	}
	.role.add .btn {
		padding-left: 10px;
		padding-right: 10px;
	}
</style>
