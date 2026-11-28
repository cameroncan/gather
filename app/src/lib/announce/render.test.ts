// Run with: npm run test:unit  (Node's built-in test runner; no extra packages)
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildMessage, splitParts, waLink, type Item, type MessageData } from './render.ts';

const YW = 'g-yw', DEA = 'g-dea', TEA = 'g-tea', PRI = 'g-pri';

function item(p: Partial<Item> & Pick<Item, 'id' | 'date' | 'groups'>): Item {
	return {
		kind: 'activity', start: '19:00', end: '20:30', title: null, lesson_url: null, status: 'planned',
		place: 'Church', address: null, notes: null, people: [], ...p
	};
}

function youthWeek(): MessageData {
	return {
		community: { id: 'c-youth', name: 'Youth', has_sunday: true },
		from: '2026-11-30',
		to: '2026-12-06',
		groups: [
			{ id: YW, name: 'Young Women' },
			{ id: DEA, name: 'Deacons' },
			{ id: TEA, name: 'Teachers' },
			{ id: PRI, name: 'Priests' }
		],
		items: [
			item({ id: 'yw-wed', date: '2026-12-02', groups: [YW], title: 'Ornament crafts', place: 'Smith home', address: '12 Oak St', people: ['Ava M.', 'Mia R.'] }),
			item({ id: 'dt-wed', date: '2026-12-02', groups: [DEA, TEA], title: 'Food bank service', place: 'Food Bank', people: ['Ethan B.'] }),
			item({ id: 'all-sat', kind: 'oneoff', date: '2026-12-05', start: '10:00', end: '12:00', groups: [YW, DEA, TEA, PRI], title: 'Christmas service project', place: 'Church parking lot' }),
			item({ id: 'dea-sun', kind: 'lesson', date: '2026-12-06', start: '11:35', end: '12:00', groups: [DEA], title: 'Agency', lesson_url: 'https://example.org/agency', people: ['Owen P.'] })
		],
		assignments: [{ date: '2026-12-06', group: DEA, role: 'Passing', names: ['Ethan B.', 'Liam K.'] }],
		blackouts: []
	};
}

test('weekly digest: sections in order, shared events, combined groups, empty groups', () => {
	const m = buildMessage('digest', youthWeek());
	assert.equal(m.header, '📅 *YOUTH · Week of Nov 30*\nFind your group below 👇');
	const heads = m.sections.map((s) => s.split('\n')[0]);
	assert.deepEqual(heads, ['*━━ ALL YOUTH ━━*', '*━━ YOUNG WOMEN ━━*', '*━━ DEACONS ━━*', '*━━ TEACHERS ━━*', '*━━ PRIESTS ━━*']);
	assert.match(m.sections[0], /⭐ \*Sat 10:00–12:00\* – Christmas service project/);
	assert.match(m.sections[1], /🎯 \*Wed 7:00–8:30\* – Ornament crafts\n {4}📍 Smith home, 12 Oak St · 👥 Ava M\., Mia R\./);
	assert.match(m.sections[2], /Food bank service _\(with Teachers\)_/);
	assert.match(m.sections[3], /Food bank service _\(with Deacons\)_/);
	assert.match(m.sections[2], /📖 \*Sun\* – "Agency"\n {4}👤 Owen P\./);
	assert.match(m.sections[2], /📋 Passing: Ethan B\., Liam K\./);
	assert.ok(!m.text.includes('https://example.org/agency'), 'the digest leaves lesson links for the reminder');
	assert.equal(m.sections[4], '*━━ PRIESTS ━━*\n_Nothing planned this week_');
});

test('Primary digest says "No activity this week" for every group in a quiet week', () => {
	const m = buildMessage('digest', {
		community: { id: 'c-pri', name: 'Primary', has_sunday: false },
		from: '2026-12-07', to: '2026-12-13',
		groups: [{ id: 'b1', name: 'Younger Girls' }, { id: 'b2', name: 'Older Girls' }],
		items: [], assignments: [], blackouts: []
	});
	assert.equal(m.text, '📅 *PRIMARY · Week of Dec 7*\nFind your group below 👇\n\n*━━ YOUNGER GIRLS ━━*\n_No activity this week_\n\n*━━ OLDER GIRLS ━━*\n_No activity this week_');
});

test('reminder: only groups with something that day, identical groups joined, links included', () => {
	const d = youthWeek();
	d.from = d.to = '2026-12-02';
	d.items = d.items.filter((i) => i.date === '2026-12-02');
	d.items.push(item({ id: 'pri-wed', date: '2026-12-02', groups: [PRI], title: 'Temple baptisms', status: 'cancelled' }));
	const m = buildMessage('reminder', d);
	assert.equal(m.header, '⏰ *YOUTH · Tomorrow (Wed Dec 2)*');
	const heads = m.sections.map((s) => s.split('\n')[0]);
	assert.deepEqual(heads, ['*━━ YOUNG WOMEN ━━*', '*━━ DEACONS & TEACHERS ━━*', '*━━ PRIESTS ━━*']);
	assert.match(m.sections[1], /^\*━━ DEACONS & TEACHERS ━━\*\n🎯 \*7:00–8:30\* – Food bank service\n/);
	assert.equal(m.sections[2], '*━━ PRIESTS ━━*\n❌ *7:00–8:30* – ~Temple baptisms~ _cancelled_');

	const sun = youthWeek();
	sun.from = sun.to = '2026-12-06';
	sun.items = sun.items.filter((i) => i.date === '2026-12-06');
	assert.match(buildMessage('reminder', sun).text, /"Agency"\n {4}👤 Owen P\.\n {4}https:\/\/example\.org\/agency\n📋 Passing/);
});

test('changes since the last message are marked', () => {
	const before = youthWeek();
	const after = youthWeek();
	after.items[0] = { ...after.items[0], start: '18:30' };
	after.items[1] = { ...after.items[1], place: 'Church' };
	after.items.push(item({ id: 'pri-new', date: '2026-12-02', groups: [PRI], title: 'Bowling' }));
	const m = buildMessage('reminder', { ...after, from: '2026-12-02', to: '2026-12-02', items: after.items.filter((i) => i.date === '2026-12-02') }, { previous: before });
	assert.match(m.text, /🔄 \*6:30–8:30\* – Ornament crafts _time changed_/);
	assert.match(m.text, /🔄 \*7:00–8:30\* – Food bank service _place changed_\n {4}📍 Church · 👤 Ethan B\./, 'a place that changed is shown, even the church');
	assert.match(m.text, /🆕 \*7:00–8:30\* – Bowling$/);
});

test('an update shows only what changed, with the leader’s note', () => {
	const before = youthWeek();
	const after = youthWeek();
	after.items[0] = { ...after.items[0], status: 'cancelled' };
	const m = buildMessage('update', after, { previous: before, note: 'Sorry for the short notice!' });
	assert.equal(m.text, '🔔 *YOUTH · Update*\nSorry for the short notice!\n\n*━━ YOUNG WOMEN ━━*\n❌ *Wed Dec 2 7:00–8:30* – ~Ornament crafts~ _cancelled_');
});

test('gaps list what leaders still need to fill in, once per gathering', () => {
	const d = youthWeek();
	d.items.push(item({ id: 'gap', date: '2026-12-02', groups: [PRI, TEA], place: null }));
	const m = buildMessage('digest', d);
	assert.match(m.text, /🎯 \*Wed 7:00–8:30\* – _details coming_/);
	assert.deepEqual(m.gaps, [
		{ group: 'All Youth', date: '2026-12-05', text: 'Sat Dec 5 Christmas service project: needs who’s in charge' },
		{ group: 'Teachers & Priests', date: '2026-12-02', text: 'Wed Dec 2 activity: needs what, where, who’s in charge' }
	]);
});

test('notes are clipped for WhatsApp; no-meeting days are announced', () => {
	const d = youthWeek();
	d.items[0].notes = 'x'.repeat(300);
	d.blackouts = [{ date: '2026-12-06', reason: 'Stake conference', applies_to: 'all' }];
	const m = buildMessage('digest', d);
	assert.match(m.text, new RegExp(`📝 _x{199}…_`));
	assert.match(m.sections[0], /🚫 \*Sun\* – No lessons: Stake conference/);
});

test('a message too long for one link splits between group sections', () => {
	const m = buildMessage('digest', youthWeek());
	assert.deepEqual(splitParts(m), [m.text]);
	const parts = splitParts(m, 900);
	assert.ok(parts.length > 1);
	parts.forEach((p, i) => {
		assert.ok(p.startsWith(`📅 *YOUTH · Week of Nov 30* (Part ${i + 1} of ${parts.length})`));
		assert.ok(waLink(p).length <= 900);
	});
	const body = (p: string) => p.split('\n\n').slice(1);
	assert.deepEqual(parts.flatMap(body), m.sections, 'every section appears once, whole');
});

test('Primary and Youth activities share one icon', () => {
	const data: MessageData = {
		community: { id: 'c-pri', name: 'Primary', has_sunday: false },
		from: '2026-11-30',
		to: '2026-12-06',
		groups: [{ id: 'g-yg', name: 'Younger Girls' }],
		items: [item({ id: 'yg-wed', date: '2026-12-02', groups: ['g-yg'], title: 'Bead bracelets' })],
		assignments: [],
		blackouts: []
	};
	assert.match(buildMessage('digest', data).text, /🎯 \*Wed 7:00–8:30\* – Bead bracelets/);
});

test('the church goes without saying; one person 👤, several 👥', () => {
	const d = youthWeek();
	d.items = [
		item({ id: 'c1', date: '2026-12-02', groups: [YW], title: 'Chair soccer', place: 'Church', people: ['Jim'] }),
		item({ id: 'c2', date: '2026-12-02', groups: [DEA], title: 'Skating', place: 'Rink', people: ['Jim', 'Bob'] }),
		item({ id: 'c3', date: '2026-12-02', groups: [TEA], title: 'Games', place: 'Church' })
	];
	const m = buildMessage('digest', d);
	assert.match(m.text, /Chair soccer\n {4}👤 Jim\n/);
	assert.match(m.text, /Skating\n {4}📍 Rink · 👥 Jim, Bob\n/);
	assert.match(m.text, /Games\n\n/, 'no empty detail line');
});
