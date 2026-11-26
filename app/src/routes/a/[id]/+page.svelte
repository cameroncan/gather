<script lang="ts">
	// The send page. The announcer's email links here: check the message, tap Send in WhatsApp,
	// pick the community's Announcements group, send. The text is rebuilt from the latest plans at
	// the moment Send is tapped, and recorded as sent.
	//
	// /a/preview?c=<community>&type=digest|reminder&from=YYYY-MM-DD&to=YYYY-MM-DD shows a preview of
	// an announcement that isn't due yet (no sending).
	import { page } from '$app/state';
	import { auth } from '#lib/auth.svelte.ts';
	import { supabase } from '#lib/supabase.ts';
	import { errorMessage } from '#lib/groups.ts';
	import { formatDay } from '#lib/dates.ts';
	import { splitParts, waLink, type AnnouncementType } from '#lib/announce/render.ts';
	import {
		formatInstant,
		loadAnnouncement,
		peopleNames,
		prepare,
		TYPE_LABEL,
		whatsappHtml,
		type Announcement,
		type Prepared
	} from '#lib/announce/load.ts';

	const NO_ID = '00000000-0000-0000-0000-000000000000';

	let a = $state<Announcement | null>(null);
	let prepared = $state<Prepared | null>(null);
	let canSend = $state(false);
	let sentByName = $state('');
	let loadError = $state('');
	let actionError = $state('');
	let busy = $state(false);
	let copied = $state<number | null>(null);
	let sendAgain = $state(false);

	const isPreview = $derived(page.params.id === 'preview');
	const parts = $derived(prepared ? splitParts(prepared.built) : []);
	const sent = $derived(a?.status === 'sent');
	const closed = $derived(a?.status === 'skipped' || a?.status === 'missed');

	function previewAnnouncement(): Announcement {
		const q = page.url.searchParams;
		const from = q.get('from') ?? '';
		return {
			id: NO_ID,
			community_id: q.get('c') ?? '',
			type: (q.get('type') as AnnouncementType) ?? 'digest',
			covers_from: from,
			covers_to: q.get('to') ?? from,
			due_at: new Date().toISOString(),
			status: 'pending',
			note: null,
			sent_at: null,
			sent_by: null,
			sent_via: null,
			snapshot_text: null,
			community: null
		};
	}

	async function load() {
		loadError = '';
		try {
			let row: Announcement;
			if (isPreview) {
				row = previewAnnouncement();
				const { data } = await supabase.from('communities').select('name').eq('id', row.community_id).maybeSingle();
				if (!data) throw new Error('That community doesn’t exist.');
				row.community = data;
			} else {
				row = await loadAnnouncement(page.params.id!);
			}
			const [p, can, names] = await Promise.all([
				prepare(row),
				isPreview
					? Promise.resolve({ data: false })
					: supabase.rpc('can_announce', { p_community: row.community_id }),
				peopleNames([row.sent_by])
			]);
			a = row;
			prepared = p;
			canSend = !!can.data;
			sentByName = row.sent_by ? (names.get(row.sent_by) ?? 'someone') : '';
		} catch (e) {
			loadError = errorMessage(e as Error);
		}
	}

	$effect(() => {
		if (auth.person && page.params.id) void load();
	});

	async function record(text: string, data: unknown, via: 'wa_link' | 'copy') {
		const { error } = await supabase.rpc('record_announcement_sent', {
			p_id: a!.id,
			p_text: text,
			p_data: data as never,
			p_via: via
		});
		if (error) throw new Error(errorMessage(error));
	}

	/** Rebuilds from the latest plans, records it as sent, and opens WhatsApp with the text. */
	async function sendPart(i: number) {
		if (!a || busy) return;
		busy = true;
		actionError = '';
		try {
			const fresh = await prepare(a);
			prepared = fresh;
			const texts = splitParts(fresh.built);
			const text = texts[Math.min(i, texts.length - 1)];
			await record(fresh.built.text, fresh.data, 'wa_link');
			window.location.href = waLink(text);
			await load();
		} catch (e) {
			actionError = errorMessage(e as Error);
		} finally {
			busy = false;
		}
	}

	async function copyPart(i: number) {
		actionError = '';
		try {
			const fresh = await prepare(a!);
			prepared = fresh;
			const texts = splitParts(fresh.built);
			await navigator.clipboard.writeText(texts[Math.min(i, texts.length - 1)]);
			copied = i;
		} catch (e) {
			actionError = 'Couldn’t copy. Select the text in the preview and copy it instead.';
			console.error(e);
		}
	}

	async function iSentIt() {
		if (!a || !prepared) return;
		busy = true;
		actionError = '';
		try {
			await record(prepared.built.text, prepared.data, 'copy');
			copied = null;
			await load();
		} catch (e) {
			actionError = errorMessage(e as Error);
		} finally {
			busy = false;
		}
	}

	async function undo() {
		if (!a || !confirm('Mark this as not sent? Your announcer or backup will see it as waiting again.')) return;
		const { error } = await supabase.rpc('undo_announcement_sent', { p_id: a.id });
		if (error) actionError = errorMessage(error);
		sendAgain = false;
		await load();
	}

	async function skip() {
		if (!a || !confirm('Don’t post this one? Nobody will be reminded about it again.')) return;
		const { error } = await supabase.rpc('skip_announcement', { p_id: a.id });
		if (error) actionError = errorMessage(error);
		await load();
	}

	const subtitle = $derived.by(() => {
		if (!a) return '';
		if (a.type === 'digest') return `${formatDay(a.covers_from)} – ${formatDay(a.covers_to)}`;
		if (a.type === 'reminder') return `For ${formatDay(a.covers_from)}`;
		return a.covers_from === a.covers_to ? formatDay(a.covers_from) : `${formatDay(a.covers_from)} – ${formatDay(a.covers_to)}`;
	});
</script>

<div class="announce">
	<p class="back"><a href="/announce">← Announcements</a></p>

	{#if loadError}
		<p class="error" role="alert">{loadError}</p>
	{:else if !a || !prepared}
		<p class="muted">Loading…</p>
	{:else}
		<header>
			<h1>{a.community?.name} {TYPE_LABEL[a.type].toLowerCase()}</h1>
			<p class="muted">{subtitle}</p>
		</header>

		{#if isPreview}
			<p class="status">Preview. This is what it would say with today’s plans; it’s built again when it’s sent.</p>
		{:else if sent}
			<p class="status good" role="status">
				✓ Sent by {sentByName}, {formatInstant(a.sent_at!)}{a.sent_via === 'copy' ? ' (copied)' : ''}.
			</p>
		{:else if a.status === 'skipped'}
			<p class="status">Skipped. It won’t be posted.</p>
		{:else if a.status === 'missed'}
			<p class="status warn">Not sent, and its day has passed.</p>
		{:else}
			<p class="status">
				Due {formatInstant(a.due_at)}{a.status === 'notified_backup' ? ' · the backup has been asked too' : ''}.
			</p>
		{/if}

		{#if a.note && a.type === 'update'}<p class="note">“{a.note}”</p>{/if}

		{#if prepared.built.gaps.length}
			<div class="gaps" role="note">
				<strong>Still to fill in</strong>
				<ul>
					{#each prepared.built.gaps as g (g.group + g.text)}
						<li><span class="grp">{g.group}</span> · {g.text}</li>
					{/each}
				</ul>
				<p class="muted small">
					Leaders fill these in on the <a href="/plan">Plan</a> page. The message picks up changes when it’s sent.
				</p>
			</div>
		{/if}

		{#if actionError}<p class="error" role="alert">{actionError}</p>{/if}

		{#each parts as text, i (i)}
			<section class="part">
				{#if parts.length > 1}<h2>Part {i + 1} of {parts.length}</h2>{/if}
				<div class="bubble">{@html whatsappHtml(text)}</div>

				{#if canSend && !closed && !isPreview}
					{#if !sent || sendAgain}
						<div class="actions">
							<button class="btn primary big" type="button" disabled={busy} onclick={() => sendPart(i)}>
								{busy ? 'Opening WhatsApp…' : parts.length > 1 ? `Send part ${i + 1} in WhatsApp` : 'Send in WhatsApp'}
							</button>
							<button class="btn" type="button" onclick={() => copyPart(i)}>Copy text</button>
							{#if copied === i}
								<button class="btn" type="button" disabled={busy} onclick={iSentIt}>I posted it</button>
								<span class="muted small">Copied. Paste it into the Announcements group, then tap “I posted it”.</span>
							{/if}
						</div>
					{/if}
				{/if}
			</section>
		{/each}

		{#if canSend && !isPreview}
			<div class="after">
				{#if sent}
					{#if !sendAgain}
						<button class="link" type="button" onclick={() => (sendAgain = true)}>Send it again</button>
						<span class="muted">·</span>
					{/if}
					<button class="link" type="button" onclick={undo}>I didn’t actually send it</button>
				{:else if !closed}
					<p class="muted small">
						WhatsApp opens with the message filled in. Pick the {a.community?.name} Announcements group and tap Send.
					</p>
					<button class="link" type="button" onclick={skip}>Don’t post this one</button>
				{/if}
			</div>
		{:else if !isPreview && !closed && !sent}
			<p class="muted small">Only the {a.community?.name} announcers post this.</p>
		{/if}
	{/if}
</div>

<style>
	.announce {
		display: grid;
		gap: 14px;
		max-width: 640px;
	}
	.back {
		font-size: 0.9rem;
	}
	.back a {
		color: var(--muted);
		text-decoration: none;
	}
	header {
		display: grid;
		gap: 2px;
	}
	.status {
		padding: 10px 14px;
		border-radius: 10px;
		background: var(--soft);
		font-size: 0.95rem;
	}
	.status.good {
		color: var(--good);
		font-weight: 600;
	}
	.status.warn {
		color: var(--warn);
	}
	.note {
		font-style: italic;
	}
	.gaps {
		border-left: 3px solid var(--warn);
		background: var(--soft);
		border-radius: 0 10px 10px 0;
		padding: 10px 14px;
		display: grid;
		gap: 6px;
		font-size: 0.92rem;
	}
	.gaps ul {
		margin: 0;
		padding-left: 18px;
	}
	.grp {
		font-weight: 600;
	}
	.part {
		display: grid;
		gap: 10px;
	}
	.part h2 {
		font-size: 0.95rem;
		color: var(--muted);
	}
	/* Looks like a WhatsApp message so the announcer sees what parents will see */
	.bubble {
		background: #dcf8c6;
		color: #111b21;
		border-radius: 10px 10px 10px 2px;
		padding: 10px 12px;
		white-space: pre-wrap;
		overflow-wrap: anywhere;
		font-size: 0.95rem;
		line-height: 1.45;
		box-shadow: 0 1px 1px rgb(0 0 0 / 0.08);
	}
	@media (prefers-color-scheme: dark) {
		.bubble {
			background: #005c4b;
			color: #e9edef;
		}
	}
	.bubble :global(a) {
		color: inherit;
	}
	.actions {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
		align-items: center;
	}
	.big {
		font-size: 1.05rem;
		padding: 12px 20px;
		flex: 1 1 14rem;
	}
	.after {
		display: flex;
		flex-wrap: wrap;
		gap: 6px 10px;
		align-items: baseline;
	}
	.small {
		font-size: 0.85rem;
	}
</style>
