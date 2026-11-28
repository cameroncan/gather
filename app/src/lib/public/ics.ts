// Builds the calendar feed (iCalendar, RFC 5545) for a parent link. Pure: the Pages Function in
// functions/cal/ fetches the data and serves this.
import {
	addDays,
	assignmentsFor,
	groupNames,
	itemTitle,
	joinNames,
	peopleLabel,
	placeLine,
	type PublicItem,
	type PublicSchedule
} from './schedule.ts';

// US Central time, with the daylight-saving rules in force since 2007
const VTIMEZONE = [
	'BEGIN:VTIMEZONE',
	'TZID:America/Chicago',
	'BEGIN:DAYLIGHT',
	'TZOFFSETFROM:-0600',
	'TZOFFSETTO:-0500',
	'TZNAME:CDT',
	'DTSTART:19700308T020000',
	'RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=2SU',
	'END:DAYLIGHT',
	'BEGIN:STANDARD',
	'TZOFFSETFROM:-0500',
	'TZOFFSETTO:-0600',
	'TZNAME:CST',
	'DTSTART:19701101T020000',
	'RRULE:FREQ=YEARLY;BYMONTH=11;BYDAY=1SU',
	'END:STANDARD',
	'END:VTIMEZONE'
];

/** Text values: backslash, semicolon, comma and newlines escaped. */
export function escapeText(s: string): string {
	return s.replace(/\\/g, '\\\\').replace(/;/g, '\\;').replace(/,/g, '\\,').replace(/\r?\n/g, '\\n');
}

/** Lines longer than 75 bytes continue on the next line after a space, never mid-character. */
export function fold(line: string): string {
	const enc = new TextEncoder();
	if (enc.encode(line).length <= 75) return line;
	const out: string[] = [];
	let current = '';
	let bytes = 0;
	for (const ch of line) {
		const size = enc.encode(ch).length;
		const limit = out.length === 0 ? 75 : 74; // continuation lines start with a space
		if (bytes + size > limit) {
			out.push(current);
			current = '';
			bytes = 0;
		}
		current += ch;
		bytes += size;
	}
	out.push(current);
	return out.join('\r\n ');
}

const compactDate = (date: string) => date.replaceAll('-', '');
const localStamp = (date: string, time: string) => `${compactDate(date)}T${time.replace(':', '').padEnd(4, '0')}00`;

/** 2026-11-27T14:00:03.32+00:00 → 20261127T140003Z */
export function utcStamp(iso: string | Date): string {
	return new Date(iso).toISOString().replace(/[-:]/g, '').replace(/\.\d+/, '');
}

function plusHour(time: string): string {
	const [h, m] = time.split(':').map(Number);
	return `${String(Math.min(h + 1, 23)).padStart(2, '0')}:${String(h + 1 > 23 ? 59 : m).padStart(2, '0')}`;
}

export function summaryOf(s: PublicSchedule, it: PublicItem): string {
	let text = itemTitle(it);
	if (it.kind === 'lesson' && it.title) text = `Lesson: ${it.title}`;
	if (s.scope === 'community') {
		text = `${joinNames(groupNames(s, it.groups))}: ${text}`;
	} else {
		const others = groupNames(s, it.groups, s.shown_groups);
		if (others.length) text += ` (with ${joinNames(others)})`;
	}
	return it.status === 'cancelled' ? `Cancelled: ${text}` : text;
}

function descriptionOf(s: PublicSchedule, it: PublicItem, pageUrl: string): string {
	const lines: string[] = [];
	if (it.status === 'cancelled') lines.push('This has been cancelled.');
	if (it.people.length) lines.push(`${peopleLabel(it.kind)}: ${it.people.join(', ')}`);
	for (const a of assignmentsFor(s, it)) {
		const who = s.scope === 'community' ? `${groupNames(s, [a.group])[0]} ` : '';
		lines.push(`${who}${a.role}: ${a.names.join(', ')}`);
	}
	if (it.notes?.trim()) lines.push(it.notes.trim());
	if (it.lesson_url) lines.push(`Lesson: ${it.lesson_url}`);
	if (lines.length) lines.push('');
	lines.push(`Plans can change. The latest is always at ${pageUrl}`);
	return lines.join('\n');
}

function event(s: PublicSchedule, it: PublicItem, pageUrl: string, now: Date): string[] {
	const lines = [
		'BEGIN:VEVENT',
		`UID:${it.id}@gather`,
		`DTSTAMP:${utcStamp(now)}`,
		`LAST-MODIFIED:${utcStamp(it.updated_at)}`,
		// Grows with every change, so calendars take the newest version
		`SEQUENCE:${Math.max(0, Math.floor((new Date(it.updated_at).getTime() - Date.UTC(2026, 0, 1)) / 60000))}`
	];
	if (it.start) {
		lines.push(`DTSTART;TZID=America/Chicago:${localStamp(it.date, it.start)}`);
		lines.push(`DTEND;TZID=America/Chicago:${localStamp(it.date, it.end ?? plusHour(it.start))}`);
	} else {
		lines.push(`DTSTART;VALUE=DATE:${compactDate(it.date)}`);
		lines.push(`DTEND;VALUE=DATE:${compactDate(addDays(it.date, 1))}`);
	}
	lines.push(`SUMMARY:${escapeText(summaryOf(s, it))}`);
	const place = placeLine(it);
	if (place) lines.push(`LOCATION:${escapeText(place)}`);
	lines.push(`DESCRIPTION:${escapeText(descriptionOf(s, it, pageUrl))}`);
	lines.push(`URL:${it.lesson_url ?? pageUrl}`);
	lines.push(`STATUS:${it.status === 'cancelled' ? 'CANCELLED' : 'CONFIRMED'}`);
	lines.push('TRANSP:OPAQUE', 'END:VEVENT');
	return lines;
}

export function buildCalendar(s: PublicSchedule, pageUrl: string, now = new Date()): string {
	const name = s.scope === 'community' ? `${s.title} (all groups)` : `${s.title} · ${s.community.name}`;
	const lines = [
		'BEGIN:VCALENDAR',
		'VERSION:2.0',
		'PRODID:-//Gather//Ward calendar//EN',
		'CALSCALE:GREGORIAN',
		'METHOD:PUBLISH',
		`X-WR-CALNAME:${escapeText(name)}`,
		`X-WR-CALDESC:${escapeText(`What's coming up for ${s.title}. Plans can change; the latest is at ${pageUrl}`)}`,
		'X-WR-TIMEZONE:America/Chicago',
		'REFRESH-INTERVAL;VALUE=DURATION:PT6H',
		'X-PUBLISHED-TTL:PT6H',
		...VTIMEZONE,
		...s.items.flatMap((it) => event(s, it, pageUrl, now)),
		'END:VCALENDAR'
	];
	return lines.map(fold).join('\r\n') + '\r\n';
}
