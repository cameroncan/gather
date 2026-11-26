// One save indicator for the whole Plan page (shown next to the title), so rows never change
// size to say "Saving…" or "Saved".
class SaveStatus {
	pending = $state(0);
	error = $state('');
	lastSaved = $state<number | null>(null);

	begin() {
		this.pending++;
		this.error = '';
	}

	end(error?: string) {
		this.pending = Math.max(0, this.pending - 1);
		if (error) this.error = error;
		else this.lastSaved = Date.now();
	}

	reset() {
		this.pending = 0;
		this.error = '';
		this.lastSaved = null;
	}
}

export const saveStatus = new SaveStatus();

/** Calls fn every `ms` while the tab is visible, and right away when the tab comes back. */
export function poll(fn: () => void, ms = 15000): () => void {
	const tick = () => {
		if (document.visibilityState === 'visible') fn();
	};
	const timer = setInterval(tick, ms);
	const onVisible = () => {
		if (document.visibilityState === 'visible') fn();
	};
	document.addEventListener('visibilitychange', onVisible);
	window.addEventListener('focus', onVisible);
	return () => {
		clearInterval(timer);
		document.removeEventListener('visibilitychange', onVisible);
		window.removeEventListener('focus', onVisible);
	};
}

/** '19:00', '20:30' → '7–8:30p'; mixed am/pm → '10a–1:30p'. */
export function compactTimeRange(start: string, end: string): string {
	const part = (t: string) => {
		const [h, m] = t.split(':').map(Number);
		const pm = h >= 12;
		const h12 = h % 12 || 12;
		return { text: m ? `${h12}:${String(m).padStart(2, '0')}` : `${h12}`, pm };
	};
	if (!start && !end) return '';
	if (!end) {
		const a = part(start);
		return `${a.text}${a.pm ? 'p' : 'a'}`;
	}
	const a = part(start || end);
	const b = part(end);
	return a.pm === b.pm ? `${a.text}–${b.text}${b.pm ? 'p' : 'a'}` : `${a.text}${a.pm ? 'p' : 'a'}–${b.text}${b.pm ? 'p' : 'a'}`;
}
