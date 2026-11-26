export type Kind = 'activity' | 'lesson' | 'oneoff';
export type Slot = 'in_charge' | 'assisting';

export const KIND_LABEL: Record<Kind, string> = { activity: 'Activity', lesson: 'Lesson', oneoff: 'Event' };

export function slotLabel(kind: Kind, slot: Slot): string {
	if (slot === 'assisting') return 'Assisting';
	return kind === 'lesson' ? 'Teaching' : 'In charge';
}

type PersonRow = { slot: Slot; sort: number; name: { display_name: string } | null };

export function peopleIn(rows: PersonRow[], slot: Slot): string[] {
	return rows
		.filter((p) => p.slot === slot && p.name)
		.sort((a, b) => a.sort - b.sort)
		.map((p) => p.name!.display_name);
}

/** What still needs filling in before the announcement goes out. */
export function missingDetails(g: {
	kind: Kind;
	status: string;
	title: string | null;
	location: unknown;
	place_name: string | null;
	gathering_people: PersonRow[];
}): string[] {
	if (g.status !== 'planned') return [];
	const missing: string[] = [];
	if (!g.title) missing.push(g.kind === 'lesson' ? 'lesson' : 'what');
	if (g.kind !== 'lesson' && !g.location && !g.place_name) missing.push('where');
	if (peopleIn(g.gathering_people, 'in_charge').length === 0)
		missing.push(g.kind === 'lesson' ? 'who teaches' : 'who’s in charge');
	return missing;
}

/** '19:00:00' → '19:00' for <input type="time"> */
export function toInputTime(t: string | null): string {
	return t ? t.slice(0, 5) : '';
}
