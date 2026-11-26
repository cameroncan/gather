<script lang="ts">
	import { parseNames } from './names.ts';

	// A comma-separated list of names with suggestions for the name being typed.
	// Commits (calls onCommit) when focus leaves or Enter is pressed and the list changed.

	type Props = {
		value: string;
		suggestions: string[];
		placeholder?: string;
		label: string;
		disabled?: boolean;
		gap?: boolean;
		onCommit: (names: string[]) => void;
	};
	let { value = $bindable(), suggestions, placeholder = '', label, disabled = false, gap = false, onCommit }: Props =
		$props();

	let open = $state(false);
	let active = $state(0);
	const listId = `people-${Math.random().toString(36).slice(2, 9)}`;

	const token = $derived(value.split(',').at(-1)?.trim().toLowerCase() ?? '');
	const matches = $derived.by(() => {
		if (!token) return [];
		const already = new Set(parseNames(value).map((n) => n.toLowerCase()));
		return suggestions
			.filter((s) => s.toLowerCase().includes(token) && !already.has(s.toLowerCase()))
			.sort((a, b) => Number(!a.toLowerCase().startsWith(token)) - Number(!b.toLowerCase().startsWith(token)))
			.slice(0, 6);
	});

	function accept(name: string) {
		const parts = value.split(',');
		parts[parts.length - 1] = ' ' + name;
		value = parts.map((p) => p.trim()).filter(Boolean).join(', ') + ', ';
		open = false;
		active = 0;
	}

	function commit() {
		open = false;
		const names = parseNames(value);
		value = names.join(', ');
		onCommit(names);
	}

	function onkeydown(e: KeyboardEvent) {
		if (open && matches.length) {
			if (e.key === 'ArrowDown') {
				e.preventDefault();
				active = (active + 1) % matches.length;
				return;
			}
			if (e.key === 'ArrowUp') {
				e.preventDefault();
				active = (active - 1 + matches.length) % matches.length;
				return;
			}
			if (e.key === 'Enter' || (e.key === 'Tab' && token)) {
				e.preventDefault();
				accept(matches[active]);
				return;
			}
			if (e.key === 'Escape') {
				open = false;
				return;
			}
		}
		if (e.key === 'Enter') {
			e.preventDefault();
			(e.currentTarget as HTMLInputElement).blur();
		}
	}
</script>

<div class="wrap">
	<input
		type="text"
		class:gap
		aria-label={label}
		role="combobox"
		aria-expanded={open && matches.length > 0}
		aria-controls={listId}
		aria-autocomplete="list"
		autocomplete="off"
		{placeholder}
		{disabled}
		bind:value
		oninput={() => {
			open = true;
			active = 0;
		}}
		onfocus={() => (open = true)}
		onblur={commit}
		{onkeydown}
	/>
	{#if open && matches.length > 0}
		<ul id={listId} role="listbox">
			{#each matches as m, i (m)}
				<li role="option" aria-selected={i === active}>
					<!-- mousedown keeps focus in the input so blur doesn't commit first -->
					<button type="button" tabindex="-1" onmousedown={(e) => { e.preventDefault(); accept(m); }}>{m}</button>
				</li>
			{/each}
		</ul>
	{/if}
</div>

<style>
	.wrap {
		position: relative;
	}
	input.gap:not(:focus) {
		border-bottom: 1px dashed var(--warn);
	}
	ul {
		position: absolute;
		z-index: 20;
		top: calc(100% + 2px);
		left: 0;
		min-width: 100%;
		margin: 0;
		padding: 4px;
		list-style: none;
		background: var(--surface);
		border: 1px solid var(--line);
		border-radius: 8px;
		box-shadow: 0 6px 18px rgb(0 0 0 / 0.15);
	}
	li button {
		font: inherit;
		font-size: 0.9rem;
		width: 100%;
		text-align: left;
		border: 0;
		background: none;
		color: var(--fg);
		padding: 6px 8px;
		border-radius: 6px;
		cursor: pointer;
		white-space: nowrap;
	}
	li[aria-selected='true'] button,
	li button:hover {
		background: var(--soft);
	}
</style>
