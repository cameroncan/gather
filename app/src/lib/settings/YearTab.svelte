<script lang="ts">
	import { onMount } from 'svelte';
	import { supabase } from '../supabase.ts';
	import { errorMessage } from '../groups.ts';
	import { formatDay, todayInWard } from '../dates.ts';
	import { saveStatus } from '../plan/saveStatus.svelte.ts';
	import { ORDINALS, WEEKDAYS, saving, type Community } from './save.ts';

	type Version = {
		id: string | null;
		label: string;
		effective_from: string;
		status: 'provisional' | 'final';
		activity_weekday: number;
		activity_start: string;
		activity_end: string;
		default_location_id: string;
		building_nights: number[];
	};
	type CommunitySchedule = {
		community_id: string;
		activity_cadence: 'every_week' | 'building_nights';
		sunday_lesson_start: string | null;
		sunday_lesson_end: string | null;
		digest_weekday: number;
		digest_time: string;
		reminder_time: string;
	};
	type Place = { id: string; name: string; address: string | null; in_building: boolean; is_gym: boolean; active: boolean };
	type Summary = {
		id: string;
		removed: number;
		changed: number;
		added: number;
		conflicts: { date: string; kind: string; group: string; title: string | null; reason: string }[];
		moved: { group: string; title: string | null; from: string; to: string; gym_released: boolean }[];
		released: { group: string; title: string | null; date: string }[];
	};

	let { communities, onChanged }: { communities: Community[]; onChanged: () => void } = $props();

	const today = todayInWard();
	let versions = $state<Version[]>([]);
	let schedules = $state<(CommunitySchedule & { schedule_version_id: string })[]>([]);
	let places = $state<Place[]>([]);
	let loadError = $state('');
	let selected = $state<string | null>(null); // version id, or 'new'
	let draft = $state<Version | null>(null);
	let comms = $state<CommunitySchedule[]>([]);
	let original = $state('');
	let error = $state('');
	let preview = $state<Summary | null>(null);
	let done = $state('');
	let busy = $state(false);
	let placeError = $state('');

	const hm = (t: string | null) => (t ? t.slice(0, 5) : '');

	async function load(keep?: string | null) {
		const [v, cs, l] = await Promise.all([
			supabase
				.from('schedule_versions')
				.select('id, label, effective_from, status, activity_weekday, activity_start, activity_end, default_location_id, building_nights')
				.order('effective_from'),
			supabase
				.from('community_schedules')
				.select('schedule_version_id, community_id, activity_cadence, sunday_lesson_start, sunday_lesson_end, digest_weekday, digest_time, reminder_time'),
			supabase.from('locations').select('id, name, address, in_building, is_gym, active').order('name')
		]);
		const err = v.error ?? cs.error ?? l.error;
		if (err) {
			loadError = errorMessage(err);
			return;
		}
		versions = (v.data ?? []).map((x) => ({ ...x, building_nights: x.building_nights ?? [] }));
		schedules = cs.data ?? [];
		places = l.data ?? [];
		const current = currentId();
		const wanted = keep && versions.some((x) => x.id === keep) ? keep : current;
		select(wanted);
	}
	onMount(() => void load());

	function currentId() {
		return [...versions].reverse().find((x) => x.effective_from <= today)?.id ?? versions[0]?.id ?? null;
	}
	// The current year and anything after it; older years can't change anything any more.
	const shown = $derived.by(() => {
		const cur = currentId();
		const curFrom = versions.find((x) => x.id === cur)?.effective_from ?? '';
		return versions.filter((x) => x.effective_from >= curFrom);
	});

	function select(id: string | null) {
		preview = null;
		error = '';
		done = '';
		selected = id;
		const v = versions.find((x) => x.id === id);
		if (!v) {
			draft = null;
			return;
		}
		draft = {
			...v,
			activity_start: hm(v.activity_start),
			activity_end: hm(v.activity_end),
			building_nights: [...v.building_nights]
		};
		comms = communities.map((c) => {
			const s = schedules.find((x) => x.schedule_version_id === id && x.community_id === c.id);
			return {
				community_id: c.id,
				activity_cadence: s?.activity_cadence ?? (c.has_sunday ? 'every_week' : 'building_nights'),
				sunday_lesson_start: c.has_sunday ? hm(s?.sunday_lesson_start ?? '11:35') : null,
				sunday_lesson_end: c.has_sunday ? hm(s?.sunday_lesson_end ?? '12:00') : null,
				digest_weekday: s?.digest_weekday ?? 0,
				digest_time: hm(s?.digest_time ?? '15:00'),
				reminder_time: hm(s?.reminder_time ?? '08:00')
			};
		});
		original = JSON.stringify([draft, comms]);
	}

	function startNew() {
		const base = versions.find((x) => x.id === selected) ?? versions.find((x) => x.id === currentId());
		if (!base) return;
		select(base.id);
		const y = Number(today.slice(0, 4)) + (today.slice(5) >= '08-01' ? 1 : 0);
		let from = `${y}-08-01`;
		if (versions.some((x) => x.effective_from === from)) from = '';
		draft = { ...draft!, id: null, status: 'final', effective_from: from, label: from ? `${y}–${String(y + 1).slice(2)}` : '' };
		selected = 'new';
		original = '';
	}

	const dirty = $derived(!!draft && JSON.stringify([draft, comms]) !== original);
	const started = $derived(!!draft?.id && draft.effective_from <= today && original !== '' && JSON.parse(original)[0].effective_from <= today);

	function toggleNight(n: number) {
		if (!draft) return;
		draft.building_nights = draft.building_nights.includes(n)
			? draft.building_nights.filter((x) => x !== n)
			: [...draft.building_nights, n].sort();
	}

	function payload() {
		return {
			p_version: { ...draft!, id: draft!.id ?? '' },
			p_communities: comms.map((c) => ({
				...c,
				sunday_lesson_start: c.sunday_lesson_start || null,
				sunday_lesson_end: c.sunday_lesson_end || null
			}))
		};
	}

	async function review() {
		error = '';
		done = '';
		preview = null;
		if (!draft) return;
		if (!draft.label.trim()) {
			error = 'Give the program year a name, like 2027–28.';
			return;
		}
		if (!draft.effective_from) {
			error = 'Pick the date it starts.';
			return;
		}
		busy = true;
		const { data, error: err } = await supabase.rpc('save_program_year', { ...payload(), p_preview: true });
		busy = false;
		if (err) {
			error = errorMessage(err);
			return;
		}
		const s = data as unknown as Summary;
		if (s.conflicts.length === 0 && s.removed + s.changed + s.added + s.moved.length + s.released.length === 0) return save();
		preview = s;
	}

	async function save() {
		busy = true;
		saveStatus.begin();
		const { data, error: err } = await supabase.rpc('save_program_year', payload());
		saveStatus.end(err ? errorMessage(err) : undefined);
		busy = false;
		preview = null;
		if (err) {
			error = errorMessage(err);
			return;
		}
		const s = data as unknown as Summary;
		const parts = [
			s.moved.length && `${s.moved.length} planned ${s.moved.length === 1 ? 'activity' : 'activities'} moved to the new night (leaders emailed)`,
			s.changed && `${s.changed} moved to the new time or place`,
			s.removed && `${s.removed} taken off the calendar`,
			s.added && `${s.added} added`
		].filter(Boolean);
		const message = parts.length ? `Saved: ${parts.join('; ')}.` : 'Saved.';
		await load(s.id); // reselecting clears messages
		done = message;
		onChanged();
	}

	async function removeVersion() {
		if (!draft?.id) return;
		if (!confirm(`Remove ${draft.label}? Dates from ${formatDay(draft.effective_from)} go back to the year before’s settings.`)) return;
		const err = await saving(supabase.from('schedule_versions').delete().eq('id', draft.id));
		if (err) {
			error = err;
			return;
		}
		await load();
		onChanged();
	}

	async function savePlace(p: Place, patch: Partial<Place>) {
		if (patch.name !== undefined) {
			patch.name = patch.name.trim();
			if (!patch.name || patch.name === p.name) return;
		}
		if (patch.address !== undefined) patch.address = patch.address?.trim() || null;
		const err = await saving(supabase.from('locations').update(patch).eq('id', p.id));
		placeError = err && /duplicate/i.test(err) ? 'Another place already has that name.' : err;
		if (!err) Object.assign(p, patch);
		else places = [...places];
		onChanged();
	}

	const activityPlaces = $derived(places.filter((p) => p.active && !p.is_gym));
	const weekday = $derived(draft ? WEEKDAYS[draft.activity_weekday] : '');
</script>

{#if loadError}
	<p class="st-msg bad" role="alert">{loadError}</p>
{:else}
	<div class="st-stack">
		<section class="st-card">
			<header>
				<h2>Program year</h2>
				<p class="st-sub">The defaults every new gathering starts with. A program year normally starts Aug 1.</p>
			</header>

			<div class="years" role="group" aria-label="Program years">
				{#each shown as v (v.id)}
					<button type="button" class="st-chip" aria-pressed={selected === v.id} onclick={() => select(v.id)}>
						{v.label}
						{#if v.id === currentId()}<span class="tag">now</span>{/if}
						{#if v.status === 'provisional'}<span class="tag warn">check</span>{/if}
					</button>
				{/each}
				{#if selected === 'new'}<button type="button" class="st-chip" aria-pressed="true">New</button>{/if}
				<button type="button" class="link" onclick={startNew}>+ New program year</button>
			</div>

			{#if draft}
				{#if draft.status === 'provisional'}
					<p class="st-msg warn">
						{draft.label} was copied from the year before so planning could continue. Check these settings and save to confirm them.
					</p>
				{/if}

				<div class="st-grid2">
					<div class="field">
						<label for="py-label">Name</label>
						<input id="py-label" bind:value={draft.label} maxlength="20" placeholder="2027–28" />
					</div>
					<div class="field">
						<label for="py-from">Starts</label>
						<input id="py-from" type="date" bind:value={draft.effective_from} disabled={started} min={started ? undefined : today} />
						{#if started}<span class="hint">Already started on {formatDay(draft.effective_from)}.</span>{/if}
					</div>
				</div>

				<fieldset>
					<legend>Activities (whole ward)</legend>
					<div class="st-grid2">
						<div class="field">
							<label for="py-day">Night</label>
							<select id="py-day" bind:value={draft.activity_weekday}>
								{#each WEEKDAYS as d, i (d)}{#if i > 0}<option value={i}>{d}</option>{/if}{/each}
							</select>
						</div>
						<div class="field">
							<span class="label">Time</span>
							<div class="st-pair">
								<input type="time" aria-label="Starts" bind:value={draft.activity_start} />
								<span>to</span>
								<input type="time" aria-label="Ends" bind:value={draft.activity_end} />
							</div>
						</div>
						<div class="field">
							<label for="py-place">Place</label>
							<select id="py-place" bind:value={draft.default_location_id}>
								{#each activityPlaces as p (p.id)}<option value={p.id}>{p.name}</option>{/each}
							</select>
						</div>
					</div>
					<div class="field">
						<span class="label">Building nights</span>
						<div class="st-checks">
							{#each ORDINALS as o, i (o)}
								<label><input type="checkbox" checked={draft.building_nights.includes(i + 1)} onchange={() => toggleNight(i + 1)} /> {o}</label>
							{/each}
						</div>
						<span class="hint">{weekday}s of the month when Primary meets, the gym can be held, and activities keep to the default time and place.</span>
					</div>
				</fieldset>

				{#each communities as c, i (c.id)}
					{@const s = comms[i]}
					<fieldset>
						<legend>{c.name}</legend>
						<div class="st-grid2">
							<div class="field">
								<label for="py-cad-{c.id}">Activities</label>
								<select id="py-cad-{c.id}" bind:value={s.activity_cadence}>
									<option value="every_week">Every {weekday}</option>
									<option value="building_nights">Building nights only</option>
								</select>
							</div>
							{#if c.has_sunday}
								<div class="field">
									<span class="label">Sunday lesson</span>
									<div class="st-pair">
										<input type="time" aria-label="{c.name} lesson starts" bind:value={s.sunday_lesson_start} />
										<span>to</span>
										<input type="time" aria-label="{c.name} lesson ends" bind:value={s.sunday_lesson_end} />
									</div>
								</div>
							{/if}
							<div class="field">
								<span class="label">Weekly announcement</span>
								<div class="st-pair">
									<select aria-label="{c.name} weekly announcement day" bind:value={s.digest_weekday}>
										{#each WEEKDAYS as d, j (d)}<option value={j}>{d}</option>{/each}
									</select>
									<input type="time" aria-label="{c.name} weekly announcement time" bind:value={s.digest_time} />
								</div>
							</div>
							<div class="field">
								<label for="py-rem-{c.id}">Day-before reminder</label>
								<input id="py-rem-{c.id}" type="time" bind:value={s.reminder_time} />
							</div>
						</div>
					</fieldset>
				{/each}

				{#if error}<p class="st-msg bad" role="alert">{error}</p>{/if}
				{#if done && !dirty}<p class="st-msg" role="status">✓ {done}</p>{/if}

				{#if preview}
					<div class="st-msg warn" role="status">
						{#if preview.conflicts.length}
							<b>Leaders already planned these, and there’s no new night to move them to:</b>
							<ul>
								{#each preview.conflicts as k, i (i)}
									<li>{formatDay(k.date)}, {k.group}: {k.title ?? (k.kind === 'lesson' ? 'lesson' : 'activity')}</li>
								{/each}
							</ul>
							<p>Ask those leaders to move or cancel them, or start the change after the last one.</p>
							<div class="actions"><button type="button" class="btn" onclick={() => (preview = null)}>Back</button></div>
						{:else}
							{#if preview.moved.length || preview.released.length}
								<b>Plans that move with the night</b> (their leaders get an email):
								<ul>
									{#each preview.moved as k, i (i)}
										<li>
											{formatDay(k.from)} → {formatDay(k.to)}, {k.group}: {k.title ?? 'activity'}
											{#if k.gym_released}<span class="st-sub">(at the church; the gym isn’t free that night)</span>{/if}
										</li>
									{/each}
									{#each preview.released as k, i (i)}
										<li>{formatDay(k.date)}, {k.group}: {k.title ?? 'activity'} <span class="st-sub">(moves out of the gym; it isn’t a building night any more)</span></li>
									{/each}
								</ul>
								<p>Everything filled in comes along: title, who’s in charge, notes, and combined groups. A time or place the leader chose stays; the rest take the new defaults.</p>
							{/if}
							{#if preview.changed + preview.removed + preview.added}
								<b>Dates nobody has planned yet:</b>
								<ul>
									{#if preview.changed}<li>{preview.changed} move to the new time or place</li>{/if}
									{#if preview.removed}<li>{preview.removed} come off nights that no longer have activities</li>{/if}
									{#if preview.added}<li>{preview.added} are added on the new nights</li>{/if}
								</ul>
							{/if}
							<div class="actions">
								<button type="button" class="btn" onclick={() => (preview = null)} disabled={busy}>Back</button>
								<button type="button" class="btn primary" onclick={save} disabled={busy}>Save changes</button>
							</div>
						{/if}
					</div>
				{:else}
					<div class="actions">
						{#if draft.id && draft.effective_from > today && draft.id !== currentId()}
							<button type="button" class="btn danger" onclick={removeVersion}>Remove</button>
						{/if}
						{#if selected === 'new'}
							<button type="button" class="btn" onclick={() => select(currentId())}>Cancel</button>
						{/if}
						<button type="button" class="btn primary" onclick={review} disabled={busy || (!dirty && draft.status !== 'provisional')}>
							{busy ? 'Checking…' : draft.status === 'provisional' && !dirty ? 'Confirm' : 'Save'}
						</button>
					</div>
				{/if}
			{/if}
		</section>

		<section class="st-card">
			<header>
				<h2>Places</h2>
				<p class="st-sub">The places leaders pick from. Anywhere else is typed into the gathering.</p>
			</header>
			<table class="st-table cards">
				<thead><tr><th>Name</th><th>Address</th><th></th></tr></thead>
				<tbody>
					{#each places.filter((p) => p.active) as p (p.id)}
						<tr>
							<td><input aria-label="Name" value={p.name} maxlength="60" onchange={(e) => savePlace(p, { name: e.currentTarget.value })} /></td>
							<td class="wide"><input aria-label="{p.name} address" value={p.address ?? ''} maxlength="80" placeholder="Street address"
									onchange={(e) => savePlace(p, { address: e.currentTarget.value })} /></td>
							<td class="st-nowrap">
								{#if p.is_gym}<span class="st-badge">Gym · one group a night</span>
								{:else if p.in_building}<span class="st-badge">In the building</span>{/if}
							</td>
						</tr>
					{/each}
				</tbody>
			</table>
			{#if placeError}<p class="st-msg bad" role="alert">{placeError}</p>{/if}
		</section>
	</div>
{/if}

<style>
	.years {
		display: flex;
		flex-wrap: wrap;
		gap: 6px;
		align-items: center;
	}
	.years .link {
		font-size: 0.88rem;
		margin-left: 6px;
	}
	.tag {
		font-size: 0.68rem;
		font-weight: 600;
		margin-left: 4px;
		color: var(--muted);
	}
	.tag.warn {
		color: var(--warn);
	}
	fieldset {
		border: 1px solid var(--line);
		border-radius: 10px;
		padding: 10px 14px 14px;
		margin: 0;
		display: grid;
		gap: 12px;
		min-width: 0;
	}
	legend {
		font-weight: 700;
		font-size: 0.92rem;
		padding: 0 6px;
	}
	.actions {
		display: flex;
		justify-content: flex-end;
		gap: 8px;
		margin-top: 6px;
	}
	.st-msg p {
		margin-top: 6px;
	}
</style>
