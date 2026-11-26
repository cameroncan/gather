import { supabase } from '../supabase.ts';

/** Every name entered for the given years, keyed by year (names belong to a calendar year). */
export async function loadNamesByYear(years: number[]): Promise<Map<number, string[]>> {
	const { data } = await supabase
		.from('names')
		.select('year, display_name')
		.in('year', years)
		.order('display_name');
	const map = new Map<number, string[]>(years.map((y) => [y, []]));
	for (const n of data ?? []) map.get(n.year)?.push(n.display_name);
	return map;
}

export function yearOf(date: string): number {
	return Number(date.slice(0, 4));
}

export function parseNames(text: string): string[] {
	const seen = new Set<string>();
	const out: string[] = [];
	for (const raw of text.split(',')) {
		const name = raw.trim().replace(/\s+/g, ' ');
		if (name && !seen.has(name.toLowerCase())) {
			seen.add(name.toLowerCase());
			out.push(name);
		}
	}
	return out;
}
