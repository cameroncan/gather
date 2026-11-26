import { supabase } from './supabase.ts';
import type { Person } from './auth.svelte.ts';

export type GroupInfo = {
	id: string;
	name: string;
	sort: number;
	lesson_audience: string | null;
	community: { id: string; name: string; sort: number; has_sunday: boolean };
};

const GROUP_FIELDS = 'id, name, sort, lesson_audience, community:communities(id, name, sort, has_sunday)';

function bySort(a: GroupInfo, b: GroupInfo) {
	return a.community.sort - b.community.sort || a.sort - b.sort;
}

/** Every active group, in message order. */
export async function loadAllGroups(): Promise<GroupInfo[]> {
	const { data, error } = await supabase
		.from('groups')
		.select(GROUP_FIELDS)
		.eq('active', true)
		.returns<GroupInfo[]>();
	if (error) throw error;
	return data.sort(bySort);
}

/** The groups this person plans for: the ones they lead, or every group for an admin. */
export async function loadPlannableGroups(person: Person): Promise<GroupInfo[]> {
	if (person.is_admin) return loadAllGroups();
	const { data, error } = await supabase
		.from('group_leaders')
		.select(`group:groups(${GROUP_FIELDS})`)
		.eq('person_id', person.id)
		.returns<{ group: GroupInfo }[]>();
	if (error) throw error;
	return data.map((r) => r.group).sort(bySort);
}

/** A readable message for a failed database call. Rule violations already carry one. */
export function errorMessage(error: { message?: string; code?: string } | null | undefined): string {
	if (!error) return '';
	if (error.code === '42501') return "You don't have permission to change that.";
	if (error.code === '23505') return 'That’s already in use.';
	return error.message ?? 'Something went wrong. Try again.';
}
