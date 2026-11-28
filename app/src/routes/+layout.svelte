<script lang="ts">
	import favicon from '#lib/assets/favicon.svg';
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { auth } from '#lib/auth.svelte.ts';
	import { syncPush } from '#lib/announce/push.ts';
	import type { LayoutProps } from './$types';

	let { children }: LayoutProps = $props();

	$effect(() => {
		void auth.start();
	});

	// Keep phone notifications alive: browsers sometimes drop a subscription without telling anyone.
	let pushSyncedFor = '';
	$effect(() => {
		const id = auth.person?.id;
		if (id && id !== pushSyncedFor) {
			pushSyncedFor = id;
			void syncPush();
		}
	});

	// Parent pages (/p/<link>) are open to anyone holding the link and show no app around them.
	const isPublic = $derived(page.url.pathname.startsWith('/p/'));

	// Anyone not signed in goes to the sign-in page. Arriving from a sign-in link that didn't work
	// (opened in another browser, or expired) says so there, instead of just asking again.
	$effect(() => {
		if (auth.ready && !auth.session && page.url.pathname !== '/login' && !isPublic) {
			const query = page.url.searchParams;
			const hash = new URLSearchParams(location.hash.slice(1));
			const why = query.get('error_code') || hash.get('error_code') ? 'expired' : query.has('code') ? 'elsewhere' : '';
			void goto(why ? `/login?link=${why}` : '/login', { replace: true });
		}
	});
</script>

<svelte:head>
	<link rel="icon" href={favicon} />
</svelte:head>

<div class="shell">
	{#if isPublic && !auth.person}
		<header class="top"><span class="brand"><img src={favicon} alt="" />Gather</span></header>
	{:else}
	<header class="top">
		<a class="brand" href="/"><img src={favicon} alt="" />Gather</a>
		{#if auth.person}
			<nav aria-label="Main">
				<a href="/" aria-current={page.url.pathname === '/' ? 'page' : undefined}>Upcoming</a>
				<a href="/plan" aria-current={page.url.pathname.startsWith('/plan') || page.url.pathname.startsWith('/g/') ? 'page' : undefined}>Plan</a>
				<a href="/announce" aria-current={page.url.pathname.startsWith('/announce') || page.url.pathname.startsWith('/a/') ? 'page' : undefined}>Announcements</a>
				{#if auth.person.is_admin}
					<a href="/settings" aria-current={page.url.pathname.startsWith('/settings') ? 'page' : undefined}>Settings</a>
				{/if}
			</nav>
		{/if}
		{#if auth.session}
			<div class="who">
				{#if auth.person}<span class="name">{auth.person.name}</span>{/if}
				<button type="button" class="link" onclick={() => auth.signOut()}>Sign out</button>
			</div>
		{/if}
	</header>
	{/if}

	<main>
		{#if !auth.ready}
			<p class="muted">Loading…</p>
		{:else}
			{@render children()}
		{/if}
	</main>
</div>

<style>
	/* Colours from the icon: night blue, campfire orange, firelight cream */
	:global(:root) {
		--bg: #f7f4ee;
		--surface: #ffffff;
		--fg: #1a2238;
		--muted: #5d6580;
		--line: #e3ddd2;
		--accent: #2e4386;
		--accent-fg: #fffaf1;
		--soft: #f0ebe2;
		--brand: #1b2647;
		--on-brand: #fff4e0;
		--flame: #f58a2a;
		--warn: #9a5b00;
		--bad: #b3261e;
		--good: #1d7a4b;
		--font: system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif;
		color-scheme: light;
	}
	@media (prefers-color-scheme: dark) {
		:global(:root) {
			--bg: #0e1429;
			--surface: #172042;
			--fg: #f3ecdf;
			--muted: #a2aac3;
			--line: #2a3660;
			--accent: #ffa552;
			--accent-fg: #1b2647;
			--soft: #1d2850;
			--brand: #141c3a;
			--warn: #f0a93c;
			--bad: #ff7f75;
			--good: #5ccb90;
			color-scheme: dark;
		}
	}
	:global(*) {
		box-sizing: border-box;
	}
	:global(body) {
		margin: 0;
		background: var(--bg);
		color: var(--fg);
		font-family: var(--font);
		font-size: 15px;
		line-height: 1.5;
	}
	:global(h1, h2, h3) {
		margin: 0;
		line-height: 1.2;
		text-wrap: balance;
	}
	:global(p) {
		margin: 0;
	}
	:global(.muted) {
		color: var(--muted);
	}
	:global(button.link) {
		font: inherit;
		background: none;
		border: 0;
		padding: 0;
		color: var(--accent);
		cursor: pointer;
	}
	:global(:focus-visible) {
		outline: 2px solid var(--accent);
		outline-offset: 2px;
	}
	.shell {
		max-width: 760px;
		margin: 0 auto;
		padding: 12px max(16px, env(safe-area-inset-right)) 48px max(16px, env(safe-area-inset-left));
		display: grid;
		gap: 20px;
	}
	/* Gather · Upcoming Plan Announcements Settings · name, Sign out. On phones the links get a
	   row of their own under the name and Sign out. */
	.top {
		display: grid;
		grid-template-columns: auto minmax(0, 1fr) auto;
		grid-template-areas: 'brand nav who';
		align-items: center;
		gap: 6px 18px;
		/* A night-blue bar the full width of the window, while the header stays in the page grid */
		margin-top: -12px;
		padding: calc(10px + env(safe-area-inset-top)) 0 10px;
		background: var(--brand);
		color: var(--on-brand);
		box-shadow: 0 0 0 100vmax var(--brand);
		clip-path: inset(0 -100vmax);
	}
	.brand {
		grid-area: brand;
		display: inline-flex;
		align-items: center;
		gap: 8px;
		color: var(--on-brand);
		text-decoration: none;
		font-weight: 700;
		font-size: 1.15rem;
		letter-spacing: -0.01em;
	}
	.brand img {
		width: 28px;
		height: 28px;
		border-radius: 7px;
	}
	.top .name {
		color: color-mix(in srgb, var(--on-brand) 75%, transparent);
	}
	.top :global(button.link) {
		color: var(--on-brand);
		text-decoration: underline;
		text-underline-offset: 3px;
	}
	.top :global(:focus-visible) {
		outline-color: var(--flame);
	}
	nav {
		grid-area: nav;
		display: flex;
		flex-wrap: wrap;
		gap: 4px 14px;
	}
	.who {
		grid-area: who;
	}
	nav a {
		color: color-mix(in srgb, var(--on-brand) 72%, transparent);
		text-decoration: none;
		font-size: 0.95rem;
		padding-block: 4px;
		border-bottom: 2px solid transparent;
		white-space: nowrap;
	}
	nav a:hover {
		color: var(--on-brand);
	}
	nav a[aria-current='page'] {
		color: var(--on-brand);
		border-bottom-color: var(--flame);
	}
	@media (max-width: 640px) {
		.top {
			grid-template-columns: auto minmax(0, 1fr);
			grid-template-areas:
				'brand who'
				'nav nav';
		}
		.who {
			justify-self: end;
			min-width: 0;
		}
		nav {
			flex-wrap: nowrap;
			justify-content: space-between;
			gap: 12px;
			overflow-x: auto;
			scrollbar-width: none;
			border-top: 1px solid color-mix(in srgb, var(--on-brand) 18%, transparent);
		}
		nav::-webkit-scrollbar {
			display: none;
		}
		nav a {
			padding-block: 8px 4px;
		}
		.top {
			padding-bottom: 0;
		}
	}
	/* Shared form controls */
	:global(.btn) {
		font: inherit;
		font-size: 0.92rem;
		font-weight: 600;
		padding: 9px 14px;
		border-radius: 8px;
		border: 1px solid var(--line);
		background: var(--surface);
		color: var(--fg);
		cursor: pointer;
		text-decoration: none;
		display: inline-block;
	}
	:global(.btn.primary) {
		background: var(--accent);
		border-color: var(--accent);
		color: var(--accent-fg);
	}
	:global(.btn.danger) {
		color: var(--bad);
	}
	:global(.btn[disabled]) {
		opacity: 0.6;
		cursor: default;
	}
	:global(.field) {
		display: grid;
		gap: 4px;
		min-width: 0;
	}
	:global(.field > label),
	:global(.field > .label) {
		font-weight: 600;
		font-size: 0.86rem;
	}
	:global(.field .hint) {
		font-size: 0.78rem;
		color: var(--muted);
	}
	:global(input:not([type='checkbox'])),
	:global(select),
	:global(textarea) {
		font: inherit;
		width: 100%;
		padding: 9px 11px;
		border-radius: 8px;
		border: 1px solid var(--line);
		background: var(--bg);
		color: var(--fg);
	}
	/* Phones: below 16px, an iPhone zooms the whole page in when a field is tapped */
	@media (max-width: 640px) {
		:global(input:not([type='checkbox'])),
		:global(select),
		:global(textarea) {
			font-size: 16px;
		}
	}
	/* An empty date shows its mm/dd/yyyy in the placeholder grey, like other fields' examples */
	:global(input[type='date'].empty::-webkit-datetime-edit) {
		color: var(--muted);
	}
	/* iPhones and iPads collapse an empty date field to a sliver; keep it as tall as the others */
	@supports (-webkit-touch-callout: none) {
		:global(input[type='date']) {
			min-height: calc(1.5em + 20px);
		}
	}
	:global(textarea) {
		resize: vertical;
		min-height: 4.5em;
	}
	:global(.error) {
		color: var(--bad);
	}
	.who {
		display: flex;
		gap: 12px;
		align-items: center;
		font-size: 0.9rem;
		color: var(--muted);
		white-space: nowrap;
	}
	.name {
		overflow: hidden;
		text-overflow: ellipsis;
		min-width: 0;
	}
</style>
