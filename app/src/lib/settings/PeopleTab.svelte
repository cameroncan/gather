<script lang="ts">
	import { onMount } from 'svelte';
	import { auth } from '../auth.svelte.ts';
	import { supabase } from '../supabase.ts';
	import { errorMessage, type GroupInfo } from '../groups.ts';
	import { saving, type Community } from './save.ts';
	import { saveStatus } from '../plan/saveStatus.svelte.ts';
	import { formatDay } from '../dates.ts';

	type Person = {
		id: string;
		name: string;
		email: string;
		is_admin: boolean;
		auth_user_id: string | null;
		invited_at: string | null;
	};
	type Announcer = { community_id: string; priority: number; person_id: string };

	let { groups, communities }: { groups: GroupInfo[]; communities: Community[] } = $props();

	let people = $state<Person[]>([]);
	let leads = $state<Set<string>>(new Set()); // `${person}:${group}`
	let announcers = $state<Announcer[]>([]);
	let loadError = $state('');
	let filter = $state('');
	let flash = $state(''); // what the last change did, shown above the list

	async function load() {
		const [p, l, a] = await Promise.all([
			supabase.from('people').select('id, name, email, is_admin, auth_user_id, invited_at').order('name'),
			supabase.from('group_leaders').select('person_id, group_id'),
			supabase.from('announcers').select('community_id, priority, person_id')
		]);
		const err = p.error ?? l.error ?? a.error;
		if (err) {
			loadError = errorMessage(err);
			return;
		}
		people = (p.data ?? []) as Person[];
		leads = new Set((l.data ?? []).map((r) => `${r.person_id}:${r.group_id}`));
		announcers = a.data ?? [];
	}
	onMount(load);

	const byCommunity = $derived(
		communities.map((c) => ({ community: c, groups: groups.filter((g) => g.community.id === c.id) }))
	);

	// ---------------------------------------------------------------- the list
	const groupsOf = (personId: string) => groups.filter((g) => leads.has(`${personId}:${g.id}`)).map((g) => g.id);

	/** The groups someone leads, with a whole community shortened to "All Youth". */
	function leadTags(personId: string): string[] {
		const out: string[] = [];
		for (const c of byCommunity) {
			const mine = c.groups.filter((g) => leads.has(`${personId}:${g.id}`));
			if (mine.length > 1 && mine.length === c.groups.length) out.push(`All ${c.community.name}`);
			else out.push(...mine.map((g) => g.name));
		}
		return out;
	}

	function announcerTags(personId: string): string[] {
		return announcers
			.filter((a) => a.person_id === personId)
			.sort((a, b) => a.priority - b.priority)
			.map((a) => {
				const c = communities.find((x) => x.id === a.community_id)?.name ?? '';
				return a.priority === 1 ? `${c} announcer` : `${c} backup announcer`;
			});
	}

	const status = (p: Person) =>
		p.auth_user_id ? '' : p.invited_at ? `Invited ${formatDay(p.invited_at.slice(0, 10))}` : 'Not signed in yet';

	function initials(name: string) {
		const words = name.trim().split(/\s+/).filter(Boolean);
		const letters = words.length > 1 ? words[0][0] + words[words.length - 1][0] : (words[0] ?? '?').slice(0, 2);
		return letters.toUpperCase();
	}

	const shown = $derived.by(() => {
		const q = filter.trim().toLowerCase();
		if (!q) return people;
		// Name, email, or a group they lead ("priests" finds everyone leading the Priests)
		return people.filter((p) =>
			[p.name, p.email, ...leadTags(p.id), ...groups.filter((g) => leads.has(`${p.id}:${g.id}`)).map((g) => g.name)]
				.some((t) => t.toLowerCase().includes(q))
		);
	});

	// ---------------------------------------------------------------- the editor
	type Draft = { name: string; email: string; is_admin: boolean; leads: string[]; invite: boolean };
	let dialogEl = $state<HTMLDialogElement | null>(null);
	let editing = $state<Person | null>(null); // null while adding someone new
	let draft = $state<Draft | null>(null);
	let dlgError = $state('');
	let dlgNote = $state('');
	let busy = $state(false);

	const isSelf = $derived(!!editing && editing.id === auth.person?.id);
	const dirty = $derived.by(() => {
		if (!draft) return false;
		if (!editing) return true;
		const before = groupsOf(editing.id);
		return (
			draft.name.trim() !== editing.name ||
			draft.email.trim() !== editing.email ||
			draft.is_admin !== editing.is_admin ||
			draft.leads.length !== before.length ||
			draft.leads.some((g) => !before.includes(g))
		);
	});

	function open(p: Person | null) {
		editing = p;
		draft = p
			? { name: p.name, email: p.email, is_admin: p.is_admin, leads: groupsOf(p.id), invite: false }
			: { name: '', email: '', is_admin: false, leads: [], invite: true };
		dlgError = '';
		dlgNote = '';
		flash = '';
		dialogEl?.showModal();
		if (!p) queueMicrotask(() => dialogEl?.querySelector<HTMLInputElement>('#pp-name')?.focus());
	}

	function close() {
		dialogEl?.close();
		draft = null;
		editing = null;
	}

	function toggleGroup(id: string) {
		if (!draft) return;
		draft.leads = draft.leads.includes(id) ? draft.leads.filter((g) => g !== id) : [...draft.leads, id];
	}

	const tidy = (err: string) => (/duplicate|already/i.test(err) ? 'Someone else already has that email.' : err);

	/** Saves the dialog. Returns the person's id, or null if something went wrong (shown in the dialog). */
	async function save(): Promise<string | null> {
		if (!draft) return null;
		const name = draft.name.trim();
		const email = draft.email.trim();
		if (!name || !email) {
			dlgError = !name ? 'A name is needed.' : 'An email is needed.';
			return null;
		}
		if (isSelf && editing?.is_admin && !draft.is_admin &&
			!confirm('Remove your own admin access? You won’t see Settings any more.')) return null;

		busy = true;
		dlgError = '';
		saveStatus.begin();
		let id = editing?.id ?? null;
		let err = '';
		if (!id) {
			const ins = await supabase.from('people').insert({ name, email, is_admin: draft.is_admin }).select('id').single();
			if (ins.error) err = tidy(errorMessage(ins.error));
			else id = ins.data.id;
		} else if (name !== editing!.name || email !== editing!.email || draft.is_admin !== editing!.is_admin) {
			const up = await supabase.from('people').update({ name, email, is_admin: draft.is_admin }).eq('id', id);
			if (up.error) err = tidy(errorMessage(up.error));
		}

		if (id && !err) {
			const before = editing ? groupsOf(id) : [];
			const add = draft.leads.filter((g) => !before.includes(g));
			const drop = before.filter((g) => !draft!.leads.includes(g));
			const [a, d] = await Promise.all([
				add.length ? supabase.from('group_leaders').insert(add.map((g) => ({ person_id: id!, group_id: g }))) : null,
				drop.length ? supabase.from('group_leaders').delete().eq('person_id', id).in('group_id', drop) : null
			]);
			const e = a?.error ?? d?.error;
			if (e) err = errorMessage(e);
		}
		if (isSelf && !err && auth.person && draft) auth.person.is_admin = draft.is_admin;

		saveStatus.end(err || undefined);
		await load();
		busy = false;
		// Whatever was saved is now the starting point (a new person stays "editing" after the first save)
		editing = people.find((p) => p.id === id) ?? editing;
		if (err) {
			dlgError = err;
			return null;
		}
		return id;
	}

	async function saveAndClose(e: SubmitEvent) {
		e.preventDefault();
		if (!draft) return;
		const isNew = !editing;
		const invite = draft.invite;
		const name = draft.name.trim();
		const id = dirty ? await save() : editing?.id ?? null;
		if (!id) return;
		if (isNew && invite) {
			const inv = await supabase.rpc('invite_person', { p_person: id });
			flash = inv.error
				? `${name} was added, but the invitation didn’t go out (${errorMessage(inv.error)}). Open them to send it again.`
				: `${name} was added and emailed an invitation.`;
			await load();
		} else {
			flash = isNew ? `${name} was added. They can sign in with ${draft?.email.trim()}.` : '';
		}
		close();
	}

	async function sendInvite() {
		if (!draft || !editing) return;
		const id = dirty ? await save() : editing.id; // an edited address is saved first, so the email goes there
		if (!id) return;
		busy = true;
		const { error } = await supabase.rpc('invite_person', { p_person: id });
		busy = false;
		if (error) {
			dlgError = errorMessage(error);
			return;
		}
		dlgNote = `Invitation sent to ${editing.email}.`;
		await load();
		editing = people.find((p) => p.id === id) ?? editing;
	}

	async function remove() {
		if (!editing || isSelf) return;
		const p = editing;
		if (!confirm(`Remove ${p.name}? They won’t be able to sign in to Gather any more.`)) return;
		busy = true;
		const err = await saving(supabase.from('people').delete().eq('id', p.id));
		busy = false;
		if (err) {
			dlgError = err;
			return;
		}
		people = people.filter((x) => x.id !== p.id);
		flash = `${p.name} was removed.`;
		close();
		await load();
	}

	function announcer(community: string, priority: number) {
		return announcers.find((a) => a.community_id === community && a.priority === priority)?.person_id ?? '';
	}
	let announcerError = $state('');
	async function setAnnouncer(community: string, priority: number, person: string) {
		announcerError = '';
		const other = announcer(community, priority === 1 ? 2 : 1);
		if (person && person === other) {
			announcerError = 'Pick someone different for the backup.';
			announcers = [...announcers];
			return;
		}
		const err = await saving(
			person
				? supabase.from('announcers').upsert({ community_id: community, priority, person_id: person }, { onConflict: 'community_id,priority' })
				: supabase.from('announcers').delete().eq('community_id', community).eq('priority', priority)
		);
		announcerError = err;
		await load();
	}
</script>

{#if loadError}
	<p class="st-msg bad" role="alert">{loadError}</p>
{:else}
	<div class="st-stack">
		<section class="st-card">
			<header>
				<h2>People <span class="count">{people.length}</span></h2>
				<p class="st-sub">Everyone who can sign in. They plan the groups they lead; admins can do everything. Tap someone to change their details.</p>
			</header>
			<div class="tools">
				{#if people.length > 8}
					<input class="search" type="search" placeholder="Search" aria-label="Search people or groups" bind:value={filter} />
				{/if}
				<button type="button" class="btn primary" onclick={() => open(null)}>Add person</button>
			</div>
			{#if flash}<p class="st-msg" role="status">✓ {flash}</p>{/if}

			<ul class="people">
				{#each shown as p (p.id)}
					{@const tags = leadTags(p.id)}
					{@const roles = announcerTags(p.id)}
					{@const pending = status(p)}
					<li>
						<button type="button" class="person" onclick={() => open(p)} aria-label="Edit {p.name}">
							<span class="avatar" aria-hidden="true">{initials(p.name)}</span>
							<span class="who">
								<span class="name">{p.name}{#if p.id === auth.person?.id}<span class="you">{' (you)'}</span>{/if}</span>
								<span class="email">{p.email}</span>
							</span>
							<span class="tags">
								{#if p.is_admin}<span class="tag admin">Admin</span>{/if}
								{#each tags as t (t)}<span class="tag">{t}</span>{/each}
								{#each roles as r (r)}<span class="tag role">📣 {r}</span>{/each}
								{#if pending}<span class="tag pending">{pending}</span>{/if}
								{#if !p.is_admin && tags.length === 0 && roles.length === 0}<span class="tag none">No groups yet</span>{/if}
							</span>
							<span class="chev" aria-hidden="true">›</span>
						</button>
					</li>
				{:else}
					<li class="muted empty">{filter ? `No one matches “${filter}”.` : 'No one yet.'}</li>
				{/each}
			</ul>
		</section>

		<section class="st-card">
			<header>
				<h2>Announcers</h2>
				<p class="st-sub">Who posts each community’s WhatsApp announcements. The backup is asked if the first doesn’t send in time.</p>
			</header>
			<div class="st-grid2">
				{#each communities as c (c.id)}
					<div class="field">
						<span class="label">{c.name}</span>
						<div class="st-labelled">
							<label for="an1-{c.id}">Posts</label>
							<select id="an1-{c.id}" value={announcer(c.id, 1)} onchange={(e) => setAnnouncer(c.id, 1, e.currentTarget.value)}>
								<option value="">No one yet</option>
								{#each people as p (p.id)}<option value={p.id}>{p.name}</option>{/each}
							</select>
							<label for="an2-{c.id}">Backup</label>
							<select id="an2-{c.id}" value={announcer(c.id, 2)} onchange={(e) => setAnnouncer(c.id, 2, e.currentTarget.value)}>
								<option value="">No backup</option>
								{#each people as p (p.id)}<option value={p.id}>{p.name}</option>{/each}
							</select>
						</div>
					</div>
				{/each}
			</div>
			{#if announcerError}<p class="st-msg bad" role="alert">{announcerError}</p>{/if}
		</section>
	</div>
{/if}

<dialog bind:this={dialogEl} class="person-dialog" aria-labelledby="pp-title" onclose={() => { if (draft) close(); }}>
	{#if draft}
		<form onsubmit={saveAndClose}>
			<h2 id="pp-title">{editing ? editing.name : 'Add a person'}</h2>
			<div class="two">
				<div class="field">
					<label for="pp-name">Name</label>
					<input id="pp-name" bind:value={draft.name} maxlength="80" placeholder="Sister Jones" required autocomplete="off" data-lpignore="true" data-1p-ignore />
				</div>
				<div class="field">
					<label for="pp-email">Email</label>
					<input id="pp-email" type="email" bind:value={draft.email} placeholder="name@example.com" required autocomplete="off" data-lpignore="true" data-1p-ignore />
				</div>
			</div>

			<fieldset>
				<legend>Leads</legend>
				{#each byCommunity as c (c.community.id)}
					<div class="community">
						<span class="label">{c.community.name}</span>
						<div class="st-chips" role="group" aria-label="{c.community.name} groups">
							{#each c.groups as g (g.id)}
								<button type="button" class="st-chip" aria-pressed={draft.leads.includes(g.id)} onclick={() => toggleGroup(g.id)}>{g.name}</button>
							{/each}
						</div>
					</div>
				{/each}
			</fieldset>

			<label class="st-check"><input type="checkbox" bind:checked={draft.is_admin} /> Admin <span class="st-sub">(can change Settings and plan every group)</span></label>

			{#if !editing}
				<label class="st-check"><input type="checkbox" bind:checked={draft.invite} /> Email them an invitation to sign in</label>
			{:else if !editing.auth_user_id}
				<div class="invite">
					<span>
						<b>Not signed in yet.</b>
						{editing.invited_at ? `Invited ${formatDay(editing.invited_at.slice(0, 10))}.` : 'No invitation sent yet.'}
					</span>
					<button type="button" class="btn" disabled={busy} onclick={sendInvite}>
						{editing.invited_at ? 'Send again' : 'Send invitation'}
					</button>
				</div>
			{/if}

			{#if dlgNote}<p class="st-msg" role="status">✓ {dlgNote}</p>{/if}
			{#if dlgError}<p class="st-msg bad" role="alert">{dlgError}</p>{/if}

			<div class="actions">
				{#if editing && !isSelf}
					<button type="button" class="btn danger" disabled={busy} onclick={remove}>Remove</button>
				{/if}
				<span class="spacer"></span>
				<button type="button" class="btn" onclick={close}>{editing && !dirty ? 'Close' : 'Cancel'}</button>
				<button type="submit" class="btn primary" disabled={busy || (!!editing && !dirty)}>
					{busy ? 'Saving…' : editing ? 'Save' : 'Add person'}
				</button>
			</div>
		</form>
	{/if}
</dialog>

<style>
	.count {
		font-weight: 400;
		color: var(--muted);
		font-size: 0.9em;
		margin-left: 4px;
	}
	.tools {
		display: flex;
		flex-wrap: wrap;
		gap: 8px 10px;
		justify-content: flex-end;
		margin-bottom: 8px;
	}
	.search {
		flex: 1 1 8rem;
		max-width: 22rem;
		margin-right: auto;
	}

	/* ---------------------------------------------------------------- list */
	.people {
		list-style: none;
		margin: 0;
		padding: 0;
		border-top: 1px solid var(--line);
	}
	.people li {
		border-bottom: 1px solid var(--line);
	}
	.empty {
		padding: 14px 4px;
	}
	.person {
		all: unset;
		box-sizing: border-box;
		width: 100%;
		display: grid;
		grid-template-columns: auto minmax(10rem, 16rem) 1fr auto;
		align-items: center;
		gap: 4px 14px;
		padding: 10px 6px;
		cursor: pointer;
		border-radius: 8px;
	}
	.person:hover {
		background: var(--soft);
	}
	.person:focus-visible {
		outline: 2px solid var(--accent);
		outline-offset: -2px;
	}
	.avatar {
		width: 2.25rem;
		height: 2.25rem;
		border-radius: 50%;
		display: grid;
		place-items: center;
		font-size: 0.8rem;
		font-weight: 700;
		letter-spacing: 0.02em;
		background: var(--brand);
		color: var(--on-brand);
	}
	.who {
		display: grid;
		min-width: 0;
	}
	.name {
		font-weight: 600;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.you {
		font-weight: 400;
		color: var(--muted);
	}
	.email {
		font-size: 0.86rem;
		color: var(--muted);
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.tags {
		display: flex;
		flex-wrap: wrap;
		gap: 4px;
		min-width: 0;
	}
	.tag {
		font-size: 0.78rem;
		line-height: 1.35rem;
		padding: 0 9px;
		border-radius: 999px;
		background: var(--soft);
		border: 1px solid var(--line);
		white-space: nowrap;
	}
	.tag.admin {
		background: var(--brand);
		border-color: var(--brand);
		color: var(--on-brand);
		font-weight: 600;
	}
	.tag.role {
		background: color-mix(in srgb, var(--flame) 12%, var(--surface));
		border-color: color-mix(in srgb, var(--flame) 40%, var(--line));
	}
	.tag.pending {
		background: transparent;
		border-style: dashed;
		color: var(--warn);
	}
	.tag.none {
		background: transparent;
		color: var(--muted);
	}
	.chev {
		color: var(--muted);
		font-size: 1.3rem;
		line-height: 1;
		padding: 0 4px;
	}
	@media (max-width: 640px) {
		.person {
			grid-template-columns: auto 1fr auto;
		}
		.tags {
			grid-column: 2 / 3;
			grid-row: 2;
		}
		.chev {
			grid-row: 1 / 3;
			grid-column: 3;
		}
	}

	/* ---------------------------------------------------------------- dialog */
	.person-dialog {
		border: 1px solid var(--line);
		border-radius: 14px;
		padding: 0;
		width: min(34rem, calc(100vw - 32px));
		max-height: calc(100dvh - 32px);
		background: var(--surface);
		color: var(--fg);
		box-shadow: 0 18px 48px rgb(0 0 0 / 0.25);
	}
	.person-dialog::backdrop {
		background: rgb(0 0 0 / 0.35);
	}
	.person-dialog form {
		display: grid;
		gap: 16px;
		padding: 18px;
	}
	.person-dialog h2 {
		font-size: 1.1rem;
	}
	.two {
		display: grid;
		grid-template-columns: 1fr 1fr;
		gap: 10px;
	}
	fieldset {
		border: 0;
		padding: 0;
		margin: 0;
		display: grid;
		gap: 10px;
	}
	legend {
		font-weight: 600;
		padding: 0;
		margin-bottom: 8px;
	}
	.community {
		display: grid;
		gap: 4px;
	}
	.community .label {
		font-size: 0.82rem;
		color: var(--muted);
	}
	.invite {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 8px 12px;
		padding: 10px 12px;
		border-radius: 10px;
		background: var(--soft);
		font-size: 0.92rem;
	}
	.actions {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
		align-items: center;
	}
	.spacer {
		flex: 1;
	}
	@media (max-width: 520px) {
		.two {
			grid-template-columns: 1fr;
		}
	}
</style>
