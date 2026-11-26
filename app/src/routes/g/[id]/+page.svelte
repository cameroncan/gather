<script lang="ts">
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { auth } from '#lib/auth.svelte.ts';
	import { supabase } from '#lib/supabase.ts';
	import { formatDay, todayInWard } from '#lib/dates.ts';
	import { errorMessage, loadAllGroups, type GroupInfo } from '#lib/groups.ts';
	import { KIND_LABEL, slotLabel, toInputTime, type Kind, type Slot } from '#lib/gathering.ts';

	type Loaded = {
		id: string;
		kind: Kind;
		date: string;
		start_time: string | null;
		end_time: string | null;
		title: string | null;
		lesson_url: string | null;
		location_id: string | null;
		place_name: string | null;
		private_address: string | null;
		notes: string | null;
		status: 'planned' | 'cancelled' | 'merged';
		merged_into_id: string | null;
		origin: 'generated' | 'manual';
		override_reason: string | null;
		groups: { group: { id: string; name: string; sort: number } }[];
		people: { slot: Slot; sort: number; name: { display_name: string } | null }[];
	};
	type Location = { id: string; name: string; is_gym: boolean; in_building: boolean };
	type Role = { id: string; group_id: string; name: string; slots: number; sort: number };
	type Assignment = { id: string; assignment_role_id: string; sort: number; name: { display_name: string } | null };

	const OTHER = '__other';
	const id = $derived(page.params.id as string);

	let g = $state<Loaded | null>(null);
	let locations = $state<Location[]>([]);
	let allGroups = $state<GroupInfo[]>([]);
	let yearNames = $state<string[]>([]);
	let roles = $state<Role[]>([]);
	let assignments = $state<Assignment[]>([]);
	let canEdit = $state(false);
	let loadError = $state('');

	// Form fields
	let title = $state('');
	let date = $state('');
	let start = $state('');
	let end = $state('');
	let place = $state(''); // a location id, OTHER, or ''
	let placeName = $state('');
	let address = $state('');
	let notes = $state('');
	let lessonUrl = $state('');
	let people = $state<Record<Slot, string[]>>({ in_charge: [], assisting: [] });
	let overrideReason = $state('');

	let saving = $state(false);
	let saveError = $state('');
	let saved = $state(false);
	let actionError = $state('');
	let confirming = $state<'cancel' | 'delete' | null>(null);

	async function load() {
		loadError = '';
		const res = await supabase
			.from('gatherings')
			.select(
				`id, kind, date, start_time, end_time, title, lesson_url, location_id, place_name, private_address,
				 notes, status, merged_into_id, origin, override_reason,
				 groups:gathering_groups(group:groups(id, name, sort)),
				 people:gathering_people(slot, sort, name:names(display_name))`
			)
			.eq('id', id)
			.maybeSingle()
			.returns<Loaded>();
		if (res.error || !res.data) {
			loadError = res.error ? errorMessage(res.error) : 'This gathering no longer exists.';
			return;
		}
		if (res.data.status === 'merged' && res.data.merged_into_id) {
			await goto(`/g/${res.data.merged_into_id}`, { replace: true });
			return;
		}
		const data = res.data;
		const [locs, edit, gs] = await Promise.all([
			supabase.from('locations').select('id, name, is_gym, in_building').eq('active', true).order('name'),
			supabase.rpc('can_edit_gathering', { p_gathering: id }),
			loadAllGroups()
		]);
		locations = locs.data ?? [];
		canEdit = edit.data === true;
		allGroups = gs;
		g = data;
		fillForm(data);
		await Promise.all([loadNames(data.date), loadAssignments(data)]);
	}

	function fillForm(d: Loaded) {
		title = d.title ?? '';
		date = d.date;
		start = toInputTime(d.start_time);
		end = toInputTime(d.end_time);
		place = d.location_id ?? (d.place_name ? OTHER : '');
		placeName = d.place_name ?? '';
		address = d.private_address ?? '';
		notes = d.notes ?? '';
		lessonUrl = d.lesson_url ?? '';
		overrideReason = d.override_reason ?? '';
		const by = (slot: Slot) =>
			d.people
				.filter((p) => p.slot === slot && p.name)
				.sort((a, b) => a.sort - b.sort)
				.map((p) => p.name!.display_name);
		people = { in_charge: by('in_charge'), assisting: by('assisting') };
	}

	async function loadNames(forDate: string) {
		const year = Number(forDate.slice(0, 4));
		const res = await supabase.from('names').select('display_name').eq('year', year).order('display_name');
		yearNames = (res.data ?? []).map((n) => n.display_name);
	}

	async function loadAssignments(d: Loaded) {
		if (d.kind !== 'lesson') {
			roles = [];
			assignments = [];
			return;
		}
		const groupIds = d.groups.map((x) => x.group.id);
		const r = await supabase
			.from('assignment_roles')
			.select('id, group_id, name, slots, sort')
			.in('group_id', groupIds)
			.eq('active', true)
			.order('sort');
		roles = r.data ?? [];
		if (roles.length === 0) {
			assignments = [];
			return;
		}
		const a = await supabase
			.from('assignments')
			.select('id, assignment_role_id, sort, name:names(display_name)')
			.eq('date', d.date)
			.in('assignment_role_id', roles.map((x) => x.id))
			.returns<Assignment[]>();
		assignments = a.data ?? [];
	}

	$effect(() => {
		if (auth.person && id) void load();
	});

	// ----- Building-night check, live as the form changes
	let warning = $state<string | null>(null);
	$effect(() => {
		if (!g || !date) return;
		const args = {
			p_date: date,
			p_start: start || null,
			p_end: end || null,
			p_location: place && place !== OTHER ? place : null,
			p_place: place === OTHER ? placeName.trim() || 'Other place' : null
		};
		let stale = false;
		void supabase.rpc('building_night_warning', args as never).then(({ data }) => {
			if (!stale) warning = (data as string | null) ?? null;
		});
		return () => {
			stale = true;
		};
	});

	const gym = $derived(locations.find((l) => l.is_gym) ?? null);
	const groupNames = $derived(
		g ? [...g.groups].map((x) => x.group).sort((a, b) => a.sort - b.sort) : []
	);
	const addableGroups = $derived(allGroups.filter((x) => !groupNames.some((n) => n.id === x.id)));
	const readOnly = $derived(!canEdit || g?.status === 'cancelled');

	// ----- People fields
	let draft = $state<Record<Slot, string>>({ in_charge: '', assisting: '' });

	function addPerson(slot: Slot) {
		const name = draft[slot].trim().replace(/\s+/g, ' ');
		if (!name) return;
		if (!people[slot].some((p) => p.toLowerCase() === name.toLowerCase())) {
			people[slot] = [...people[slot], name];
		}
		draft[slot] = '';
		saved = false;
	}

	function removePerson(slot: Slot, name: string) {
		people[slot] = people[slot].filter((p) => p !== name);
		saved = false;
	}

	// ----- Save
	async function save(event: SubmitEvent) {
		event.preventDefault();
		if (!g) return;
		for (const slot of ['in_charge'] as const) if (draft[slot].trim()) addPerson(slot);
		if (warning && !overrideReason.trim()) {
			saveError = 'Give a reason for the change, or keep the default time and place.';
			return;
		}
		saving = true;
		saveError = '';
		saved = false;
		const update = {
			title: title.trim() || null,
			date,
			start_time: start || null,
			end_time: end || null,
			location_id: place && place !== OTHER ? place : null,
			place_name: place === OTHER ? placeName.trim() || null : null,
			private_address: place === OTHER ? address.trim() || null : null,
			notes: notes.trim() || null,
			lesson_url: g.kind === 'lesson' ? lessonUrl.trim() || null : null,
			override_reason: warning ? overrideReason.trim() : null
		};
		const up = await supabase.from('gatherings').update(update).eq('id', g.id).select('id');
		if (up.error) {
			saveError = errorMessage(up.error);
			saving = false;
			return;
		}
		if (!up.data?.length) {
			saveError = "You don't have permission to change this gathering.";
			saving = false;
			return;
		}

		// People: resolve names for the gathering's year, then replace the list.
		const year = Number(date.slice(0, 4));
		const rowsToInsert: { gathering_id: string; name_id: string; slot: Slot; sort: number }[] = [];
		for (const slot of ['in_charge'] as const) {
			for (const [i, display] of people[slot].entries()) {
				const r = await supabase.rpc('ensure_name', { p_year: year, p_display: display });
				if (r.error) {
					saveError = `“${display}”: ${errorMessage(r.error)}`;
					saving = false;
					return;
				}
				rowsToInsert.push({ gathering_id: g.id, name_id: r.data as string, slot, sort: i });
			}
		}
		const del = await supabase.from('gathering_people').delete().eq('gathering_id', g.id);
		const ins = rowsToInsert.length ? await supabase.from('gathering_people').insert(rowsToInsert) : { error: null };
		if (del.error || ins.error) {
			saveError = 'The details were saved, but the people couldn’t be. ' + errorMessage(del.error ?? ins.error);
			saving = false;
			return;
		}
		saving = false;
		saved = true;
		await load();
	}

	// ----- Groups (combine / uncombine)
	let addGroupId = $state('');
	async function combine() {
		if (!g || !addGroupId) return;
		actionError = '';
		const r = await supabase.rpc('combine_gathering', { p_gathering: g.id, p_group: addGroupId });
		if (r.error) actionError = errorMessage(r.error);
		addGroupId = '';
		await load();
	}
	async function uncombine(groupId: string) {
		if (!g) return;
		actionError = '';
		const r = await supabase.rpc('uncombine_gathering', { p_gathering: g.id, p_group: groupId });
		if (r.error) actionError = errorMessage(r.error);
		await load();
	}

	// ----- Cancel / restore / delete
	async function setStatus(status: 'planned' | 'cancelled') {
		if (!g) return;
		actionError = '';
		confirming = null;
		const r = await supabase.from('gatherings').update({ status }).eq('id', g.id);
		if (r.error) actionError = errorMessage(r.error);
		await load();
	}
	async function remove() {
		if (!g) return;
		actionError = '';
		const r = await supabase.from('gatherings').delete().eq('id', g.id);
		if (r.error) {
			actionError = errorMessage(r.error);
			confirming = null;
			return;
		}
		await goto('/plan');
	}

	// ----- Sunday assignments (saved immediately)
	let assignDraft = $state<Record<string, string>>({});
	function assignedTo(roleId: string) {
		return assignments
			.filter((a) => a.assignment_role_id === roleId && a.name)
			.sort((a, b) => a.sort - b.sort);
	}
	async function addAssignment(role: Role) {
		if (!g) return;
		const display = (assignDraft[role.id] ?? '').trim();
		if (!display) return;
		actionError = '';
		const n = await supabase.rpc('ensure_name', { p_year: Number(g.date.slice(0, 4)), p_display: display });
		if (n.error) {
			actionError = errorMessage(n.error);
			return;
		}
		const r = await supabase.from('assignments').insert({
			date: g.date,
			assignment_role_id: role.id,
			name_id: n.data as string,
			sort: assignedTo(role.id).length
		});
		if (r.error) actionError = r.error.code === '23505' ? `${display} already has that assignment.` : errorMessage(r.error);
		assignDraft[role.id] = '';
		await Promise.all([loadAssignments(g), loadNames(g.date)]);
	}
	async function removeAssignment(assignmentId: string) {
		if (!g) return;
		const r = await supabase.from('assignments').delete().eq('id', assignmentId);
		if (r.error) actionError = errorMessage(r.error);
		await loadAssignments(g);
	}

	function onKeyAdd(event: KeyboardEvent, fn: () => void) {
		if (event.key === 'Enter') {
			event.preventDefault();
			fn();
		}
	}
</script>

<a class="back" href="/plan">‹ Plan</a>

{#if loadError}
	<p class="error" role="alert">{loadError}</p>
{:else if !g}
	<p class="muted">Loading…</p>
{:else}
	<header class="head">
		<p class="eyebrow">{KIND_LABEL[g.kind]} · {formatDay(g.date)}</p>
		<h1>{g.title || (g.kind === 'lesson' ? 'Sunday lesson' : g.kind === 'activity' ? 'Activity night' : 'Event')}</h1>
		{#if g.status === 'cancelled'}
			<p class="banner bad">Cancelled. {#if canEdit}<button type="button" class="link" onclick={() => setStatus('planned')}>Restore it</button>{/if}</p>
		{/if}
		{#if !canEdit}
			<p class="banner">Only leaders of {groupNames.map((x) => x.name).join(' & ')} can change this.</p>
		{/if}
	</header>

	<section class="card">
		<h2>Groups</h2>
		<div class="chips">
			{#each groupNames as gr (gr.id)}
				<span class="chip">
					{gr.name}
					{#if canEdit && groupNames.length > 1 && g.status === 'planned'}
						<button type="button" aria-label={`Remove ${gr.name}`} onclick={() => uncombine(gr.id)}>×</button>
					{/if}
				</span>
			{/each}
		</div>
		{#if canEdit && g.status === 'planned' && addableGroups.length > 0}
			<div class="inline">
				<select bind:value={addGroupId} aria-label="Combine with another group">
					<option value="">Combine with another group…</option>
					{#each addableGroups as gr (gr.id)}
						<option value={gr.id}>{gr.community.name} · {gr.name}</option>
					{/each}
				</select>
				<button type="button" class="btn" disabled={!addGroupId} onclick={combine}>Combine</button>
			</div>
			<p class="hint">Combining folds that group's own default slot into this one. Remove a group to give it back.</p>
		{/if}
	</section>

	<form class="card" onsubmit={save}>
		<fieldset disabled={readOnly}>
			<div class="field">
				<label for="title">{g.kind === 'lesson' ? 'Lesson' : 'What'}</label>
				<input id="title" maxlength="60" bind:value={title} oninput={() => (saved = false)}
					placeholder={g.kind === 'lesson' ? 'Lesson title' : 'Food bank service'} />
				<span class="hint">{title.length}/60</span>
			</div>

			{#if g.kind === 'lesson'}
				<div class="field">
					<label for="url">Lesson link</label>
					<input id="url" type="url" inputmode="url" placeholder="https://www.churchofjesuschrist.org/…" bind:value={lessonUrl} />
				</div>
			{/if}

			<div class="row">
				<div class="field">
					<label for="date">Date</label>
					<input id="date" type="date" required bind:value={date} onchange={() => loadNames(date)} />
				</div>
				<div class="field">
					<label for="start">Starts</label>
					<input id="start" type="time" bind:value={start} />
				</div>
				<div class="field">
					<label for="end">Ends</label>
					<input id="end" type="time" bind:value={end} />
				</div>
			</div>

			<div class="field">
				<label for="place">Where</label>
				<select id="place" bind:value={place}>
					<option value="">Not decided yet</option>
					{#each locations as l (l.id)}
						<option value={l.id}>{l.name}{l.is_gym ? ' (building nights only)' : ''}</option>
					{/each}
					<option value={OTHER}>Somewhere else (e.g. a home)…</option>
				</select>
				{#if gym && place === gym.id}
					<span class="hint">Holding the gym reserves it for this group that night.</span>
				{/if}
			</div>
			{#if place === OTHER}
				<div class="row">
					<div class="field grow">
						<label for="pname">Place name</label>
						<input id="pname" maxlength="60" placeholder="Smith home" bind:value={placeName} />
					</div>
					<div class="field grow">
						<label for="addr">Address</label>
						<input id="addr" maxlength="80" placeholder="12 Oak St" bind:value={address} />
						<span class="hint">Shown in WhatsApp only, never on public pages. Removed a week after.</span>
					</div>
				</div>
			{/if}

			{#if warning}
				<div class="warn-box" role="status">
					<p><b>{warning}</b> Building nights keep the default time and stay at the church.</p>
					<div class="field">
						<label for="reason">Reason for the change</label>
						<input id="reason" maxlength="200" placeholder="Temple trip needs an early start" bind:value={overrideReason} />
						<span class="hint">Shown to the ward admin and announcers.</span>
					</div>
				</div>
			{/if}

			{#each ['in_charge'] as const as slot (slot)}
				<div class="field">
					<span class="label" id={`${slot}-label`}>{slotLabel(g.kind, slot)}</span>
					<div class="chips" aria-labelledby={`${slot}-label`}>
						{#each people[slot] as name (name)}
							<span class="chip">{name}<button type="button" aria-label={`Remove ${name}`} onclick={() => removePerson(slot, name)}>×</button></span>
						{/each}
					</div>
					<div class="inline">
						<input list="year-names" placeholder="Type a name" aria-labelledby={`${slot}-label`}
							bind:value={draft[slot]} onkeydown={(e) => onKeyAdd(e, () => addPerson(slot))} />
						<button type="button" class="btn" onclick={() => addPerson(slot)}>Add</button>
					</div>
				</div>
			{/each}
			<datalist id="year-names">
				{#each yearNames as n (n)}<option value={n}></option>{/each}
			</datalist>

			<div class="field">
				<label for="notes">Notes</label>
				<textarea id="notes" maxlength="2000" bind:value={notes} placeholder="Bring work gloves"></textarea>
				<span class="hint">{notes.length}/2000 · The first 200 characters go in WhatsApp; the rest links to the group's page.</span>
			</div>
		</fieldset>

		{#if canEdit && g.status === 'planned'}
			<div class="actions">
				<button type="submit" class="btn primary" disabled={saving}>{saving ? 'Saving…' : 'Save'}</button>
				{#if saved}<span class="ok" role="status">Saved</span>{/if}
			</div>
			{#if saveError}<p class="error" role="alert">{saveError}</p>{/if}
		{/if}
	</form>

	{#if g.kind === 'lesson' && roles.length > 0}
		<section class="card">
			<h2>Sunday assignments · {formatDay(g.date)}</h2>
			{#each roles as role (role.id)}
				{@const list = assignedTo(role.id)}
				<div class="field">
					<span class="label">{role.name} <span class="hint">({list.length} of {role.slots})</span></span>
					<div class="chips">
						{#each list as a (a.id)}
							<span class="chip">{a.name?.display_name}{#if canEdit}<button type="button" aria-label={`Remove ${a.name?.display_name}`} onclick={() => removeAssignment(a.id)}>×</button>{/if}</span>
						{/each}
					</div>
					{#if canEdit && list.length < role.slots}
						<div class="inline">
							<input list="year-names" placeholder="Type a name" aria-label={`Add to ${role.name}`}
								bind:value={assignDraft[role.id]} onkeydown={(e) => onKeyAdd(e, () => addAssignment(role))} />
							<button type="button" class="btn" onclick={() => addAssignment(role)}>Add</button>
						</div>
					{/if}
				</div>
			{/each}
			<p class="hint">Assignments save as you add them.</p>
		</section>
	{/if}

	{#if actionError}<p class="error" role="alert">{actionError}</p>{/if}

	{#if canEdit}
		<section class="danger">
			{#if g.status === 'planned'}
				{#if confirming === 'cancel'}
					<span>Cancel this {KIND_LABEL[g.kind].toLowerCase()}?</span>
					<button type="button" class="btn danger" onclick={() => setStatus('cancelled')}>Yes, cancel it</button>
					<button type="button" class="btn" onclick={() => (confirming = null)}>Keep it</button>
				{:else}
					<button type="button" class="btn danger" onclick={() => (confirming = 'cancel')}>Cancel this {KIND_LABEL[g.kind].toLowerCase()}</button>
				{/if}
			{/if}
			{#if g.origin === 'manual'}
				{#if confirming === 'delete'}
					<span>Delete it for good?</span>
					<button type="button" class="btn danger" onclick={remove}>Yes, delete</button>
					<button type="button" class="btn" onclick={() => (confirming = null)}>Keep it</button>
				{:else}
					<button type="button" class="btn danger" onclick={() => (confirming = 'delete')}>Delete</button>
				{/if}
			{/if}
		</section>
	{/if}
{/if}

<style>
	.back {
		color: var(--accent);
		text-decoration: none;
		font-size: 0.92rem;
	}
	.head {
		display: grid;
		gap: 6px;
	}
	.eyebrow {
		font-size: 0.78rem;
		text-transform: uppercase;
		letter-spacing: 0.07em;
		color: var(--muted);
		font-weight: 600;
	}
	.banner {
		font-size: 0.9rem;
		padding: 8px 12px;
		border-radius: 8px;
		background: var(--soft);
	}
	.banner.bad {
		color: var(--bad);
	}
	.card {
		background: var(--surface);
		border: 1px solid var(--line);
		border-radius: 12px;
		padding: 16px;
		display: grid;
		gap: 14px;
	}
	.card h2 {
		font-size: 0.95rem;
	}
	fieldset {
		border: 0;
		margin: 0;
		padding: 0;
		display: grid;
		gap: 14px;
		min-width: 0;
	}
	.row {
		display: flex;
		flex-wrap: wrap;
		gap: 10px;
	}
	.row > .field {
		flex: 1 1 8rem;
	}
	.grow {
		flex: 1 1 14rem;
	}
	.inline {
		display: flex;
		gap: 8px;
	}
	.inline > :first-child {
		flex: 1;
		min-width: 0;
	}
	.chips {
		display: flex;
		flex-wrap: wrap;
		gap: 6px;
	}
	.chip {
		display: inline-flex;
		align-items: center;
		gap: 4px;
		background: var(--soft);
		border-radius: 999px;
		padding: 4px 6px 4px 12px;
		font-size: 0.9rem;
	}
	.chip button {
		font: inherit;
		border: 0;
		background: none;
		color: var(--muted);
		cursor: pointer;
		padding: 0 6px;
		font-size: 1.05rem;
		line-height: 1;
	}
	.hint {
		font-size: 0.78rem;
		color: var(--muted);
	}
	.warn-box {
		border-left: 3px solid var(--warn);
		background: var(--soft);
		padding: 10px 12px;
		border-radius: 0 8px 8px 0;
		display: grid;
		gap: 8px;
	}
	.warn-box p {
		color: var(--warn);
		font-size: 0.9rem;
	}
	.actions {
		display: flex;
		align-items: center;
		gap: 12px;
	}
	.ok {
		color: var(--good);
		font-size: 0.9rem;
	}
	.danger {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
		align-items: center;
		font-size: 0.92rem;
	}
</style>
