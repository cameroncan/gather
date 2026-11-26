<script lang="ts">
	import { onMount } from 'svelte';
	import { auth } from '../auth.svelte.ts';
	import { supabase } from '../supabase.ts';
	import { errorMessage, type GroupInfo } from '../groups.ts';
	import { saving, type Community } from './save.ts';

	type Person = { id: string; name: string; email: string; is_admin: boolean; auth_user_id: string | null };
	type Announcer = { community_id: string; priority: number; person_id: string };

	let { groups, communities }: { groups: GroupInfo[]; communities: Community[] } = $props();

	let people = $state<Person[]>([]);
	let leads = $state<Set<string>>(new Set()); // `${person}:${group}`
	let announcers = $state<Announcer[]>([]);
	let loadError = $state('');
	let rowError = $state<Record<string, string>>({});

	let newName = $state('');
	let newEmail = $state('');
	let newAdmin = $state(false);
	let addMsg = $state<{ ok: boolean; text: string } | null>(null);

	async function load() {
		const [p, l, a] = await Promise.all([
			supabase.from('people').select('id, name, email, is_admin, auth_user_id').order('name'),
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

	async function saveField(p: Person, field: 'name' | 'email', value: string) {
		value = value.trim();
		if (value === p[field]) return;
		if (!value) {
			rowError[p.id] = field === 'name' ? 'A name is needed.' : 'An email is needed.';
			return;
		}
		const err = await saving(supabase.from('people').update(field === 'name' ? { name: value } : { email: value }).eq('id', p.id));
		rowError[p.id] = err && /duplicate|already/i.test(err) ? 'Someone else already has that email.' : err;
		if (!err) p[field] = value;
	}

	async function setAdmin(p: Person, box: HTMLInputElement) {
		const value = box.checked;
		if (!value && p.id === auth.person?.id && !confirm('Remove your own admin access? You won’t see Settings any more.')) {
			box.checked = true;
			return;
		}
		const err = await saving(supabase.from('people').update({ is_admin: value }).eq('id', p.id));
		rowError[p.id] = err;
		if (err) box.checked = !value; // the value didn't change, so Svelte won't reset the box itself
		else {
			p.is_admin = value;
			if (p.id === auth.person?.id && auth.person) auth.person.is_admin = value;
		}
	}

	async function toggleLead(p: Person, g: GroupInfo) {
		const key = `${p.id}:${g.id}`;
		const on = !leads.has(key);
		const next = new Set(leads);
		if (on) next.add(key);
		else next.delete(key);
		leads = next;
		const err = await saving(
			on
				? supabase.from('group_leaders').insert({ person_id: p.id, group_id: g.id })
				: supabase.from('group_leaders').delete().eq('person_id', p.id).eq('group_id', g.id)
		);
		rowError[p.id] = err;
		if (err) await load();
	}

	async function remove(p: Person) {
		if (!confirm(`Remove ${p.name}? They won’t be able to sign in to Gather any more.`)) return;
		const err = await saving(supabase.from('people').delete().eq('id', p.id));
		rowError[p.id] = err;
		if (!err) people = people.filter((x) => x.id !== p.id);
	}

	async function add(e: SubmitEvent) {
		e.preventDefault();
		addMsg = null;
		const name = newName.trim();
		const email = newEmail.trim();
		if (!name || !email) return;
		const err = await saving(supabase.from('people').insert({ name, email, is_admin: newAdmin }));
		if (err) {
			addMsg = { ok: false, text: /duplicate|already/i.test(err) ? 'Someone already has that email.' : err };
			return;
		}
		addMsg = { ok: true, text: `${name} can now sign in with ${email}. Give them group access below.` };
		newName = '';
		newEmail = '';
		newAdmin = false;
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
				<h2>People</h2>
				<p class="st-sub">Everyone who can sign in. They plan the groups they lead; admins can do everything.</p>
			</header>
			<div class="st-scroll">
				<table class="st-table cards">
					<thead>
						<tr><th>Name</th><th>Email</th><th>Leads</th><th class="st-center">Admin</th><th></th></tr>
					</thead>
					<tbody>
						{#each people as p (p.id)}
							<tr>
								<td class="wide">
									<div class="cell">
										<input aria-label="Name" value={p.name} maxlength="80" onchange={(e) => saveField(p, 'name', e.currentTarget.value)} />
									</div>
								</td>
								<td class="wide">
									<div class="cell">
										<input aria-label="Email for {p.name}" type="email" value={p.email}
											onchange={(e) => saveField(p, 'email', e.currentTarget.value)} />
										{#if !p.auth_user_id}<span class="st-badge" title="They haven’t signed in yet">Not signed in yet</span>{/if}
									</div>
								</td>
								<td class="wide">
									<div class="leads">
										{#each byCommunity as c (c.community.id)}
											<div class="st-chips" role="group" aria-label="{c.community.name} groups {p.name} leads">
												{#each c.groups as g (g.id)}
													<button type="button" class="st-chip" aria-pressed={leads.has(`${p.id}:${g.id}`)}
														onclick={() => toggleLead(p, g)}>{g.name}</button>
												{/each}
											</div>
										{/each}
									</div>
									{#if rowError[p.id]}<p class="error small" role="alert">{rowError[p.id]}</p>{/if}
								</td>
								<td class="st-center">
									<label class="admin">
										<input type="checkbox" checked={p.is_admin} onchange={(e) => setAdmin(p, e.currentTarget)} />
										<span class="phone-only">Admin</span>
									</label>
								</td>
								<td class="st-nowrap">
									{#if p.id !== auth.person?.id}
										<button type="button" class="st-x" title="Remove {p.name}" aria-label="Remove {p.name}" onclick={() => remove(p)}>✕</button>
									{/if}
								</td>
							</tr>
						{/each}
					</tbody>
				</table>
			</div>

			<form class="st-add add-person" onsubmit={add}>
				<div class="field">
					<label for="np-name">Name</label>
					<input id="np-name" bind:value={newName} maxlength="80" placeholder="Sister Jones" required autocomplete="off" data-lpignore="true" data-1p-ignore />
				</div>
				<div class="field">
					<label for="np-email">Email</label>
					<input id="np-email" type="email" bind:value={newEmail} placeholder="name@example.com" required autocomplete="off" data-lpignore="true" data-1p-ignore />
				</div>
				<label class="st-check"><input type="checkbox" bind:checked={newAdmin} /> Admin</label>
				<button class="btn primary" type="submit">Add person</button>
			</form>
			{#if addMsg}<p class="st-msg" class:bad={!addMsg.ok} role="status">{addMsg.text}</p>{/if}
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

<style>
	.leads {
		display: grid;
		gap: 4px;
	}
	.admin {
		display: inline-flex;
		gap: 6px;
		align-items: center;
		cursor: pointer;
	}
	.phone-only {
		display: none;
	}
	.small {
		font-size: 0.82rem;
		margin-top: 4px;
	}
	.st-table td:nth-child(1) {
		min-width: 10rem;
	}
	.st-table td:nth-child(2) {
		min-width: 18rem;
	}
	/* Name and email cells are built the same way so their boxes sit at the same height */
	.cell {
		display: flex;
		align-items: center;
		gap: 6px;
		height: var(--st-row-h);
	}
	.cell input {
		flex: 1;
	}
	/* Name and Email are always the same width and side by side; on phones they stack */
	.add-person {
		display: grid;
		grid-template-columns: 1fr 1fr auto auto;
		align-items: end;
	}
	/* The table needs room for names, emails and the group chips; below that, each person is a card */
	@media (max-width: 860px) {
		.st-table thead {
			display: none;
		}
		.st-table tr {
			display: grid;
			grid-template-columns: 1fr auto;
			gap: 2px 8px;
			padding: 8px 0;
			border-bottom: 1px solid var(--line);
		}
		.st-table td {
			border: 0;
			padding: 2px 0;
		}
		.st-table td.wide {
			grid-column: 1 / -1;
		}
		.st-table td.st-center {
			text-align: left;
			padding-left: 8px;
		}
		.phone-only {
			display: inline;
			font-size: 0.86rem;
		}
		.st-table td:nth-child(1),
		.st-table td:nth-child(2) {
			min-width: 0;
		}
	}
	@media (max-width: 640px) {
		.add-person {
			grid-template-columns: 1fr auto;
		}
		.add-person > .field {
			grid-column: 1 / -1;
		}
	}
</style>
