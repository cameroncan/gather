<script lang="ts">
	// The parent page: what's coming up for a group (or a whole community), for anyone holding the
	// link. No sign-in. It never shows home addresses (the database leaves them out).
	import { page } from '$app/state';
	import { supabase } from '#lib/supabase.ts';
	import {
		addDays,
		assignmentsFor,
		blackoutText,
		groupNames,
		itemTitle,
		joinNames,
		KIND_LABEL,
		linkUrls,
		longDate,
		peopleLabel,
		timeRange,
		type PublicItem,
		type PublicSchedule
	} from '#lib/public/schedule.ts';

	const WEEKS = 8;
	const token = $derived(page.params.token ?? '');
	const urls = $derived(linkUrls(location.origin, token));

	let schedule = $state<PublicSchedule | null>(null);
	let status = $state<'loading' | 'ready' | 'gone' | 'error'>('loading');
	let weeks = $state(WEEKS);
	let copied = $state(false);

	async function load(span: number) {
		const { data, error } = await supabase.rpc('public_schedule', {
			p_token: token,
			p_from: null as unknown as string,
			p_to: schedule ? addDays(schedule.today, span * 7) : (null as unknown as string)
		});
		if (error) {
			status = 'error';
			return;
		}
		if (!data) {
			status = 'gone';
			return;
		}
		schedule = data as unknown as PublicSchedule;
		status = 'ready';
	}

	$effect(() => {
		void load(WEEKS);
	});

	async function more() {
		weeks += WEEKS;
		await load(weeks);
	}

	type Day = { date: string; items: PublicItem[]; notes: string[] };
	const days = $derived.by((): Day[] => {
		if (!schedule) return [];
		const byDate = new Map<string, Day>();
		const day = (date: string) => byDate.get(date) ?? byDate.set(date, { date, items: [], notes: [] }).get(date)!;
		for (const it of schedule.items) day(it.date).items.push(it);
		for (const b of schedule.blackouts) day(b.date).notes.push(blackoutText(b));
		return [...byDate.values()].sort((a, b) => a.date.localeCompare(b.date));
	});

	function withOthers(it: PublicItem): string {
		if (!schedule) return '';
		if (schedule.scope === 'community') return joinNames(groupNames(schedule, it.groups));
		const others = groupNames(schedule, it.groups, schedule.shown_groups);
		return others.length ? `With ${joinNames(others)}` : '';
	}

	const mapUrl = (address: string) => `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(address)}`;

	async function copyFeed() {
		try {
			await navigator.clipboard.writeText(urls.feed);
			copied = true;
			setTimeout(() => (copied = false), 2500);
		} catch {
			prompt('Copy this calendar link:', urls.feed);
		}
	}
</script>

<svelte:head>
	<title>{schedule ? `${schedule.title} · Gather` : 'Gather'}</title>
	<meta name="robots" content="noindex, nofollow" />
	<meta name="referrer" content="no-referrer" />
</svelte:head>

<div class="public">
	{#if status === 'loading'}
		<p class="muted">Loading…</p>
	{:else if status === 'gone'}
		<h1>This link no longer works</h1>
		<p>Ask your leaders for the current link.</p>
	{:else if status === 'error'}
		<h1>Couldn’t load the plans</h1>
		<p class="muted">Check your connection and reload the page.</p>
	{:else if schedule}
		<section class="head">
			<h1>{schedule.title}</h1>
			<p class="muted">
				{schedule.scope === 'community' ? 'Every group' : schedule.community.name} · what’s coming up. Plans can
				change, and this page always shows the latest.
			</p>
		</section>

		<details class="subscribe">
			<summary>Add to your calendar</summary>
			<p class="muted small">Subscribe once and changes show up on their own (Google can take up to a day to catch up).</p>
			<div class="buttons">
				<a class="btn" href={urls.webcal}>iPhone, iPad or Mac</a>
				<a class="btn" href={urls.google} target="_blank" rel="noopener">Google Calendar</a>
				<button type="button" class="btn" onclick={copyFeed}>{copied ? 'Copied' : 'Copy link (Outlook, others)'}</button>
			</div>
			<p class="muted small">
				Google Calendar on an Android phone: open the Google link on a computer once; it then shows on the phone too.
			</p>
		</details>

		{#if days.length === 0}
			<p class="muted">Nothing planned in the next {weeks} weeks yet.</p>
		{/if}

		<ol class="days">
			{#each days as d (d.date)}
				<li class="day" class:today={d.date === schedule.today}>
					<h2>{d.date === schedule.today ? 'Today' : d.date === addDays(schedule.today, 1) ? 'Tomorrow' : ''}{d.date === schedule.today || d.date === addDays(schedule.today, 1) ? ' · ' : ''}{longDate(d.date)}</h2>
					{#each d.notes as note (note)}
						<p class="note">{note}</p>
					{/each}
					{#each d.items as it (it.id)}
						{@const time = timeRange(it)}
						{@const others = withOthers(it)}
						{@const roles = assignmentsFor(schedule, it)}
						{@const label = [it.title?.trim() ? KIND_LABEL[it.kind] : '', others].filter(Boolean).join(' · ')}
						<article class="item" class:cancelled={it.status === 'cancelled'}>
							{#if label || it.status === 'cancelled'}
								<p class="kind">
									{label}
									{#if it.status === 'cancelled'}<span class="tag">Cancelled</span>{/if}
								</p>
							{/if}
							<h3>{itemTitle(it)}</h3>
							{#if !it.title?.trim() && it.status === 'planned'}
								<p class="muted">Details to come</p>
							{/if}
							{#if time || it.place}
								<p>
									{time}{#if time && it.place}{' · '}{/if}{it.place ?? ''}
									{#if it.address && !it.in_building}
										<br /><a href={mapUrl(it.address)} target="_blank" rel="noopener">{it.address}</a>
									{/if}
								</p>
							{/if}
							{#if it.people.length}
								<p><span class="muted">{peopleLabel(it.kind)}:</span> {it.people.join(', ')}</p>
							{/if}
							{#each roles as r (r.group + r.role)}
								<p>
									<span class="muted">{schedule.scope === 'community' ? `${groupNames(schedule, [r.group])[0]} · ` : ''}{r.role}:</span>
									{r.names.join(', ')}
								</p>
							{/each}
							{#if it.notes?.trim()}
								<p class="notes">{it.notes.trim()}</p>
							{/if}
							{#if it.lesson_url}
								<p><a href={it.lesson_url} target="_blank" rel="noopener">Read the lesson</a></p>
							{/if}
						</article>
					{/each}
				</li>
			{/each}
		</ol>

		{#if addDays(schedule.today, weeks * 7) < addDays(schedule.today, 364)}
			<button type="button" class="btn more" onclick={more}>Show {WEEKS} more weeks</button>
		{/if}
	{/if}
</div>

<style>
	:global(body .shell:has(.public)) {
		max-width: 640px;
	}
	.public {
		display: grid;
		gap: 16px;
	}
	.head h1 {
		margin-bottom: 4px;
	}
	.head p {
		margin: 0;
	}
	.small {
		font-size: 0.88rem;
	}
	.subscribe {
		background: var(--surface);
		border: 1px solid var(--line);
		border-radius: 12px;
		padding: 12px 16px;
	}
	.subscribe summary {
		font-weight: 600;
		cursor: pointer;
	}
	.subscribe p {
		margin: 10px 0 0;
	}
	.buttons {
		display: flex;
		flex-wrap: wrap;
		gap: 8px;
		margin-top: 10px;
	}
	.btn {
		font: inherit;
		font-size: 0.92rem;
		padding: 8px 12px;
		border-radius: 8px;
		border: 1px solid var(--line);
		background: var(--bg);
		color: var(--fg);
		text-decoration: none;
		cursor: pointer;
	}
	.more {
		justify-self: start;
	}
	.days {
		list-style: none;
		margin: 0;
		padding: 0;
		display: grid;
		gap: 18px;
	}
	.day {
		display: grid;
		gap: 8px;
	}
	.day h2 {
		font-size: 1rem;
		margin: 0;
	}
	.day.today h2 {
		color: var(--accent);
	}
	.note {
		margin: 0;
		padding: 8px 12px;
		border-radius: 8px;
		background: var(--soft);
		color: var(--muted);
	}
	.item {
		background: var(--surface);
		border: 1px solid var(--line);
		border-radius: 12px;
		padding: 12px 16px;
	}
	.item p {
		margin: 4px 0 0;
	}
	.item h3 {
		margin: 2px 0 0;
		font-size: 1.1rem;
	}
	.kind {
		font-size: 0.82rem;
		color: var(--muted);
		margin: 0 !important;
		display: flex;
		align-items: center;
		gap: 8px;
		flex-wrap: wrap;
	}
	.tag {
		font-size: 0.75rem;
		font-weight: 700;
		color: var(--bad);
		border: 1px solid currentColor;
		border-radius: 999px;
		padding: 0 8px;
	}
	.notes {
		white-space: pre-line;
		overflow-wrap: anywhere;
	}
	.cancelled h3 {
		text-decoration: line-through;
		color: var(--muted);
	}
</style>
