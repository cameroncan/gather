import type { Session } from '@supabase/supabase-js';
import { supabase } from './supabase.ts';

export type Person = { id: string; name: string; is_admin: boolean };

/** Signed-in state. `person` is null when the email isn't on the ward's list of leaders. */
class AuthState {
	ready = $state(false);
	session = $state<Session | null>(null);
	person = $state<Person | null>(null);
	#started = false;

	async start() {
		if (this.#started) return;
		this.#started = true;
		const { data } = await supabase.auth.getSession();
		await this.#apply(data.session);
		this.ready = true;
		supabase.auth.onAuthStateChange((_event, session) => {
			// Supabase advises against awaiting its own calls inside this callback.
			setTimeout(() => void this.#apply(session), 0);
		});
	}

	async #apply(session: Session | null) {
		this.session = session;
		if (!session) {
			this.person = null;
			return;
		}
		const { data } = await supabase
			.from('people')
			.select('id, name, is_admin')
			.eq('auth_user_id', session.user.id)
			.maybeSingle();
		this.person = data;
	}

	async signOut() {
		await supabase.auth.signOut();
	}
}

export const auth = new AuthState();
