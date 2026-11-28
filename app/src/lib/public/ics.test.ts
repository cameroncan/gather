// Run with: npm run test:unit
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildCalendar, escapeText, fold } from './ics.ts';
import { timeRange, type PublicItem, type PublicSchedule } from './schedule.ts';

const DEA = 'g-dea', TEA = 'g-tea';
function item(p: Partial<PublicItem> & Pick<PublicItem, 'id' | 'date'>): PublicItem {
	return {
		kind: 'activity', start: '19:00', end: '20:30', title: null, lesson_url: null, status: 'planned',
		place: 'Church', address: '100 Main St', in_building: true, notes: null, people: [], groups: [DEA],
		updated_at: '2026-11-20T10:00:00Z', ...p
	};
}
function schedule(p: Partial<PublicSchedule> = {}): PublicSchedule {
	return {
		scope: 'group', title: 'Deacons', community: { name: 'Youth', has_sunday: true }, time_zone: 'America/Chicago',
		today: '2026-11-27', from: '2026-11-27', to: '2027-01-22',
		groups: [{ id: DEA, name: 'Deacons' }, { id: TEA, name: 'Teachers' }], shown_groups: [DEA],
		items: [], assignments: [], blackouts: [], ...p
	};
}
const PAGE = 'https://gather.example/p/abc';
const unfold = (ics: string) => ics.replace(/\r\n /g, '');

test('an evening activity is a timed event in Central time', () => {
	const ics = buildCalendar(schedule({ items: [item({ id: 'a1', date: '2026-12-02', title: 'Bowling', people: ['Ethan B.'], notes: 'Bring $5' })] }), PAGE);
	assert.match(ics, /DTSTART;TZID=America\/Chicago:20261202T190000\r\n/);
	assert.match(ics, /DTEND;TZID=America\/Chicago:20261202T203000\r\n/);
	assert.match(ics, /SUMMARY:Bowling\r\n/);
	assert.match(ics, /LOCATION:Church\\, 100 Main St\r\n/);
	assert.match(unfold(ics), /DESCRIPTION:In charge: Ethan B\.\\nBring \$5\\n/);
	assert.match(ics, /BEGIN:VTIMEZONE/);
	assert.ok(ics.endsWith('END:VCALENDAR\r\n'));
});

test('no time yet: an all-day event', () => {
	const ics = buildCalendar(schedule({ items: [item({ id: 'a2', date: '2026-12-31', start: null, end: null, kind: 'oneoff', title: 'Party' })] }), PAGE);
	assert.match(ics, /DTSTART;VALUE=DATE:20261231\r\nDTEND;VALUE=DATE:20270101\r\n/);
});

test('cancelled stays in the calendar, marked cancelled', () => {
	const ics = buildCalendar(schedule({ items: [item({ id: 'a3', date: '2026-12-09', status: 'cancelled', title: 'Hike' })] }), PAGE);
	assert.match(ics, /SUMMARY:Cancelled: Hike/);
	assert.match(ics, /STATUS:CANCELLED/);
});

test('combined with another group says so; a community feed names the groups', () => {
	const it = item({ id: 'a4', date: '2026-12-16', title: 'Service', groups: [DEA, TEA] });
	assert.match(buildCalendar(schedule({ items: [it] }), PAGE), /SUMMARY:Service \(with Teachers\)/);
	const all = schedule({ scope: 'community', title: 'Youth', shown_groups: [DEA, TEA], items: [it] });
	assert.match(buildCalendar(all, PAGE), /SUMMARY:Deacons & Teachers: Service/);
});

test('a Sunday lesson carries its teacher, assignments and link', () => {
	const it = item({ id: 'l1', kind: 'lesson', date: '2026-12-06', start: '10:40', end: '11:30', title: 'Faith', people: ['Sam'], lesson_url: 'https://example.org/l' });
	const ics = unfold(buildCalendar(schedule({ items: [it], assignments: [{ date: '2026-12-06', group: DEA, role: 'Passing', names: ['A', 'B'] }] }), PAGE));
	assert.match(ics, /SUMMARY:Lesson: Faith/);
	assert.match(ics, /Teaching: Sam\\nPassing: A\\, B\\nLesson: https:\/\/example\.org\/l/);
	assert.match(ics, /URL:https:\/\/example\.org\/l/);
});

test('text is escaped and long lines fold without splitting characters', () => {
	assert.equal(escapeText('a,b;c\\d\ne'), 'a\\,b\\;c\\\\d\\ne');
	const long = 'SUMMARY:' + '🎉'.repeat(40);
	const folded = fold(long);
	for (const line of folded.split('\r\n')) assert.ok(new TextEncoder().encode(line).length <= 75);
	assert.equal(folded.replace(/\r\n /g, ''), long);
});

test('times read naturally on the page', () => {
	assert.equal(timeRange({ start: '19:00', end: '20:30' }), '7:00–8:30 pm');
	assert.equal(timeRange({ start: '09:00', end: '12:00' }), '9:00 am–12:00 pm');
	assert.equal(timeRange({ start: null, end: null }), '');
});
