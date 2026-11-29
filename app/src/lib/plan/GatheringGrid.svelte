<script lang="ts">
	// Editable grid for one group's activities, lessons or one-off events.
	// - Cells save on their own when you leave them; the page title shows the save status.
	// - Time, notes, an off-site place, a lesson link and an event's date open a small dialog.
	// - Rows can be dragged (or moved with ▲▼) onto another date to swap the two dates' plans.
	// - Every 15 s the grid picks up other leaders' changes, leaving rows you're editing alone.
	import './grid.css';
	import { onMount, tick, untrack } from 'svelte';
	import { supabase } from '../supabase.ts';
	import { formatDay } from '../dates.ts';
	import { errorMessage, type GroupInfo } from '../groups.ts';
	import { toInputTime } from '../gathering.ts';
	import { yearOf } from './names.ts';
	import { compactTimeRange, poll, saveStatus } from './saveStatus.svelte.ts';
	import PeopleInput from './PeopleInput.svelte';
	import type { Blackout, GroupSet, Location } from './types.ts';

	type GridKind = 'activity' | 'lesson' | 'oneoff';
	type Props = {
		group: GroupInfo;
		kind: GridKind;
		from: string;
		to: string;
		locations: Location[];
		blackouts: Blackout[];
		allGroups: GroupInfo[];
		groupSets: GroupSet[];
		names: Map<number, string[]>;
		onNamesChanged: () => void;
		onMore: (() => Promise<void>) | null;
	};
	let { group, kind, from, to, locations, blackouts, allGroups, groupSets, names, onNamesChanged, onMore }: Props =
		$props();

	const OTHER = '__other';

	type Fields = {
		date: string;
		start: string;
		end: string;
		title: string;
		lessonUrl: string;
		place: string;
		placeName: string;
		address: string;
		notes: string;
		people: string;
	};
	type Row = {
		id: string;
		status: 'planned' | 'cancelled';
		holdsGym: boolean;
		overrideReason: string | null;
		others: { id: string; name: string }[];
		ed: Fields;
		orig: Fields;
		failed: boolean;
		flash: boolean;
		combineWith: string;
		confirmDelete: boolean;
	};
	type Loaded = {
		id: string;
		date: string;
		start_time: string | null;
		end_time: string | null;
		title: string | null;
		lesson_url: string | null;
		location_id: string | null;
		place_name: string | null;
		private_address: string | null;
		notes: string | null;
		status: 'planned' | 'cancelled' | 'merged';
		holds_gym: boolean;
		override_reason: string | null;
		all_groups: { group: { id: string; name: string; sort: number } }[];
		gathering_people: { sort: number; name: { display_name: string } | null }[];
	};
	type GymRow = { id: string; date: string; gathering_groups: { group: { name: string; sort: number } }[] };

	let rows = $state<Row[]>([]);
	let loading = $state(true);
	let gridError = $state('');
	let gridNote = $state('');
	let gymHolds = $state(new Map<string, { id: string; label: string }>());
	let buildingNights = $state(new Set<string>());
	let lessons = $state(new Map<string, { title: string; url: string }>());

	// ---------------------------------------------------------------- loading + live updates
	function toRow(g: Loaded): Row {
		const ed: Fields = {
			date: g.date,
			start: toInputTime(g.start_time),
			end: toInputTime(g.end_time),
			title: g.title ?? '',
			lessonUrl: g.lesson_url ?? '',
			place: g.location_id ?? (g.place_name ? OTHER : ''),
			placeName: g.place_name ?? '',
			address: g.private_address ?? '',
			notes: g.notes ?? '',
			people: g.gathering_people
				.filter((p) => p.name)
				.sort((a, b) => a.sort - b.sort)
				.map((p) => p.name!.display_name)
				.join(', ')
		};
		return {
			id: g.id,
			status: g.status === 'cancelled' ? 'cancelled' : 'planned',
			holdsGym: g.holds_gym,
			overrideReason: g.override_reason,
			others: g.all_groups
				.map((x) => x.group)
				.filter((x) => x.id !== group.id)
				.sort((a, b) => a.sort - b.sort),
			ed,
			orig: { ...ed },
			failed: false,
			flash: false,
			combineWith: '',
			confirmDelete: false
		};
	}

	let focusId: string | null = null; // row with keyboard focus (deliberately not reactive)
	let dialogId: string | null = null;
	const saving = new Set<string>();
	const same = (a: Fields, b: Fields) => JSON.stringify(a) === JSON.stringify(b);
	const busy = (r: Row) => r.id === focusId || r.id === dialogId || saving.has(r.id) || !same(r.ed, r.orig);
	const sortRows = (list: Row[]) =>
		list.sort((a, b) => a.ed.date.localeCompare(b.ed.date) || a.ed.start.localeCompare(b.ed.start));

	function gymMap(data: GymRow[]) {
		return new Map(
			data.map((h) => [
				h.date,
				{
					id: h.id,
					label: h.gathering_groups
						.map((x) => x.group)
						.sort((a, b) => a.sort - b.sort)
						.map((x) => x.name)
						.join(' & ')
				}
			])
		);
	}
	const gymQuery = () =>
		supabase
			.from('gatherings')
			.select('id, date, gathering_groups(group:groups(name, sort))')
			.eq('holds_gym', true)
			.eq('status', 'planned')
			.gte('date', from)
			.lte('date', to)
			.returns<GymRow[]>();

	let first = true;
	async function refresh() {
		const [res, gym, nights, cfm] = await Promise.all([
			supabase
				.from('gatherings')
				.select(
					`id, date, start_time, end_time, title, lesson_url, location_id, place_name, private_address, notes,
					 status, holds_gym, override_reason,
					 mine:gathering_groups!inner(group_id),
					 all_groups:gathering_groups(group:groups(id, name, sort)),
					 gathering_people(sort, name:names(display_name))`
				)
				.eq('mine.group_id', group.id)
				.eq('kind', kind)
				.gte('date', from)
				.lte('date', to)
				.neq('status', 'merged')
				.order('date')
				.returns<Loaded[]>(),
			kind === 'lesson' ? null : gymQuery(),
			kind === 'lesson' ? null : supabase.rpc('building_nights', { p_from: from, p_to: to }),
			kind === 'lesson'
				? supabase
						.from('lesson_catalog')
						.select('sunday, audience, title, url')
						.in('audience', ['all', group.lesson_audience ?? 'all'])
						.gte('sunday', from)
						.lte('sunday', to)
				: null
		]);
		if (res.error) {
			gridError = "The plan couldn't be loaded. " + errorMessage(res.error);
			loading = false;
			return;
		}
		const old = new Map(rows.map((r) => [r.id, r]));
		const next = res.data.map((g) => {
			const fresh = toRow(g);
			const prev = old.get(fresh.id);
			if (!prev) {
				fresh.flash = !first;
				return fresh;
			}
			if (busy(prev)) return prev;
			fresh.flash =
				!same(prev.orig, fresh.orig) || prev.status !== fresh.status || prev.others.length !== fresh.others.length;
			fresh.combineWith = prev.combineWith;
			fresh.failed = prev.failed;
			return fresh;
		});
		// Keep rows that are mid-edit even if they vanished from the latest fetch.
		for (const prev of rows) if (busy(prev) && !next.some((r) => r.id === prev.id)) next.push(prev);
		rows = sortRows(next);
		if (rows.some((r) => r.flash)) setTimeout(() => rows.forEach((r) => (r.flash = false)), 2400);

		if (gym?.data) gymHolds = gymMap(gym.data);
		if (nights?.data) buildingNights = new Set(nights.data as unknown as string[]);
		if (cfm?.data) {
			const specificFirst = [...cfm.data].sort((a, b) => Number(b.audience === 'all') - Number(a.audience === 'all'));
			lessons = new Map(specificFirst.map((l) => [l.sunday, { title: l.title, url: l.url }]));
		}
		first = false;
		loading = false;
	}

	async function refreshGym() {
		if (kind === 'lesson') return;
		const { data } = await gymQuery();
		if (data) gymHolds = gymMap(data);
	}

	$effect(() => {
		void to; // extending the range fetches the new weeks without clearing the grid
		untrack(() => void refresh());
	});
	onMount(() => poll(() => void refresh()));

	// ---------------------------------------------------------------- derived view
	type Item = { type: 'row'; date: string; row: Row } | { type: 'blackout'; date: string; b: Blackout };
	const items = $derived.by(() => {
		const scope = kind === 'activity' ? ['activity', 'all'] : kind === 'lesson' ? ['sunday', 'all'] : [];
		const out: Item[] = rows.map((row) => ({ type: 'row', date: row.ed.date, row }));
		for (const b of blackouts) {
			if (scope.includes(b.applies_to) && !rows.some((r) => r.ed.date === b.date)) out.push({ type: 'blackout', date: b.date, b });
		}
		return out.sort((a, b) => a.date.localeCompare(b.date));
	});

	// Two planned rows on one date = this group was combined into someone else's plan while it
	// already had its own. Both rows are shaded until one is moved or cancelled.
	const conflictDates = $derived.by(() => {
		const count = new Map<string, number>();
		for (const r of rows) if (r.status === 'planned') count.set(r.ed.date, (count.get(r.ed.date) ?? 0) + 1);
		return new Set([...count].filter(([, n]) => n > 1).map(([d]) => d));
	});

	// The most common time is the default; anything else is highlighted.
	const usualTime = $derived.by(() => {
		const count = new Map<string, number>();
		for (const r of rows) count.set(`${r.ed.start}-${r.ed.end}`, (count.get(`${r.ed.start}-${r.ed.end}`) ?? 0) + 1);
		return [...count].sort((a, b) => b[1] - a[1])[0]?.[0] ?? '';
	});

	const churchLocations = $derived(locations.filter((l) => !l.is_gym));
	const gym = $derived(locations.find((l) => l.is_gym) ?? null);
	const defaultPlace = $derived(churchLocations[0]?.id ?? '');
	const columns = $derived(kind === 'lesson' ? 5 : 7);

	// ---------------------------------------------------------------- saving
	function patchFor(field: keyof Fields, ed: Fields): Record<string, unknown> {
		switch (field) {
			case 'date':
				return { date: ed.date };
			case 'start':
			case 'end':
				return { start_time: ed.start || null, end_time: ed.end || null };
			case 'title':
				return { title: ed.title.trim() || null };
			case 'lessonUrl':
				return { lesson_url: ed.lessonUrl.trim() || null };
			case 'notes':
				return { notes: ed.notes.trim() || null };
			default:
				return ed.place === OTHER
					? { location_id: null, place_name: ed.placeName.trim() || null, private_address: ed.address.trim() || null }
					: { location_id: ed.place || null, place_name: null, private_address: null };
		}
	}

	function fail(row: Row, message: string) {
		row.failed = true;
		gridError = `${formatDay(row.ed.date)}: ${message}`;
		row.ed = { ...row.orig };
		saveStatus.end(message);
	}

	async function commit(row: Row, field: keyof Fields) {
		if (row.ed[field] === row.orig[field]) return;
		const needsReason = await save(row, patchFor(field, row.ed));
		if (needsReason) fail(row, needsReason);
	}

	/** Returns the rule message when the database wants a reason, otherwise null. */
	async function save(row: Row, patch: Record<string, unknown>, reason?: string): Promise<string | null> {
		saving.add(row.id);
		saveStatus.begin();
		const body = reason ? { ...patch, override_reason: reason } : patch;
		const { data, error } = await supabase
			.from('gatherings')
			.update(body as never)
			.eq('id', row.id)
			.select('holds_gym, override_reason');
		saving.delete(row.id);
		if (error) {
			if (error.hint === 'BUILDING_NIGHT_DEFAULTS' && !reason) {
				saveStatus.end();
				return error.message;
			}
			fail(row, errorMessage(error));
			return null;
		}
		if (!data?.length) {
			fail(row, "You don't have permission to change this.");
			return null;
		}
		row.failed = false;
		gridError = '';
		row.holdsGym = data[0].holds_gym;
		row.overrideReason = data[0].override_reason;
		row.orig = { ...row.ed, people: row.orig.people };
		if ('date' in patch) rows = sortRows([...rows]);
		saveStatus.end();
		void refreshGym();
		return null;
	}

	async function commitPeople(row: Row, list: string[]) {
		const text = list.join(', ');
		if (text === row.orig.people) return;
		saving.add(row.id);
		saveStatus.begin();
		const { error } = await supabase.rpc('set_gathering_people', { p_gathering: row.id, p_slot: 'in_charge', p_names: list });
		saving.delete(row.id);
		if (error) {
			row.ed.people = row.orig.people;
			fail(row, errorMessage(error));
			return;
		}
		row.orig.people = text;
		row.failed = false;
		saveStatus.end();
		const known = new Set((names.get(yearOf(row.ed.date)) ?? []).map((n) => n.toLowerCase()));
		if (list.some((n) => !known.has(n.toLowerCase()))) onNamesChanged();
	}

	function onPlaceChange(row: Row) {
		if (row.ed.place === OTHER) openDialog(row, 'place');
		else void commit(row, 'place');
	}

	// ---------------------------------------------------------------- dialog (time, notes, place, link, date)
	type DialogKind = 'time' | 'notes' | 'place' | 'link' | 'date';
	type Dialog = { row: Row; type: DialogKind; draft: Fields; warning: string | null; reason: string; error: string };
	let dialogEl = $state<HTMLDialogElement | null>(null);
	let dlg = $state<Dialog | null>(null);

	const FIRST_FIELD: Record<DialogKind, string> = {
		time: '#dlg-start',
		notes: '#dlg-notes',
		place: '#dlg-pname',
		link: '#dlg-url',
		date: '#dlg-date'
	};

	async function openDialog(row: Row, type: DialogKind) {
		dialogId = row.id;
		dlg = {
			row,
			type,
			draft: { ...row.ed, place: type === 'place' ? OTHER : row.ed.place },
			warning: null,
			reason: row.overrideReason ?? '',
			error: ''
		};
		await tick(); // render the fields before opening, so focus lands in the right one
		dialogEl?.showModal();
		const field = dialogEl?.querySelector<HTMLInputElement | HTMLTextAreaElement>(FIRST_FIELD[type]);
		if (field) {
			field.focus();
			if (type === 'notes' || type === 'place' || type === 'link') {
				const end = field.value.length;
				field.setSelectionRange?.(end, end);
			}
		}
	}

	function closeDialog() {
		if (dlg?.type === 'place') dlg.row.ed.place = dlg.row.orig.place; // cancelled "Somewhere else"
		const d = dialogEl;
		dlg = null;
		dialogId = null;
		if (d?.open) d.close();
	}

	// Live building-night check while the dialog is open
	$effect(() => {
		if (!dlg || dlg.type === 'notes' || dlg.type === 'link' || kind === 'lesson') return;
		const d = dlg.draft;
		const args = {
			p_date: d.date,
			p_start: d.start || null,
			p_end: d.end || null,
			p_location: d.place && d.place !== OTHER ? d.place : null,
			p_place: d.place === OTHER ? d.placeName.trim() || 'Somewhere else' : null
		};
		let stale = false;
		void supabase.rpc('building_night_warning', args as never).then(({ data }) => {
			if (!stale && dlg) dlg.warning = (data as string | null) ?? null;
		});
		return () => {
			stale = true;
		};
	});

	async function saveDialog(e: SubmitEvent) {
		e.preventDefault();
		if (!dlg) return;
		const { row, type, draft } = dlg;
		if (type === 'link' && draft.lessonUrl.trim() && !draft.lessonUrl.trim().startsWith('https://')) {
			dlg.error = 'Lesson links start with https://';
			return;
		}
		if (type === 'place' && !draft.placeName.trim()) {
			dlg.error = 'Give the place a name (for example, “Smith home”).';
			return;
		}
		if (dlg.warning && !dlg.reason.trim()) {
			dlg.error = 'Give a reason, or keep the default time and place.';
			return;
		}
		const fields: (keyof Fields)[] =
			type === 'time'
				? ['start', 'end']
				: type === 'notes'
					? ['notes']
					: type === 'link'
						? ['lessonUrl']
						: type === 'date'
							? ['date']
							: ['place', 'placeName', 'address'];
		for (const f of fields) row.ed[f] = draft[f];
		const patch = Object.assign({}, ...fields.map((f) => patchFor(f, row.ed)));
		const needsReason = await save(row, patch, dlg.warning ? dlg.reason.trim() : undefined);
		if (needsReason && dlg) {
			dlg.warning = needsReason;
			dlg.error = 'Give a reason, or keep the default time and place.';
			return;
		}
		const d = dialogEl;
		dlg = null;
		dialogId = null;
		if (d?.open) d.close();
	}

	// ---------------------------------------------------------------- swapping dates
	let dragId = $state<string | null>(null);
	let overId = $state<string | null>(null);
	const canSwap = $derived(kind !== 'oneoff');

	async function swap(a: Row, b: Row): Promise<boolean> {
		if (a.id === b.id) return false;
		gridNote = '';
		if (a.others.length || b.others.length) {
			gridError = 'Combined plans can’t swap dates. Remove the other groups first (⋯ menu).';
			return false;
		}
		gridError = '';
		saveStatus.begin();
		const { error } = await supabase.rpc('swap_gatherings', { p_a: a.id, p_b: b.id });
		if (error) {
			gridError = `Couldn’t swap ${formatDay(a.ed.date)} and ${formatDay(b.ed.date)}: ${errorMessage(error)}`;
			saveStatus.end(errorMessage(error));
			return false;
		}
		saveStatus.end();
		gridNote = `Swapped ${formatDay(a.ed.date)} and ${formatDay(b.ed.date)}.`;
		await refresh();
		return true;
	}

	const neighbour = (row: Row, step: -1 | 1) => rows[rows.indexOf(row) + step];

	// ---------------------------------------------------------------- conflicts
	function combinedOn(date: string) {
		return rows.filter((r) => r.ed.date === date && r.others.length > 0 && r.status === 'planned');
	}
	function moveTargets(row: Row) {
		return rows.filter(
			(r) => r.id !== row.id && r.status === 'planned' && r.others.length === 0 && !conflictDates.has(r.ed.date)
		);
	}
	async function moveOurs(row: Row, targetId: string) {
		const target = rows.find((r) => r.id === targetId);
		if (!target) return;
		const hosts = combinedOn(row.ed.date);
		const targetDate = target.ed.date;
		if (!(await swap(row, target))) return;
		// Our slot on the original date now holds the target's (usually empty) plan: fold it away.
		for (const h of hosts) await supabase.rpc('combine_gathering', { p_gathering: h.id, p_group: group.id });
		gridNote = `Moved your plan to ${formatDay(targetDate)}.`;
		await refresh();
	}

	// ---------------------------------------------------------------- row menu actions
	function closeMenus() {
		document.querySelectorAll<HTMLDetailsElement>('details.pg-menu[open]').forEach((d) => (d.open = false));
	}

	async function setStatus(row: Row, status: 'planned' | 'cancelled') {
		closeMenus();
		saveStatus.begin();
		const { error } = await supabase.from('gatherings').update({ status }).eq('id', row.id);
		if (error) return fail(row, errorMessage(error));
		saveStatus.end();
		row.status = status;
		void refreshGym();
	}

	async function combine(row: Row) {
		const choice = row.combineWith;
		if (!choice) return;
		closeMenus();
		const set = choice.startsWith('set:') ? groupSets.find((s) => `set:${s.id}` === choice) : null;
		const taken = new Set([group.id, ...row.others.map((o) => o.id)]);
		const targets = (set ? set.members : [choice]).filter((id) => !taken.has(id));
		saveStatus.begin();
		for (const id of targets) {
			const { error } = await supabase.rpc('combine_gathering', { p_gathering: row.id, p_group: id });
			if (error) return fail(row, errorMessage(error));
		}
		saveStatus.end();
		// Tell the leader which groups already had their own plan that day.
		const { data } = await supabase
			.from('gatherings')
			.select('slot_group_id')
			.in('slot_group_id', targets)
			.eq('kind', kind)
			.eq('date', row.ed.date)
			.eq('status', 'planned');
		const clash = (data ?? []).map((d) => allGroups.find((g) => g.id === d.slot_group_id)?.name).filter(Boolean);
		gridNote = clash.length
			? `Combined. ${clash.join(', ')} already had a plan that day; it stays on their calendar, marked for their leader to move or cancel.`
			: 'Combined.';
		row.combineWith = '';
		await refresh();
	}

	async function uncombine(row: Row, groupId: string) {
		closeMenus();
		saveStatus.begin();
		const { error } = await supabase.rpc('uncombine_gathering', { p_gathering: row.id, p_group: groupId });
		if (error) return fail(row, errorMessage(error));
		saveStatus.end();
		await refresh();
	}

	async function remove(row: Row) {
		closeMenus();
		saveStatus.begin();
		const { error } = await supabase.from('gatherings').delete().eq('id', row.id);
		if (error) return fail(row, errorMessage(error));
		saveStatus.end();
		rows = rows.filter((r) => r.id !== row.id);
	}

	function combineOptions(row: Row) {
		const taken = new Set([group.id, ...row.others.map((o) => o.id)]);
		return {
			sets: groupSets.filter((s) => s.members.some((id) => !taken.has(id))),
			groups: allGroups.filter((g) => !taken.has(g.id))
		};
	}

	// ---------------------------------------------------------------- adding one-off events
	let newDate = $state('');
	let newTitle = $state('');
	let newStart = $state('');
	let newEnd = $state('');
	let adding = $state(false);

	async function addEvent(e: SubmitEvent) {
		e.preventDefault();
		gridError = '';
		if (newStart && newEnd && newEnd <= newStart) {
			gridError = 'The event has to end after it starts.';
			return;
		}
		adding = true;
		saveStatus.begin();
		const ins = await supabase
			.from('gatherings')
			.insert({
				kind: 'oneoff',
				date: newDate,
				start_time: newStart || null,
				end_time: newEnd || null,
				title: newTitle.trim() || null,
				location_id: defaultPlace || null
			})
			.select('id')
			.single();
		const link = ins.data
			? await supabase.from('gathering_groups').insert({ gathering_id: ins.data.id, group_id: group.id })
			: null;
		const err = ins.error ?? link?.error;
		if (err) {
			gridError = errorMessage(err);
			saveStatus.end(gridError);
		} else {
			saveStatus.end();
			newDate = '';
			newTitle = '';
			newStart = '';
			newEnd = '';
			await refresh();
		}
		adding = false;
	}

	let more = $state(false);
	async function loadMore() {
		if (!onMore) return;
		more = true;
		await onMore();
		more = false;
	}

	function enterBlurs(e: KeyboardEvent) {
		if (e.key === 'Enter') {
			e.preventDefault();
			(e.currentTarget as HTMLElement).blur();
		}
	}
	function onRowFocusOut(e: FocusEvent, row: Row) {
		const next = e.relatedTarget as Node | null;
		if ((!next || !(e.currentTarget as HTMLElement).contains(next)) && focusId === row.id) focusId = null;
	}
</script>

<div class="pg-toolbar">
	<span class="pg-help">
		{canSwap ? 'Drag ⠿ or use ▲▼ to swap dates. ' : ''}Changes save when you leave a cell. Other leaders' changes show up on their own.
	</span>
</div>
{#if gridError}<p class="pg-banner bad" role="alert">{gridError}</p>{/if}
{#if gridNote}<p class="pg-banner" role="status">{gridNote}</p>{/if}

{#if loading}
	<p class="muted">Loading…</p>
{:else}
	<div class="pg-scroll">
		<table class="pg-table">
			<thead>
				<tr>
					<th class="pg-date">Date</th>
					{#if kind !== 'lesson'}<th>Time</th>{/if}
					<th>{kind === 'lesson' ? 'Lesson' : 'What'}</th>
					<th>{kind === 'lesson' ? 'Link' : 'Where'}</th>
					<th>{kind === 'lesson' ? 'Teaching' : 'In charge'}</th>
					{#if kind !== 'lesson'}<th>Notes</th>{/if}
					<th><span class="pg-vh">More</span></th>
				</tr>
			</thead>
			<tbody>
				{#each items as item (item.type === 'row' ? item.row.id : `b-${item.date}`)}
					{#if item.type === 'blackout'}
						<tr class="pg-blackout">
							<td class="pg-date"><span class="pg-day">{formatDay(item.date)}</span></td>
							<td colspan={columns - 1}>No {kind === 'lesson' ? 'Sunday classes' : 'activity'} · {item.b.reason}</td>
						</tr>
					{:else}
						{@const row = item.row}
						{@const off = row.status === 'cancelled'}
						{@const conflict = !off && conflictDates.has(row.ed.date)}
						{@const held = gymHolds.get(row.ed.date)}
						{@const heldByOther = !!held && held.id !== row.id}
						{@const night = buildingNights.has(row.ed.date)}
						{@const lesson = kind === 'lesson' ? lessons.get(row.ed.date) : undefined}
						<!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
						<tr
							class:pg-dragover={overId === row.id}
							class:pg-cancelled={off}
							class:pg-conflict={conflict}
							class:pg-flash={row.flash}
							class:pg-failed={row.failed}
							onfocusin={() => (focusId = row.id)}
							onfocusout={(e) => onRowFocusOut(e, row)}
							ondragover={(e) => {
								if (dragId && dragId !== row.id) {
									e.preventDefault();
									overId = row.id;
								}
							}}
							ondragleave={() => {
								if (overId === row.id) overId = null;
							}}
							ondrop={(e) => {
								e.preventDefault();
								const src = rows.find((r) => r.id === dragId);
								dragId = null;
								overId = null;
								if (src) void swap(src, row);
							}}
						>
							<td class="pg-date">
								<div class="pg-handle">
									{#if canSwap}
										<span class="pg-grip" draggable="true" role="button" tabindex="-1"
											aria-label="Drag onto another date to swap" title="Drag onto another date to swap"
											ondragstart={(e) => {
												dragId = row.id;
												e.dataTransfer?.setData('text/plain', row.id);
												if (e.dataTransfer) e.dataTransfer.effectAllowed = 'move';
											}}
											ondragend={() => {
												dragId = null;
												overId = null;
											}}>⠿</span>
										<span class="pg-moves">
											<button type="button" class="pg-move" aria-label={`Swap ${formatDay(row.ed.date)} with the date above`}
												disabled={!neighbour(row, -1)} onclick={() => { const n = neighbour(row, -1); if (n) void swap(row, n); }}>▲</button>
											<button type="button" class="pg-move" aria-label={`Swap ${formatDay(row.ed.date)} with the date below`}
												disabled={!neighbour(row, 1)} onclick={() => { const n = neighbour(row, 1); if (n) void swap(row, n); }}>▼</button>
										</span>
									{/if}
									<div class="pg-datebox">
										{#if kind === 'oneoff' && !off}
											<button type="button" class="pg-day pg-link" title="Change date" onclick={() => openDialog(row, 'date')}>{formatDay(row.ed.date)}</button>
										{:else}
											<span class="pg-day">{formatDay(row.ed.date)}</span>
										{/if}
										<span class="pg-tags">
											{#if night && kind === 'activity'}<span class="pg-sub">Building night</span>{/if}
											{#if row.others.length}<span class="pg-tag">+ {row.others.map((o) => o.name).join(', ')}</span>{/if}
											{#if off}<span class="pg-tag bad">Cancelled</span>{/if}
											{#if row.overrideReason}<span class="pg-tag warn" title={row.overrideReason}>Override</span>{/if}
										</span>
									</div>
								</div>
							</td>

							{#if kind !== 'lesson'}
								<td class="pg-c-time">
									<button type="button" class="pg-cellbtn" class:unusual={`${row.ed.start}-${row.ed.end}` !== usualTime}
										disabled={off} aria-label={`Time on ${formatDay(row.ed.date)}`} onclick={() => openDialog(row, 'time')}>
										{compactTimeRange(row.ed.start, row.ed.end) || 'Set'}
									</button>
								</td>
							{/if}

							<td class="pg-titlecell">
								<input class="pg-w-md" class:gap={!off && !row.ed.title} maxlength="60"
									aria-label={kind === 'lesson' ? 'Lesson' : 'What'}
									placeholder={lesson ? lesson.title : kind === 'lesson' ? 'Lesson title' : 'What are we doing?'}
									bind:value={row.ed.title} disabled={off}
									onblur={() => commit(row, 'title')} onkeydown={enterBlurs} />
							</td>

							{#if kind === 'lesson'}
								<td class="pg-linkcell">
									{#if row.ed.lessonUrl}
										<a class="pg-icon" href={row.ed.lessonUrl} target="_blank" rel="noopener noreferrer" title="Open lesson in a new tab" aria-label="Open lesson in a new tab">↗</a>
									{/if}
									<button type="button" class="pg-icon" disabled={off} title="Edit link" aria-label="Edit lesson link" onclick={() => openDialog(row, 'link')}>✎</button>
								</td>
							{:else}
								<td class="pg-c-where">
									<div class="pg-where">
										<select class="pg-w-sm" aria-label="Where" bind:value={row.ed.place} disabled={off} onchange={() => onPlaceChange(row)}>
											{#if row.ed.place === ''}<option value="">Not decided</option>{/if}
											{#each churchLocations as l (l.id)}<option value={l.id}>{l.name}</option>{/each}
											{#if gym}
												<option value={gym.id} disabled={row.ed.place !== gym.id && (heldByOther || !night)}>
													{heldByOther ? `🔒 ${gym.name} · ${held!.label}` : night ? gym.name : `${gym.name} (building nights)`}
												</option>
											{/if}
											<option value={OTHER}>{row.ed.place === OTHER && row.ed.placeName ? row.ed.placeName : 'Somewhere else…'}</option>
										</select>
										{#if row.ed.place === OTHER && !off}
											<button type="button" class="pg-icon" title="Edit place" aria-label="Edit place" onclick={() => openDialog(row, 'place')}>✎</button>
										{:else if heldByOther && !off}
											<span class="pg-lock" title={`Gym held by ${held!.label}`}>🔒</span>
										{/if}
									</div>
								</td>
							{/if}

							<td class="pg-w-md pg-c-who" data-label={kind === 'lesson' ? 'Teaching' : 'In charge'}>
								<PeopleInput label={kind === 'lesson' ? 'Teaching' : 'In charge'} bind:value={row.ed.people}
									suggestions={names.get(yearOf(row.ed.date)) ?? []} disabled={off} gap={!off && !row.ed.people}
									placeholder="Names, comma-separated" onCommit={(list) => commitPeople(row, list)} />
							</td>

							{#if kind !== 'lesson'}
								<td class="pg-c-notes">
									<button type="button" class="pg-cellbtn pg-notes" class:empty={!row.ed.notes} disabled={off}
										aria-label={`Notes for ${formatDay(row.ed.date)}`} onclick={() => openDialog(row, 'notes')}>
										{row.ed.notes || '+ Note'}
									</button>
								</td>
							{/if}

							<td class="pg-menu-cell">
								<details class="pg-menu">
									<summary aria-label={`More for ${formatDay(row.ed.date)}`}>⋯</summary>
									<div class="pg-pop">
										{#if off}
											<button type="button" class="item" onclick={() => setStatus(row, 'planned')}>Restore</button>
										{:else}
											{@const opts = combineOptions(row)}
											<div class="combine">
												<select aria-label="Combine with" bind:value={row.combineWith}>
													<option value="">Combine with…</option>
													{#if opts.sets.length}
														<optgroup label="Everyone in">
															{#each opts.sets as s (s.id)}<option value={`set:${s.id}`}>{s.name}</option>{/each}
														</optgroup>
													{/if}
													<optgroup label="Group">
														{#each opts.groups as g (g.id)}<option value={g.id}>{g.name}</option>{/each}
													</optgroup>
												</select>
												<button type="button" class="btn" disabled={!row.combineWith} onclick={() => combine(row)}>Add</button>
											</div>
											{#each row.others as o (o.id)}
												<button type="button" class="item" onclick={() => uncombine(row, o.id)}>Remove {o.name}</button>
											{/each}
											<button type="button" class="item danger" onclick={() => setStatus(row, 'cancelled')}>Cancel this {kind === 'lesson' ? 'lesson' : kind === 'oneoff' ? 'event' : 'activity'}</button>
										{/if}
										{#if kind === 'oneoff'}
											{#if row.confirmDelete}
												<button type="button" class="item danger" onclick={() => remove(row)}>Yes, delete this event</button>
											{:else}
												<button type="button" class="item danger" onclick={() => (row.confirmDelete = true)}>Delete…</button>
											{/if}
										{/if}
									</div>
								</details>
							</td>
						</tr>
						{#if conflict && row.others.length === 0}
							{@const hosts = combinedOn(row.ed.date)}
							{@const targets = moveTargets(row)}
							<tr class="pg-note pg-conflict">
								<td colspan={columns}>
									<div class="pg-note-body warn">
										<span><b>Two plans on {formatDay(row.ed.date)}.</b>
											{group.name} {hosts.length ? `joined “${hosts.map((h) => h.ed.title || 'a combined plan').join('”, “')}”` : 'has another plan'} that day.
											Move your own plan to another date, or cancel it.</span>
										{#if targets.length}
											<select aria-label="Move this plan to" onchange={(e) => moveOurs(row, (e.currentTarget as HTMLSelectElement).value)}>
												<option value="">Move to…</option>
												{#each targets as t (t.id)}<option value={t.id}>{formatDay(t.ed.date)}{t.ed.title ? ` (swap with ${t.ed.title})` : ' (open)'}</option>{/each}
											</select>
										{/if}
										<button type="button" class="btn" onclick={() => setStatus(row, 'cancelled')}>Cancel it</button>
									</div>
								</td>
							</tr>
						{/if}
					{/if}
				{:else}
					<tr class="pg-empty"><td colspan={columns} class="muted" style="padding: 14px">Nothing scheduled in this range.</td></tr>
				{/each}
			</tbody>
		</table>
		<div class="pg-foot">
			{#if kind === 'oneoff'}
				<form class="pg-add" onsubmit={addEvent}>
					<div class="field pg-add-date">
						<label for="new-event-date">Event date</label>
						<input id="new-event-date" type="date" class:empty={!newDate} required min={from} bind:value={newDate} />
					</div>
					<div class="field pg-add-time">
						<label for="new-event-start">Starts</label>
						<input id="new-event-start" type="time" step="300" class:empty={!newStart} bind:value={newStart} />
					</div>
					<div class="field pg-add-time">
						<label for="new-event-end">Ends</label>
						<input id="new-event-end" type="time" step="300" class:empty={!newEnd} bind:value={newEnd} />
					</div>
					<div class="field grow">
						<label for="new-event-title">What</label>
						<input id="new-event-title" maxlength="60" placeholder="Christmas service project" bind:value={newTitle} />
					</div>
					<button type="submit" class="btn primary" disabled={adding}>{adding ? 'Adding…' : 'Add event'}</button>
				</form>
			{/if}
			{#if onMore}
				<button type="button" class="btn" disabled={more} onclick={loadMore}>{more ? 'Adding weeks…' : '+ Plan 4 more weeks'}</button>
			{/if}
		</div>
	</div>
{/if}

<dialog bind:this={dialogEl} class="pg-dialog" onclose={() => { if (dlg) closeDialog(); }}>
	{#if dlg}
		<form onsubmit={saveDialog}>
			<h2>
				{dlg.type === 'time' ? 'Time' : dlg.type === 'notes' ? 'Notes' : dlg.type === 'place' ? 'Somewhere else' : dlg.type === 'link' ? 'Lesson link' : 'Date'}
				<span class="muted">· {formatDay(dlg.row.ed.date)}</span>
			</h2>
			{#if dlg.type === 'time'}
				<div class="pg-two">
					<div class="field"><label for="dlg-start">Starts</label><input id="dlg-start" type="time" step="300" bind:value={dlg.draft.start} /></div>
					<div class="field"><label for="dlg-end">Ends</label><input id="dlg-end" type="time" step="300" bind:value={dlg.draft.end} /></div>
				</div>
			{:else if dlg.type === 'notes'}
				<div class="field">
					<label for="dlg-notes">Notes</label>
					<textarea id="dlg-notes" rows="7" maxlength="2000" placeholder="Bring work gloves" bind:value={dlg.draft.notes}></textarea>
					<span class="hint">{dlg.draft.notes.length}/2000 · The first 200 characters go in WhatsApp.</span>
				</div>
			{:else if dlg.type === 'place'}
				<div class="field">
					<label for="dlg-pname">Place</label>
					<input id="dlg-pname" maxlength="60" placeholder="Smith home" bind:value={dlg.draft.placeName} />
				</div>
				<div class="field">
					<label for="dlg-addr">Address</label>
					<input id="dlg-addr" maxlength="80" placeholder="12 Oak St" bind:value={dlg.draft.address} />
					<span class="hint">Shown in WhatsApp only, never on public pages. Removed a week after.</span>
				</div>
			{:else if dlg.type === 'link'}
				{@const l = lessons.get(dlg.row.ed.date)}
				<div class="field">
					<label for="dlg-url">Link</label>
					<input id="dlg-url" type="url" inputmode="url" placeholder="https://www.churchofjesuschrist.org/…" bind:value={dlg.draft.lessonUrl} />
				</div>
				{#if l && dlg.draft.lessonUrl !== l.url}
					<button type="button" class="btn" onclick={() => { if (dlg) dlg.draft.lessonUrl = l.url; }}>Use the For the Strength of Youth lesson: {l.title}</button>
				{/if}
			{:else}
				<div class="field"><label for="dlg-date">Date</label><input id="dlg-date" type="date" required bind:value={dlg.draft.date} /></div>
			{/if}
			{#if dlg.warning}
				<div class="pg-warnbox">
					<p><b>{dlg.warning}</b> Give a reason to keep this change.</p>
					<div class="field">
						<label for="dlg-reason">Reason for the change</label>
						<input id="dlg-reason" maxlength="200" placeholder="Temple trip needs an early start" bind:value={dlg.reason} />
					</div>
				</div>
			{/if}
			{#if dlg.error}<p class="error" role="alert">{dlg.error}</p>{/if}
			<div class="pg-dlg-actions">
				<button type="button" class="btn" onclick={closeDialog}>Cancel</button>
				<button type="submit" class="btn primary">Save</button>
			</div>
		</form>
	{/if}
</dialog>
