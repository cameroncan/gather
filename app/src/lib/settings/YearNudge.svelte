<script lang="ts">
	// For admins: a program year Gather copied forward (provisional) that starts within 90 days.
	// It stays until someone checks and confirms it in Settings → Program year.
	import { onMount } from 'svelte';
	import { supabase } from '../supabase.ts';
	import { addDays, formatDay, todayInWard } from '../dates.ts';

	let year = $state<{ label: string; effective_from: string } | null>(null);

	onMount(async () => {
		const { data } = await supabase
			.from('schedule_versions')
			.select('label, effective_from')
			.eq('status', 'provisional')
			.lte('effective_from', addDays(todayInWard(), 90))
			.order('effective_from')
			.limit(1)
			.maybeSingle();
		year = data;
	});
</script>

{#if year}
	<aside class="nudge" role="status">
		<p>
			<b>The {year.label} program year starts {formatDay(year.effective_from)}.</b>
			Gather copied this year’s settings forward so leaders can keep planning. Check the activity night, times and
			building nights, then confirm them.
		</p>
		<a class="btn primary" href="/settings?tab=year">Check {year.label}</a>
	</aside>
{/if}

<style>
	.nudge {
		display: flex;
		flex-wrap: wrap;
		align-items: center;
		justify-content: space-between;
		gap: 10px 16px;
		padding: 12px 16px;
		border-radius: 12px;
		border: 1px solid color-mix(in srgb, var(--flame) 45%, var(--line));
		background: color-mix(in srgb, var(--flame) 10%, var(--surface));
	}
	.nudge p {
		flex: 1 1 20rem;
	}
</style>
