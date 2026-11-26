import { defineEnvVars } from '@sveltejs/kit/env';

// These values are public and are inlined at build time (static single-page app).
// Row-level security in the database is what protects data.
export const variables = defineEnvVars({
	PUBLIC_SUPABASE_URL: {
		public: true,
		static: true,
		description: 'Supabase project URL (local: http://127.0.0.1:54321)'
	},
	PUBLIC_SUPABASE_PUBLISHABLE_KEY: {
		public: true,
		static: true,
		description: 'Supabase publishable key (sb_publishable_…)'
	},
	PUBLIC_VAPID_KEY: {
		public: true,
		static: true,
		// Optional: without it the phone-notifications setting is hidden and only emails go out
		schema: (value: string | undefined) => value ?? '',
		description: 'Web Push VAPID public key (its private half is the Edge Function secret VAPID_PRIVATE_KEY)'
	}
});
