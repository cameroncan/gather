import { errorMessage } from '../groups.ts';
import { saveStatus } from '../plan/saveStatus.svelte.ts';

/** Runs one database write under the page's save indicator. Returns an error message, or ''. */
export async function saving(write: PromiseLike<{ error: { message?: string; code?: string } | null }>): Promise<string> {
	saveStatus.begin();
	try {
		const { error } = await write;
		const message = errorMessage(error);
		saveStatus.end(message || undefined);
		return message;
	} catch (e) {
		const message = errorMessage(e as Error);
		saveStatus.end(message);
		return message;
	}
}

export const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
export const ORDINALS = ['1st', '2nd', '3rd', '4th', '5th'];

export type Community = { id: string; name: string; sort: number; has_sunday: boolean };
