// What a parent link shows: the data public_schedule() returns, and the wording shared by the page
// and the calendar feed. Kept free of app imports so the calendar feed (a Cloudflare Pages Function)
// can use it too.

export type PublicItem = {
	id: string;
	kind: 'activity' | 'lesson' | 'oneoff';
	date: string; // YYYY-MM-DD
	start: string | null; // HH:MM
	end: string | null;
	title: string | null;
	lesson_url: string | null;
	status: 'planned' | 'cancelled';
	place: string | null;
	address: string | null; // shared public places only
	in_building: boolean;
	notes: string | null;
	people: string[];
	groups: string[];
	updated_at: string;
};

export type PublicSchedule = {
	scope: 'community' | 'group';
	title: string;
	community: { name: string; has_sunday: boolean };
	time_zone: string;
	today: string;
	from: string;
	to: string;
	groups: { id: string; name: string }[];
	shown_groups: string[];
	items: PublicItem[];
	assignments: { date: string; group: string; role: string; names: string[] }[];
	blackouts: { date: string; reason: string; applies_to: 'all' | 'activity' | 'sunday' }[];
};

const DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

function parts(date: string): [number, number, number] {
	const [y, m, d] = date.split('-').map(Number);
	return [y, m, d];
}

/** 'Saturday, November 28' */
export function longDate(date: string): string {
	const [y, m, d] = parts(date);
	return `${DAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()]}, ${MONTHS[m - 1]} ${d}`;
}

export function addDays(date: string, days: number): string {
	const [y, m, d] = parts(date);
	return new Date(Date.UTC(y, m - 1, d + days)).toISOString().slice(0, 10);
}

/** '19:00' → '7:00 pm' */
export function clock12(time: string): string {
	const [h, m] = time.split(':').map(Number);
	return `${h % 12 === 0 ? 12 : h % 12}:${String(m).padStart(2, '0')} ${h < 12 ? 'am' : 'pm'}`;
}

/** '7:00–8:30 pm', '9:00 am–12:00 pm', '' when there's no time yet */
export function timeRange(it: Pick<PublicItem, 'start' | 'end'>): string {
	if (!it.start) return '';
	if (!it.end) return clock12(it.start);
	const a = clock12(it.start);
	const b = clock12(it.end);
	return a.slice(-2) === b.slice(-2) ? `${a.slice(0, -3)}–${b}` : `${a}–${b}`;
}

export const KIND_LABEL = { activity: 'Activity', lesson: 'Sunday lesson', oneoff: 'Event' } as const;

/** The item's own name: its title, or what kind of thing it is. */
export function itemTitle(it: Pick<PublicItem, 'kind' | 'title'>): string {
	return it.title?.trim() || KIND_LABEL[it.kind];
}

/** Names of the item's groups, in community order ('Deacons & Teachers'). */
export function groupNames(s: PublicSchedule, ids: string[], except: string[] = []): string[] {
	return s.groups.filter((g) => ids.includes(g.id) && !except.includes(g.id)).map((g) => g.name);
}

export function joinNames(names: string[]): string {
	return names.length <= 2 ? names.join(' & ') : `${names.slice(0, -1).join(', ')} & ${names.at(-1)}`;
}

/** 'In charge' for activities and events, 'Teaching' for lessons */
export function peopleLabel(kind: PublicItem['kind']): string {
	return kind === 'lesson' ? 'Teaching' : 'In charge';
}

/** Sunday assignments go with that Sunday's lesson: same date, one of its (shown) groups. */
export function assignmentsFor(s: PublicSchedule, it: PublicItem) {
	if (it.kind !== 'lesson') return [];
	return s.assignments.filter((a) => a.date === it.date && it.groups.includes(a.group) && s.shown_groups.includes(a.group));
}

export function placeLine(it: Pick<PublicItem, 'place' | 'address'>): string {
	return [it.place, it.address].filter(Boolean).join(', ');
}

export function blackoutText(b: PublicSchedule['blackouts'][number]): string {
	const what = b.applies_to === 'activity' ? 'No activities' : b.applies_to === 'sunday' ? 'No Sunday lessons' : 'Nothing planned';
	return b.reason ? `${what}: ${b.reason}` : what;
}

/** The page and feed addresses for a link token. */
export function linkUrls(origin: string, token: string) {
	const host = origin.replace(/^https?:\/\//, '');
	const feed = `${origin}/cal/${token}.ics`;
	return {
		page: `${origin}/p/${token}`,
		feed,
		webcal: `webcal://${host}/cal/${token}.ics`,
		google: `https://calendar.google.com/calendar/render?cid=${encodeURIComponent(`webcal://${host}/cal/${token}.ics`)}`
	};
}
