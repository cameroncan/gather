<script lang="ts">
	// Sign in with a code from email. The email also has a button, which works only in the browser
	// that asked for it (Supabase's PKCE flow); the code works anywhere, so it's the main way in.
	import { goto } from '$app/navigation';
	import { page } from '$app/state';
	import { auth } from '#lib/auth.svelte.ts';
	import { supabase } from '#lib/supabase.ts';

	// Remember who we sent a code to: an iPhone may reload Gather while someone checks their email,
	// and asking again would make the code they're holding useless.
	const PENDING_KEY = 'gather-sign-in';
	const CODE_LIFE_MS = 60 * 60 * 1000;

	function pending(): string {
		try {
			const saved = JSON.parse(localStorage.getItem(PENDING_KEY) ?? 'null') as { email: string; at: number } | null;
			return saved && Date.now() - saved.at < CODE_LIFE_MS ? saved.email : '';
		} catch {
			return '';
		}
	}
	function setPending(value: string | null) {
		try {
			if (value) localStorage.setItem(PENDING_KEY, JSON.stringify({ email: value, at: Date.now() }));
			else localStorage.removeItem(PENDING_KEY);
		} catch {
			// Private browsing: the page just won't remember
		}
	}

	// An invitation's button brings people here with their address filled in
	const invitedEmail = page.url.searchParams.get('email')?.trim().toLowerCase() ?? '';
	const sentTo = pending();
	let email = $state(invitedEmail || sentTo);
	let code = $state('');
	let step = $state<'email' | 'code'>(sentTo && (!invitedEmail || invitedEmail === sentTo) ? 'code' : 'email');
	let busy = $state(false);
	let error = $state('');
	let resent = $state(false);

	// Set when a sign-in button brought someone here without signing them in
	const linkProblem = $derived(page.url.searchParams.get('link'));

	$effect(() => {
		if (auth.session) {
			setPending(null);
			void goto('/', { replace: true });
		}
	});

	async function sendCode() {
		busy = true;
		error = '';
		const { error: err } = await supabase.auth.signInWithOtp({
			email: email.trim(),
			options: { emailRedirectTo: `${location.origin}/` }
		});
		busy = false;
		if (err) {
			error =
				err.status === 429
					? 'Too many sign-in emails were requested. Wait a minute and try again.'
					: `The sign-in email couldn't be sent: ${err.message}`;
			return false;
		}
		setPending(email.trim());
		code = '';
		step = 'code';
		return true;
	}

	async function submitEmail(event: SubmitEvent) {
		event.preventDefault();
		resent = false;
		await sendCode();
	}

	async function resend() {
		resent = await sendCode();
	}

	async function submitCode(event: SubmitEvent) {
		event.preventDefault();
		const token = code.replace(/\D/g, '');
		if (!token) return;
		busy = true;
		error = '';
		resent = false;
		const { error: err } = await supabase.auth.verifyOtp({ email: email.trim(), token, type: 'email' });
		busy = false;
		if (err) {
			error =
				err.status === 429
					? 'Too many tries. Wait a minute, then try again.'
					: 'That code didn’t work. Check it against the newest Gather email, or send a new one.';
		}
		// On success the session effect above takes over
	}

	function differentEmail() {
		setPending(null);
		step = 'email';
		code = '';
		error = '';
		resent = false;
	}
</script>

<section class="card">
	<h1>Sign in</h1>
	{#if step === 'code'}
		<p>We emailed a 6-digit code to <b>{email}</b>. Enter it here.</p>
		<form onsubmit={submitCode}>
			<label for="code">Sign-in code</label>
			<input
				id="code"
				class="code"
				inputmode="numeric"
				autocomplete="one-time-code"
				pattern="[0-9 ]*"
				maxlength="12"
				required
				bind:value={code}
			/>
			<button type="submit" disabled={busy}>{busy ? 'Checking…' : 'Sign in'}</button>
		</form>
		{#if error}<p class="error" role="alert">{error}</p>{/if}
		{#if resent}<p class="muted" role="status">A new code is on its way. Use the newest email.</p>{/if}
		<p class="muted small">
			Nothing arrived? Check your spam folder, or
			<button type="button" class="link" disabled={busy} onclick={resend}>send a new code</button>.
			<br />
			<button type="button" class="link" onclick={differentEmail}>Use a different email</button>
		</p>
	{:else}
		{#if linkProblem === 'elsewhere'}
			<p class="notice" role="status">
				That button was opened in a different browser from the one that asked for it, so it couldn't sign
				you in here. Enter your email for a new code, and type the code in instead.
			</p>
		{:else if linkProblem === 'expired'}
			<p class="notice" role="status">That sign-in email has expired or was already used. Enter your email for a new code.</p>
		{/if}
		<p class="muted">Enter the email address your ward admin added for you. We'll email you a code; there's no password.</p>
		<form onsubmit={submitEmail}>
			<label for="email">Email</label>
			<input id="email" type="email" autocomplete="email" required bind:value={email} />
			<button type="submit" disabled={busy}>{busy ? 'Sending…' : 'Email me a code'}</button>
		</form>
		{#if error}<p class="error" role="alert">{error}</p>{/if}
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
	.code {
		font-size: 1.4rem;
		letter-spacing: 0.3em;
		font-variant-numeric: tabular-nums;
	}
	.small {
		font-size: 0.9rem;
		line-height: 1.7;
	}
</style>
