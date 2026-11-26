<script lang="ts">
	import favicon from '#lib/assets/favicon.svg';
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { auth } from '#lib/auth.svelte.ts';
	import type { LayoutProps } from './$types';

	let { children }: LayoutProps = $props();

	$effect(() => {
		void auth.start();
	});

	// Anyone not signed in goes to the sign-in page.
	$effect(() => {
		if (auth.ready && !auth.session && page.url.pathname !== '/login') {
			void goto('/login', { replace: true });
		}
	});
</script>

<svelte:head>
	<link rel="icon" href={favicon} />
</svelte:head>

<div class="shell">
	<header class="top">
		<div class="left">
			<a class="brand" href="/">Gather</a>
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
		</div>
		{#if auth.session}
			<div class="who">
				{#if auth.person}<span>{auth.person.name}</span>{/if}
				<button type="button" class="link" onclick={() => auth.signOut()}>Sign out</button>
			</div>
		{/if}
	</header>

	<main>
		{#if !auth.ready}
			<p class="muted">Loading…</p>
		{:else}
			{@render children()}
		{/if}
	</main>
</div>

<style>
	:global(:root) {
		--bg: #f4f6f9;
		--surface: #ffffff;
		--fg: #17212c;
		--muted: #5b6878;
		--line: #dde3ea;
		--accent: #2a55c6;
		--accent-fg: #ffffff;
		--soft: #edf1f6;
		--warn: #9a5b00;
		--bad: #b3261e;
		--good: #1d7a4b;
		--font: system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif;
		color-scheme: light;
	}
	@media (prefers-color-scheme: dark) {
		:global(:root) {
			--bg: #10161d;
			--surface: #17202a;
			--fg: #e5ecf3;
			--muted: #94a2b1;
			--line: #283442;
			--accent: #86a2ff;
			--accent-fg: #0b1020;
			--soft: #1d2834;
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
	.top {
		display: flex;
		justify-content: space-between;
		align-items: center;
		gap: 12px;
		padding-top: env(safe-area-inset-top);
	}
	.left {
		display: flex;
		align-items: center;
		gap: 18px;
		flex-wrap: wrap;
	}
	nav {
		display: flex;
		flex-wrap: wrap;
		gap: 4px 14px;
	}
	nav a {
		color: var(--muted);
		text-decoration: none;
		font-size: 0.95rem;
		padding-block: 4px;
		border-bottom: 2px solid transparent;
	}
	nav a[aria-current='page'] {
		color: var(--fg);
		border-bottom-color: var(--accent);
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
	:global(textarea) {
		resize: vertical;
		min-height: 4.5em;
	}
	:global(.error) {
		color: var(--bad);
	}
	.brand {
		font-weight: 700;
		font-size: 1.15rem;
		color: var(--fg);
		text-decoration: none;
		letter-spacing: -0.01em;
	}
	.who {
		display: flex;
		gap: 12px;
		align-items: center;
		font-size: 0.9rem;
		color: var(--muted);
	}
</style>
