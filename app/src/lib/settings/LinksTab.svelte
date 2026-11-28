<script lang="ts">
	// Parent links: one unlisted page + calendar feed per community and per group. Admins make,
	// copy, replace and turn off links here; anyone holding a link can see that group's plans.
	import { onMount } from 'svelte';
	import { supabase } from '../supabase.ts';
	import { errorMessage } from '../groups.ts';
	import { linkUrls } from '../public/schedule.ts';
	import type { Community } from './save.ts';

	type Group = { id: string; community_id: string; name: string; sort: number };
	type Link = { community_id: string | null; group_id: string | null; token: string };
	type Target = { key: string; label: string; community?: string; group?: string };

	let { communities }: { communities: Community[] } = $props();

	let groups = $state<Group[]>([]);
	let links = $state<Link[]>([]);
	let loadError = $state('');
	let errors = $state<Record<string, string>>({});
	let busy = $state<string | null>(null);
	let copied = $state<string | null>(null);

	async function load() {
		const [g, l] = await Promise.all([
			supabase.from('groups').select('id, community_id, name, sort').eq('active', true).order('sort'),
			supabase.from('public_links').select('community_id, group_id, token').is('revoked_at', null)
		]);
		const err = g.error ?? l.error;
		if (err) {
			loadError = errorMessage(err);
			return;
		}
		groups = g.data ?? [];
		links = l.data ?? [];
	}
	onMount(() => void load());

	const tokenFor = (t: Target) =>
		links.find((l) => (t.group ? l.group_id === t.group : l.community_id === t.community))?.token ?? null;

	function targets(c: Community): Target[] {
		return [
			{ key: c.id, label: `All of ${c.name}`, community: c.id },
			...groups.filter((g) => g.community_id === c.id).map((g) => ({ key: g.id, label: g.name, group: g.id }))
		];
	}

	async function renew(t: Target, replacing: boolean) {
		if (replacing && !confirm(`Make a new link for ${t.label}? The current page and calendar link stop working, so anyone using them will need the new one.`)) return;
		busy = t.key;
		errors[t.key] = '';
		const { error } = await supabase.rpc('renew_public_link', t.group ? { p_group: t.group } : { p_community: t.community });
		busy = null;
		if (error) errors[t.key] = errorMessage(error);
		await load();
	}

	async function stop(t: Target) {
		if (!confirm(`Turn off the link for ${t.label}? Its page and calendar stop working until you make a new one.`)) return;
		busy = t.key;
		errors[t.key] = '';
		const { error } = await supabase.rpc('stop_public_link', t.group ? { p_group: t.group } : { p_community: t.community });
		busy = null;
		if (error) errors[t.key] = errorMessage(error);
		await load();
	}

	async function copy(key: string, text: string) {
		try {
			await navigator.clipboard.writeText(text);
			copied = key;
			setTimeout(() => copied === key && (copied = null), 2000);
		} catch {
			prompt('Copy this link:', text);
		}
	}
</script>

{#if loadError}
	<p class="st-msg bad" role="alert">{loadError}</p>
{:else}
	<div class="st-stack">
		<section class="st-card">
			<header>
				<h2>Parent links</h2>
				<p class="st-sub">
					A page parents can check, and a calendar they can subscribe to, for each group. Share them in the
					WhatsApp group description or a message. Anyone with a link sees that group’s dates, times, places,
					names, notes and lesson links, never home addresses. The links aren’t listed anywhere,
					and a new link stops the old one.
				</p>
			</header>
		</section>

		{#each communities as c (c.id)}
			<section class="st-card">
				<h2>{c.name}</h2>
				<ul class="links">
					{#each targets(c) as t (t.key)}
						{@const token = tokenFor(t)}
						{@const urls = token ? linkUrls(location.origin, token) : null}
						<li>
							<div class="what">
								<b>{t.label}</b>
								{#if urls}
									<a class="url" href={urls.page} target="_blank" rel="noopener">{urls.page.replace(/^https?:\/\//, '')}</a>
								{:else}
									<span class="st-sub">No link yet</span>
								{/if}
							</div>
							<div class="actions">
								{#if urls}
									<button type="button" class="btn" onclick={() => copy(`${t.key}-page`, urls.page)}>
										{copied === `${t.key}-page` ? 'Copied' : 'Copy page link'}
									</button>
									<button type="button" class="btn" onclick={() => copy(`${t.key}-feed`, urls.feed)}>
										{copied === `${t.key}-feed` ? 'Copied' : 'Copy calendar link'}
									</button>
									<button type="button" class="btn" disabled={busy === t.key} onclick={() => renew(t, true)}>New link</button>
									<button type="button" class="btn danger" disabled={busy === t.key} onclick={() => stop(t)}>Turn off</button>
								{:else}
									<button type="button" class="btn primary" disabled={busy === t.key} onclick={() => renew(t, false)}>Make link</button>
								{/if}
							</div>
							{#if errors[t.key]}<p class="st-msg bad" role="alert">{errors[t.key]}</p>{/if}
						</li>
					{/each}
				</ul>
			</section>
		{/each}
	</div>
{/if}

<style>
	.links {
		list-style: none;
		margin: 0;
		padding: 0;
	}
	.links li {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 8px 16px;
		padding: 10px 0;
		border-top: 1px solid var(--line);
	}
	.links li:first-child {
		border-top: 0;
		padding-top: 0;
	}
	.what {
		display: grid;
		min-width: 0;
		flex: 1 1 16rem;
	}
	.url {
		font-size: 0.86rem;
		overflow: hidden;
		text-overflow: ellipsis;
		white-space: nowrap;
	}
	.actions {
		display: flex;
		flex-wrap: wrap;
		gap: 6px;
	}
	.links .st-msg {
		flex-basis: 100%;
		margin: 0;
	}
</style>
