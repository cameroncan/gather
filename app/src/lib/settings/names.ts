// Spotting names that are probably the same person typed two ways, for the Names tab.

export type ListedName = { id: string; name: string; uses: number; last: string | null; groups: string[] };

/** 'Ethan  B.' → 'ethan b' : case, punctuation and spacing don't matter */
export function normalize(name: string): string {
	return name
		.toLowerCase()
		.normalize('NFD')
		.replace(/[̀-ͯ]/g, '')
		.replace(/[.,'’"()-]/g, ' ')
		.replace(/\s+/g, ' ')
		.trim();
}

/** Same once tidied ('Ethan B.' / 'Ethan B'), or one is the other with the last name cut to an initial ('Ethan B' / 'Ethan Bennett'). */
export function probablySame(a: string, b: string): boolean {
	const x = normalize(a);
	const y = normalize(b);
	if (!x || !y) return false;
	if (x === y) return true;
	const [short, long] = x.length <= y.length ? [x, y] : [y, x];
	const s = short.split(' ');
	const l = long.split(' ');
	if (s.length < 2 || s.length !== l.length) return false;
	const initial = s.at(-1)!;
	return initial.length === 1 && s.slice(0, -1).join(' ') === l.slice(0, -1).join(' ') && l.at(-1)!.startsWith(initial);
}

/** Groups of two or more names that are probably the same person, most-used first in each. */
export function likelyDoubles(names: ListedName[]): ListedName[][] {
	const parent = names.map((_, i) => i);
	const find = (i: number): number => (parent[i] === i ? i : (parent[i] = find(parent[i])));
	for (let i = 0; i < names.length; i++)
		for (let j = i + 1; j < names.length; j++) if (probablySame(names[i].name, names[j].name)) parent[find(j)] = find(i);
	const groups = new Map<number, ListedName[]>();
	names.forEach((n, i) => groups.set(find(i), [...(groups.get(find(i)) ?? []), n]));
	return [...groups.values()]
		.filter((g) => g.length > 1)
		.map((g) => g.sort((a, b) => b.uses - a.uses || b.name.length - a.name.length));
}
