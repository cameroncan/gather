<script lang="ts">
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { auth } from '#lib/auth.svelte.ts';
	import { supabase } from '#lib/supabase.ts';

	let email = $state('');
	let status = $state<'idle' | 'sending' | 'sent' | 'error'>('idle');
	let error = $state('');

	// Set when a sign-in link brought someone here without signing them in
	const linkProblem = $derived(page.url.searchParams.get('link'));

	$effect(() => {
		if (auth.session) void goto('/', { replace: true });
	});

	async function send(event: SubmitEvent) {
		event.preventDefault();
		status = 'sending';
		const { error: err } = await supabase.auth.signInWithOtp({
			email: email.trim(),
			options: { emailRedirectTo: `${location.origin}/` }
		});
		if (err) {
			status = 'error';
			error =
				err.status === 429
					? 'Too many sign-in emails were requested. Wait a few minutes and try again.'
					: `The sign-in email couldn't be sent: ${err.message}`;
		} else {
			status = 'sent';
		}
	}
</script>

<section class="card">
	<h1>Sign in</h1>
	{#if status === 'sent'}
		<p>We sent a sign-in link to <b>{email}</b>. Open it on this phone or computer to continue.</p>
		<button type="button" class="link" onclick={() => (status = 'idle')}>Use a different email</button>
	{:else}
		{#if linkProblem === 'elsewhere'}
			<p class="notice" role="status">
				That link was opened in a different browser from the one that asked for it, so it couldn't sign you in.
				Enter your email here for a new link, and open it on this same phone or computer.
			</p>
		{:else if linkProblem === 'expired'}
			<p class="notice" role="status">That sign-in link has expired or was already used. Enter your email for a new one.</p>
		{/if}
		<p class="muted">Enter the email address your ward admin added for you. We'll send you a link; there's no password.</p>
		<form onsubmit={send}>
			<label for="email">Email</label>
			<input id="email" type="email" autocomplete="email" required bind:value={email} />
			<button type="submit" disabled={status === 'sending'}>
				{status === 'sending' ? 'Sending…' : 'Email me a sign-in link'}
			</button>
		</form>
		{#if status === 'error'}<p class="error" role="alert">{error}</p>{/if}
	{/if}
</section>

<style>
	.notice {
		background: var(--soft);
		border-left: 3px solid var(--warn);
		border-radius: 0 8px 8px 0;
		padding: 10px 12px;
		font-size: 0.92rem;
	}
	.card {
		background: var(--surface);
		border: 1px solid var(--line);
		border-radius: 12px;
		padding: 20px;
		display: grid;
		gap: 12px;
		max-width: 420px;
	}
	form {
		display: grid;
		gap: 8px;
	}
	label {
		font-weight: 600;
		font-size: 0.9rem;
	}
	input {
		font: inherit;
		padding: 10px 12px;
		border-radius: 8px;
		border: 1px solid var(--line);
		background: var(--bg);
		color: var(--fg);
	}
	button[type='submit'] {
		font: inherit;
		font-weight: 600;
		padding: 10px 14px;
		border-radius: 8px;
		border: 0;
		background: var(--accent);
		color: var(--accent-fg);
		cursor: pointer;
	}
	button[disabled] {
		opacity: 0.7;
	}
	.error {
		color: var(--bad);
	}
</style>
