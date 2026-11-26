<script lang="ts">
	// Announcements: what's due, what went out, previews, and asking for an update after a late change.
	import { auth } from '#lib/auth.svelte.ts';
	import { supabase } from '#lib/supabase.ts';
	import { errorMessage } from '#lib/groups.ts';
	import { addDays, formatDay, todayInWard } from '#lib/dates.ts';
	import PushSetting from '#lib/announce/PushSetting.svelte';
	import { ANNOUNCEMENT_COLUMNS, formatInstant, peopleNames, TYPE_LABEL, type Announcement, type Status } from '#lib/announce/load.ts';

	type Community = { id: string; name: string; sort: number };
	type Card = {
		community: Community;
		announcers: string[];
		canAnnounce: boolean;
		canAskUpdate: boolean;
		nextDigest: string | null; // the day it goes out
		items: Announcement[];
	};

	const STATUS: Record<Status, { label: string; tone: '' | 'good' | 'warn' }> = {
		pending: { label: 'Due', tone: 'warn' },
		notified_primary: { label: 'Waiting to be sent', tone: 'warn' },
		notified_backup: { label: 'Waiting · backup asked', tone: 'warn' },
		sent: { label: 'Sent', tone: 'good' },
		skipped: { label: 'Skipped', tone: '' },
		missed: { label: 'Not sent', tone: '' }
	};

	const today = todayInWard();
	const tomorrow = addDays(today, 1);
	let cards = $state<Card[]>([]);
	let names = $state<Map<string, string>>(new Map());
	let loadError = $state('');
	let ready = $state(false);

	/** The next day (today included) that falls on `weekday` (0 = Sunday). */
	function nextWeekday(weekday: number): string {
		for (let i = 0; i < 7; i++) {
			const d = addDays(today, i);
			if (new Date(d + 'T12:00:00').getDay() === weekday) return d;
		}
		return today;
	}

	async function load(personId: string, isAdmin: boolean) {
		loadError = '';
		const [c, an, gl, cs, rows] = await Promise.all([
			supabase.from('communities').select('id, name, sort').order('sort'),
			supabase.from('announcers').select('community_id, priority, person_id').order('priority'),
			supabase.from('group_leaders').select('group:groups(community_id)').eq('person_id', personId),
			supabase
				.from('community_schedules')
				.select('community_id, digest_weekday, version:schedule_versions(effective_from)'),
			supabase
				.from('announcements')
				.select(ANNOUNCEMENT_COLUMNS)
				.gte('covers_to', addDays(today, -14))
				.order('due_at', { ascending: false })
				.limit(60)
		]);
		const err = c.error ?? an.error ?? gl.error ?? cs.error ?? rows.error;
		if (err) {
			loadError = errorMessage(err);
			return;
		}
		const items = (rows.data ?? []) as Announcement[];
		names = await peopleNames([...(an.data ?? []).map((x) => x.person_id), ...items.map((x) => x.sent_by)]);
		const leads = new Set((gl.data ?? []).map((x) => x.group?.community_id));

		cards = (c.data ?? []).map((community) => {
			const mine = (an.data ?? []).filter((x) => x.community_id === community.id);
			const schedule = (cs.data ?? [])
				.filter((x) => x.community_id === community.id && x.version && x.version.effective_from <= today)
				.sort((x, y) => (x.version!.effective_from < y.version!.effective_from ? 1 : -1))[0];
			const canAnnounce = isAdmin || mine.some((x) => x.person_id === personId);
			return {
				community,
				announcers: mine.map((x) => x.person_id),
				canAnnounce,
				canAskUpdate: canAnnounce || leads.has(community.id),
				nextDigest: schedule ? nextWeekday(schedule.digest_weekday) : null,
				items: items.filter((x) => x.community_id === community.id)
			};
		});
		ready = true;
	}

	$effect(() => {
		if (auth.person) void load(auth.person.id, auth.person.is_admin);
	});

	function describe(a: Announcement): string {
		if (a.type === 'digest') return `${formatDay(a.covers_from)} – ${formatDay(a.covers_to)}`;
		if (a.type === 'reminder') return `For ${formatDay(a.covers_from)}`;
		return a.note ?? (a.covers_from === a.covers_to ? formatDay(a.covers_from) : `${formatDay(a.covers_from)} – ${formatDay(a.covers_to)}`);
	}

	// Asking for an update
	let askFor = $state<string | null>(null);
	let askNote = $state('');
	let askTo = $state(tomorrow);
	let askMsg = $state<{ ok: boolean; text: string; id?: string } | null>(null);
	let asking = $state(false);

	async function askUpdate(e: SubmitEvent, community: Community) {
		e.preventDefault();
		asking = true;
		askMsg = null;
		const { data, error } = await supabase.rpc('request_update', {
			p_community: community.id,
			p_to: askTo,
			p_note: askNote.trim()
		});
		asking = false;
		if (error) {
			askMsg = { ok: false, text: errorMessage(error) };
			return;
		}
		askMsg = { ok: true, text: 'The announcer has been told.', id: data as string };
		askNote = '';
		if (auth.person) await load(auth.person.id, auth.person.is_admin);
	}
</script>

<div class="page">
	<header class="head">
		<h1>Announcements</h1>
		<p class="muted">
			Gather writes each community’s WhatsApp announcements: a weekly one, and a reminder the day before anything
			happens. The announcer gets an email, checks the message and posts it.
		</p>
	</header>

	{#if loadError}
		<p class="error" role="alert">{loadError}</p>
	{:else if !ready}
		<p class="muted">Loading…</p>
	{:else}
		{#if cards.some((c) => c.canAnnounce)}<PushSetting />{/if}
		{#each cards as card (card.community.id)}
			{@const c = card.community}
			<section class="card">
				<header>
					<h2>{c.name}</h2>
					<p class="muted small">
						{#if card.announcers.length}
							Posted by {card.announcers.map((id) => names.get(id) ?? 'someone').join(', then ')}
						{:else}
							No announcer yet{auth.person?.is_admin ? '' : ': ask an admin'}.{#if auth.person?.is_admin}
								<a href="/settings?tab=people">Choose one</a>{/if}
						{/if}
					</p>
				</header>

				<div class="previews">
					{#if card.nextDigest}
						<a class="btn" href="/a/preview?c={c.id}&type=digest&from={addDays(card.nextDigest, 1)}&to={addDays(card.nextDigest, 7)}">
							Preview {formatDay(card.nextDigest)}’s weekly announcement
						</a>
					{/if}
					<a class="btn" href="/a/preview?c={c.id}&type=reminder&from={tomorrow}&to={tomorrow}">Preview tomorrow’s reminder</a>
				</div>

				{#if card.items.length}
					<ul class="list">
						{#each card.items as a (a.id)}
							<li>
								<a href="/a/{a.id}">
									<span class="what"><strong>{TYPE_LABEL[a.type]}</strong> · {describe(a)}</span>
									<span class="chip {STATUS[a.status].tone}">
										{STATUS[a.status].label}{a.status === 'sent' && a.sent_by ? ` by ${names.get(a.sent_by) ?? 'someone'}` : ''}
									</span>
									<span class="when muted small">
										{a.status === 'sent' && a.sent_at ? formatInstant(a.sent_at) : `Due ${formatInstant(a.due_at)}`}
									</span>
								</a>
							</li>
						{/each}
					</ul>
				{:else}
					<p class="muted small">Nothing in the last two weeks.</p>
				{/if}

				{#if card.canAskUpdate}
					{#if askFor !== c.id}
						<button class="link" type="button" onclick={() => { askFor = c.id; askMsg = null; askTo = tomorrow; }}>
							Changed something at the last minute? Ask for an update
						</button>
					{:else}
						<form class="ask" onsubmit={(e) => askUpdate(e, c)}>
							<p class="small">
								The announcer gets an email and posts an update with what changed since the last message.
							</p>
							<div class="row">
								<div class="field grow">
									<label for="ask-note-{c.id}">What changed (optional)</label>
									<input id="ask-note-{c.id}" maxlength="200" bind:value={askNote} placeholder="Wednesday moved to the gym" />
								</div>
								<div class="field">
									<label for="ask-to-{c.id}">Up to</label>
									<input id="ask-to-{c.id}" type="date" min={today} max={addDays(today, 7)} bind:value={askTo} required />
								</div>
							</div>
							<div class="row">
								<button class="btn primary" type="submit" disabled={asking}>Tell the announcer</button>
								<button class="btn" type="button" onclick={() => (askFor = null)}>Cancel</button>
							</div>
							{#if askMsg}
								<p class="msg" class:bad={!askMsg.ok} role="status">
									{askMsg.text}{#if askMsg.id}{' '}<a href="/a/{askMsg.id}">See the update</a>{/if}
								</p>
							{/if}
						</form>
					{/if}
				{/if}
			</section>
		{/each}
	{/if}
</div>

<style>
	.page {
		display: grid;
		gap: 16px;
	}
	.head {
		display: grid;
		gap: 6px;
	}
	.card {
		background: var(--surface);
		border: 1px solid var(--line);
		border-radius: 12px;
		padding: 16px;
		display: grid;
		gap: 12px;
	}
	.card h2 {
		font-size: 1.1rem;
	}
	.small {
		font-size: 0.86rem;
	}
	.previews {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
	}
	.list {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
	}
	.list li + li {
		border-top: 1px solid var(--line);
	}
	.list a {
		display: grid;
		grid-template-columns: 1fr auto;
		gap: 2px 10px;
		padding: 9px 2px;
		color: inherit;
		text-decoration: none;
		align-items: center;
	}
	.list a:hover .what {
		text-decoration: underline;
	}
	.when {
		grid-column: 1 / -1;
	}
	.chip {
		font-size: 0.75rem;
		padding: 1px 8px;
		border-radius: 999px;
		border: 1px solid var(--line);
		color: var(--muted);
		white-space: nowrap;
	}
	.chip.good {
		color: var(--good);
		border-color: var(--good);
	}
	.chip.warn {
		color: var(--warn);
		border-color: var(--warn);
	}
	.ask {
		display: grid;
		gap: 10px;
		border-top: 1px solid var(--line);
		padding-top: 12px;
	}
	.row {
		display: flex;
		flex-wrap: wrap;
		gap: 10px;
		align-items: end;
	}
	.grow {
		flex: 1 1 16rem;
	}
	.msg {
		font-size: 0.9rem;
	}
	.card > :global(button.link) {
		justify-self: start;
		text-align: left;
	}
	.msg.bad {
		color: var(--bad);
	}
</style>
