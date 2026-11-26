#!/usr/bin/env node
// Loads the youth Sunday lessons by hand. Normally not needed: the import-lessons Edge Function
// does this every week. Useful for a new database, or to pick up a month the day it's published.
//
//   node scripts/import-fsy-lessons.mjs | psql "$DATABASE_URL"
//
// Local: DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:54322/postgres
// It reads only the public lesson pages, from the current month until the first month that isn't
// published yet. Re-running is safe. How lessons are placed on Sundays: supabase/functions/import-lessons/fsy.js

import { loadLessons } from '../supabase/functions/import-lessons/fsy.js';

const month = new Date().toLocaleDateString('en-CA', { timeZone: 'America/Chicago' }).slice(0, 7);
const rows = await loadLessons(month, (line) => console.error(line));
if (!rows.length) {
	console.error('No published lessons found.');
	process.exit(1);
}
const json = JSON.stringify(rows);
if (json.includes('$lessons$')) throw new Error('Unexpected text in a lesson title');
console.log(`select public.import_lessons($lessons$${json}$lessons$::jsonb) as lesson_slots_updated;`);
console.error(`${rows.length} lessons`);
