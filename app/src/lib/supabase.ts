import { createClient } from '@supabase/supabase-js';
import type { Database } from './database.types.ts';
import { PUBLIC_SUPABASE_PUBLISHABLE_KEY, PUBLIC_SUPABASE_URL } from '$app/env/public';

export const supabase = createClient<Database>(PUBLIC_SUPABASE_URL, PUBLIC_SUPABASE_PUBLISHABLE_KEY, {
	auth: { flowType: 'pkce', detectSessionInUrl: true, persistSession: true }
});

/** Rule violations from the database carry a machine-readable hint (see the migration). */
export type RuleHint =
	| 'GYM_NOT_BUILDING_NIGHT'
	| 'GYM_ALREADY_HELD'
	| 'BUILDING_NIGHT_DEFAULTS'
	| 'NAME_YEAR_MISMATCH'
	| 'ASSIGNMENT_FULL'
	| 'ASSIGNMENT_NOT_SUNDAY'
	| 'LAST_ADMIN';
