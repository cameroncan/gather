// Builds the WhatsApp text for an announcement (formats: docs/MESSAGES.md).
//
// Pure functions only: the send page loads the data (public.announcement_data) at the moment the
// announcer taps Send and builds the text from it, so late edits are always included. The data is
// saved with the sent text; later messages compare against it to mark changes 🔄 and cancellations ❌.
// Plain TypeScript with no Svelte or Supabase imports, so `node --test` can run render.test.ts.

export type AnnouncementType = 'digest' | 'reminder' | 'update';

export type Item = {
	id: string;
	kind: 'activity' | 'lesson' | 'oneoff';
	date: string; // YYYY-MM-DD
	start: string | null; // HH:MM
	end: string | null;
	title: string | null;
	lesson_url: string | null;
	status: 'planned' | 'cancelled';
	place: string | null;
	address: string | null;
	notes: string | null;
	people: string[];
	groups: string[];
};

export type MessageData = {
	community: { id: string; name: string; has_sunday: boolean };
	from: string;
	to: string;
	groups: { id: string; name: string }[];
	items: Item[];
	assignments: { date: string; group: string; role: string; names: string[] }[];
	blackouts: { date: string; reason: string; applies_to: 'all' | 'activity' | 'sunday' }[];
};

/** Something a leader still needs to fill in; shown on the send page, never in the message. */
export type Gap = { group: string; date: string; text: string };

export type Built = {
	/** Title line(s) of the message */
	header: string;
	/** One block per group section; a long message splits only between these */
	sections: string[];
	text: string;
	gaps: Gap[];
};

export const NOTES_LIMIT = 200;
/** Longest wa.me link we build (docs/MESSAGES.md "Length budget") */
export const LINK_BUDGET = 8000;
const RULE = '━━';

// ------------------------------------------------------------------ dates and times
const DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

function ymd(date: string): [number, number, number] {
	const [y, m, d] = date.split('-').map(Number);
	return [y, m, d];
}
function weekday(date: string): number {
	const [y, m, d] = ymd(date);
	return new Date(Date.UTC(y, m - 1, d)).getUTCDay();
}
/** 'Wed' */
export function dayName(date: string): string {
	return DAYS[weekday(date)];
}
/** 'Dec 2' */
export function monthDay(date: string): string {
	const [, m, d] = ymd(date);
	return `${MONTHS[m - 1]} ${d}`;
}
/** '19:00' → '7:00' (no am/pm: the day and the activity make it clear, and it keeps lines short) */
export function clock(time: string): string {
	const [h, m] = time.split(':').map(Number);
	return `${h % 12 === 0 ? 12 : h % 12}:${String(m).padStart(2, '0')}`;
}
function timeRange(it: Item): string {
	if (!it.start) return '';
	return it.end ? `${clock(it.start)}–${clock(it.end)}` : clock(it.start);
}

// ------------------------------------------------------------------ lines
// One mark per kind of gathering, the same in every community, so parents can scan for it
const KIND_EMOJI = { activity: '🎯', lesson: '📖', oneoff: '⭐' } as const;

/** Every Sunday assignment gets the same mark; the role name says what it is. */
const ASSIGNMENT_EMOJI = '📋';

function clip(text: string, limit: number): string {
	const flat = text.replace(/\s+/g, ' ').trim();
	return flat.length <= limit ? flat : flat.slice(0, limit - 1).trimEnd() + '…';
}

type Change = 'time' | 'place' | 'both' | 'new' | null;

function changeOf(it: Item, previous: Map<string, Item> | null, prevRange: [string, string] | null): Change {
	if (!previous || !prevRange) return null;
	const was = previous.get(it.id);
	if (!was) return it.date >= prevRange[0] && it.date <= prevRange[1] && it.status === 'planned' ? 'new' : null;
	const time = was.date !== it.date || was.start !== it.start || was.end !== it.end;
	const place = was.place !== it.place || was.address !== it.address;
	return time && place ? 'both' : time ? 'time' : place ? 'place' : null;
}
// A change replaces the line's icon, so it stands out at the start of the line
const CHANGE_MARK: Record<Exclude<Change, null>, { emoji: string; note: string }> = {
	time: { emoji: '🔄', note: ' _time changed_' },
	place: { emoji: '🔄', note: ' _place changed_' },
	both: { emoji: '🔄', note: ' _time & place changed_' },
	new: { emoji: '🆕', note: '' }
};

/** The usual place: it goes without saying, so messages only mention somewhere else. */
const USUAL_PLACE = 'Church';

function detailLine(it: Item, change: Change): string | null {
	// A place that just changed is always spelled out, even back to the usual one
	const placeChanged = change === 'place' || change === 'both';
	const where = it.place && (it.place !== USUAL_PLACE || placeChanged) ? `📍 ${[it.place, it.address].filter(Boolean).join(', ')}` : '';
	const who = it.people.length ? `${it.people.length > 1 ? '👥' : '👤'} ${it.people.join(', ')}` : '';
	const detail = [where, who].filter(Boolean).join(' · ');
	return detail ? `    ${detail}` : null;
}

type LineOpts = {
	/** 'Wed' or 'Wed Dec 2'; empty in a one-day reminder */
	when: string;
	withLink: boolean;
	alsoWith: string[];
	change: Change;
};

function itemLines(it: Item, o: LineOpts): string[] {
	const time = timeRange(it);
	const stamp = [o.when, it.kind === 'lesson' ? '' : time].filter(Boolean).join(' ');
	const lead = stamp ? `*${stamp}* – ` : '';
	const what =
		it.kind === 'lesson' ? (it.title ? `"${it.title}"` : '_lesson details coming_') : (it.title ?? '_details coming_');

	if (it.status === 'cancelled') {
		const name = it.title ?? (it.kind === 'lesson' ? 'Lesson' : it.kind === 'oneoff' ? 'Event' : 'Activity');
		return [`❌ ${lead}~${name}~ _cancelled_`];
	}

	const with_ = o.alsoWith.length ? ` _(with ${o.alsoWith.join(' & ')})_` : '';
	const mark = o.change ? CHANGE_MARK[o.change] : null;
	const lines = [`${mark?.emoji ?? KIND_EMOJI[it.kind]} ${lead}${what}${with_}${mark?.note ?? ''}`];
	const detail = detailLine(it, o.change);
	if (detail) lines.push(detail);
	if (it.kind === 'lesson' && o.withLink && it.lesson_url) lines.push(`    ${it.lesson_url}`);
	if (it.notes?.trim()) lines.push(`    📝 _${clip(it.notes, NOTES_LIMIT)}_`);
	return lines;
}

function gapsOf(it: Item): string[] {
	if (it.status !== 'planned') return [];
	const missing: string[] = [];
	if (!it.title) missing.push(it.kind === 'lesson' ? 'lesson' : 'what');
	if (it.kind !== 'lesson' && !it.place) missing.push('where');
	if (!it.people.length) missing.push(it.kind === 'lesson' ? 'who teaches' : 'who’s in charge');
	return missing;
}

function blackoutLine(b: MessageData['blackouts'][number], hasSunday: boolean, when: string): string | null {
	const sunday = weekday(b.date) === 0;
	if (sunday && (!hasSunday || b.applies_to === 'activity')) return null;
	if (!sunday && b.applies_to === 'sunday') return null;
	const what = sunday ? 'No lessons' : 'No activities';
	return `🚫 ${when ? `*${when}* – ` : ''}${what}: ${b.reason}`;
}

// ------------------------------------------------------------------ the message
export type BuildOptions = {
	/** What the last sent announcement covering these dates was built from */
	previous?: MessageData | null;
	/** An update's note from the leader */
	note?: string | null;
};

export function buildMessage(type: AnnouncementType, data: MessageData, opts: BuildOptions = {}): Built {
	const community = data.community.name.toUpperCase();
	const primary = !data.community.has_sunday;
	const groupIds = new Set(data.groups.map((g) => g.id));
	const nameOf = new Map(data.groups.map((g) => [g.id, g.name]));
	const oneDay = data.from === data.to;

	const previous = opts.previous ? new Map(opts.previous.items.map((i) => [i.id, i])) : null;
	const prevRange: [string, string] | null = opts.previous ? [opts.previous.from, opts.previous.to] : null;

	const inRange = (date: string) => date >= data.from && date <= data.to;
	let items = data.items.filter((i) => inRange(i.date) && i.groups.some((g) => groupIds.has(g)));
	// An update shows what changed since the last message (everything, if nothing was sent before)
	if (type === 'update' && previous) {
		const changed = items.filter((i) => {
			const was = previous.get(i.id);
			return !was ? changeOf(i, previous, prevRange) === 'new' : was.status !== i.status || changeOf(i, previous, prevRange) !== null;
		});
		if (changed.length) items = changed;
	}
	const assignments = type === 'update' ? [] : data.assignments.filter((a) => inRange(a.date) && groupIds.has(a.group));

	const when = (date: string) => (oneDay ? '' : type === 'update' ? `${dayName(date)} ${monthDay(date)}` : dayName(date));
	const everyone = (it: Item) => data.groups.length > 1 && data.groups.every((g) => it.groups.includes(g.id));

	const gaps: Gap[] = [];
	const gapSeen = new Set<string>();
	const lineFor = (it: Item, groupId: string | null) => {
		const alsoWith =
			groupId === null ? [] : it.groups.filter((g) => g !== groupId && groupIds.has(g)).map((g) => nameOf.get(g)!);
		const missing = gapsOf(it);
		if (missing.length && !gapSeen.has(it.id)) {
			gapSeen.add(it.id);
			const group = everyone(it)
				? `All ${data.community.name}`
				: data.groups.filter((g) => it.groups.includes(g.id)).map((g) => g.name).join(' & ');
			const what = it.kind === 'lesson' ? 'lesson' : (it.title ?? (it.kind === 'oneoff' ? 'event' : 'activity'));
			gaps.push({ group, date: it.date, text: `${dayName(it.date)} ${monthDay(it.date)} ${what}: needs ${missing.join(', ')}` });
		}
		return itemLines(it, { when: when(it.date), withLink: type !== 'digest', alsoWith, change: changeOf(it, previous, prevRange) });
	};

	// Whole-community section: events every group shares, and no-meeting days
	const allLines: string[] = [];
	for (const it of items.filter(everyone)) allLines.push(...lineFor(it, null));
	if (type !== 'update')
		for (const b of data.blackouts.filter((x) => inRange(x.date))) {
			const line = blackoutLine(b, data.community.has_sunday, when(b.date));
			if (line) allLines.push(line);
		}

	// One section per group, in the fixed order
	const perGroup = data.groups.map((g) => {
		const lines: string[] = [];
		const mine = items.filter((it) => !everyone(it) && it.groups.includes(g.id));
		const roles = assignments.filter((a) => a.group === g.id);
		const dates = [...new Set([...mine.map((i) => i.date), ...roles.map((r) => r.date)])].sort();
		for (const d of dates) {
			for (const it of mine.filter((i) => i.date === d)) lines.push(...lineFor(it, g.id));
			for (const r of roles.filter((x) => x.date === d))
				lines.push(`${ASSIGNMENT_EMOJI} ${r.role}${oneDay || type === 'digest' ? '' : ` (${dayName(d)})`}: ${r.names.join(', ')}`);
		}
		return { names: [g.name], lines };
	});

	let groups = perGroup;
	if (type === 'digest') {
		const none = primary ? '_No activity this week_' : '_Nothing planned this week_';
		for (const g of groups) if (!g.lines.length) g.lines.push(none);
	} else {
		groups = groups.filter((g) => g.lines.length);
		// A reminder joins groups whose plans are identical ("DEACONS & TEACHERS")
		if (type === 'reminder') {
			const strip = (lines: string[]) => lines.map((l) => l.replace(/ _\(with [^)]*\)_/, ''));
			const joined: typeof groups = [];
			for (const g of groups) {
				const key = strip(g.lines).join('\n');
				const same = joined.find((j) => strip(j.lines).join('\n') === key);
				if (same) {
					same.names.push(...g.names);
					same.lines = strip(same.lines);
				} else joined.push({ names: [...g.names], lines: g.lines });
			}
			groups = joined;
		}
	}

	const sections: string[] = [];
	if (allLines.length) sections.push([`*${RULE} ALL ${community} ${RULE}*`, ...allLines].join('\n'));
	for (const g of groups) sections.push([`*${RULE} ${g.names.join(' & ').toUpperCase()} ${RULE}*`, ...g.lines].join('\n'));

	let header: string;
	if (type === 'digest') header = `📅 *${community} · Week of ${monthDay(data.from)}*\nFind your group below 👇`;
	else if (type === 'reminder') header = `⏰ *${community} · Tomorrow (${dayName(data.from)} ${monthDay(data.from)})*`;
	else {
		header = `🔔 *${community} · Update*`;
		if (opts.note?.trim()) header += `\n${opts.note.trim()}`;
	}
	if (!sections.length) sections.push(type === 'reminder' ? '_Nothing planned tomorrow_' : '_Nothing has changed_');

	return { header, sections, text: [header, ...sections].join('\n\n'), gaps };
}

// ------------------------------------------------------------------ sending
export function waLink(text: string): string {
	return `https://wa.me/?text=${encodeURIComponent(text)}`;
}

/**
 * Splits a message that would make too long a link into parts at group boundaries
 * ("Part 1 of 2"). A group section is never split.
 */
export function splitParts(built: Pick<Built, 'header' | 'sections' | 'text'>, budget = LINK_BUDGET): string[] {
	if (waLink(built.text).length <= budget) return [built.text];
	const parts: string[][] = [];
	let current: string[] = [];
	const fits = (secs: string[]) => waLink([built.header + ' (Part 10 of 10)', ...secs].join('\n\n')).length <= budget;
	for (const s of built.sections) {
		if (current.length && !fits([...current, s])) {
			parts.push(current);
			current = [];
		}
		current.push(s);
	}
	if (current.length) parts.push(current);
	const [first, ...rest] = built.header.split('\n');
	return parts.map((secs, i) => [[`${first} (Part ${i + 1} of ${parts.length})`, ...rest].join('\n'), ...secs].join('\n\n'));
}
