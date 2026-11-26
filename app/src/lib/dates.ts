// Dates in Gather are local calendar dates ('YYYY-MM-DD') in the ward's time zone, never
// instants. These helpers never pass through UTC, so a date can't shift by a day.

export const WARD_TIME_ZONE = 'America/Chicago';

export function todayInWard(now = new Date()): string {
	// en-CA formats as YYYY-MM-DD
	return new Intl.DateTimeFormat('en-CA', { timeZone: WARD_TIME_ZONE }).format(now);
}

function parts(date: string): [number, number, number] {
	const [y, m, d] = date.split('-').map(Number);
	return [y, m, d];
}

function toDate(date: string): Date {
	const [y, m, d] = parts(date);
	return new Date(y, m - 1, d, 12); // noon avoids any DST edge
}

function fromDate(dt: Date): string {
	const y = dt.getFullYear();
	const m = String(dt.getMonth() + 1).padStart(2, '0');
	const d = String(dt.getDate()).padStart(2, '0');
	return `${y}-${m}-${d}`;
}

export function addDays(date: string, days: number): string {
	const dt = toDate(date);
	dt.setDate(dt.getDate() + days);
	return fromDate(dt);
}

/** Monday of the week containing `date` (digests cover Monday → Sunday). */
export function weekStart(date: string): string {
	const dt = toDate(date);
	const offset = (dt.getDay() + 6) % 7; // Mon = 0 … Sun = 6
	return addDays(date, -offset);
}

export function formatDay(date: string): string {
	return toDate(date).toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric' });
}

export function formatWeek(date: string): string {
	return 'Week of ' + toDate(date).toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
}

/** '19:00:00' → '7:00 pm' */
export function formatTime(time: string | null): string {
	if (!time) return '';
	const [h, m] = time.split(':').map(Number);
	const suffix = h >= 12 ? 'pm' : 'am';
	const h12 = h % 12 === 0 ? 12 : h % 12;
	return `${h12}:${String(m).padStart(2, '0')} ${suffix}`;
}

export function formatTimeRange(start: string | null, end: string | null): string {
	if (!start) return '';
	return end ? `${formatTime(start)}–${formatTime(end)}` : formatTime(start);
}
