// Loading announcements and the data their messages are built from.
import { supabase } from '../supabase.ts';
import { errorMessage } from '../groups.ts';
import { buildMessage, type AnnouncementType, type Built, type MessageData } from './render.ts';

export type Status = 'pending' | 'notified_primary' | 'notified_backup' | 'sent' | 'skipped' | 'missed';

export type Announcement = {
	id: string;
	community_id: string;
	type: AnnouncementType;
	covers_from: string;
	covers_to: string;
	due_at: string;
	status: Status;
	note: string | null;
	sent_at: string | null;
	sent_by: string | null;
	sent_via: string | null;
	snapshot_text: string | null;
	community: { name: string } | null;
};

export const ANNOUNCEMENT_COLUMNS =
	'id, community_id, type, covers_from, covers_to, due_at, status, note, sent_at, sent_by, sent_via, snapshot_text, community:communities(name)';

export const TYPE_LABEL: Record<AnnouncementType, string> = {
	digest: 'Weekly announcement',
	reminder: 'Reminder',
	update: 'Update'
};

/** Names of people by id (the directory shows names only, never emails). */
export async function peopleNames(ids: (string | null)[]): Promise<Map<string, string>> {
	const wanted = [...new Set(ids.filter((x): x is string => !!x))];
	if (!wanted.length) return new Map();
	const { data } = await supabase.from('people_directory').select('id, name').in('id', wanted);
	return new Map((data ?? []).map((p) => [p.id!, p.name!]));
}

export async function loadAnnouncement(id: string): Promise<Announcement> {
	const { data, error } = await supabase.from('announcements').select(ANNOUNCEMENT_COLUMNS).eq('id', id).maybeSingle();
	if (error) throw new Error(errorMessage(error));
	if (!data) throw new Error('That announcement doesn’t exist (or was removed).');
	return data as Announcement;
}

export async function messageData(community: string, from: string, to: string): Promise<MessageData> {
	const { data, error } = await supabase.rpc('announcement_data', { p_community: community, p_from: from, p_to: to });
	if (error) throw new Error(errorMessage(error));
	return data as unknown as MessageData;
}

/**
 * What the last message sent for these dates was built from, so changes since can be marked.
 * A digest compares with nothing earlier (each week starts fresh).
 */
export async function previousData(a: Pick<Announcement, 'id' | 'community_id' | 'type' | 'covers_from' | 'covers_to'>): Promise<MessageData | null> {
	if (a.type === 'digest') return null;
	const { data } = await supabase
		.from('announcements')
		.select('snapshot_data')
		.eq('community_id', a.community_id)
		.eq('status', 'sent')
		.neq('id', a.id)
		.lte('covers_from', a.covers_to)
		.gte('covers_to', a.covers_from)
		.order('sent_at', { ascending: false })
		.limit(1)
		.maybeSingle();
	return (data?.snapshot_data as unknown as MessageData | null) ?? null;
}

export type Prepared = { built: Built; data: MessageData };

/** Builds the message from what's in the plan right now. */
export async function prepare(a: Pick<Announcement, 'id' | 'community_id' | 'type' | 'covers_from' | 'covers_to' | 'note'>): Promise<Prepared> {
	const [data, previous] = await Promise.all([messageData(a.community_id, a.covers_from, a.covers_to), previousData(a)]);
	return { data, built: buildMessage(a.type, data, { previous, note: a.note }) };
}

/** WhatsApp's *bold*, _italic_ and ~strike~ as safe HTML, for the preview. */
export function whatsappHtml(text: string): string {
	const esc = text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
	return esc
		.replace(/(^|[\s(])\*([^*\n]+)\*(?=$|[\s).,!?:;])/gm, '$1<strong>$2</strong>')
		.replace(/(^|[\s(])_([^_\n]+)_(?=$|[\s).,!?:;])/gm, '$1<em>$2</em>')
		.replace(/(^|[\s(])~([^~\n]+)~(?=$|[\s).,!?:;])/gm, '$1<s>$2</s>')
		.replace(/(https:\/\/[^\s<]+)/g, '<a href="$1" target="_blank" rel="noopener noreferrer">$1</a>');
}

const DAY_FMT = new Intl.DateTimeFormat('en-US', { timeZone: 'America/Chicago', weekday: 'short', month: 'short', day: 'numeric' });
const TIME_FMT = new Intl.DateTimeFormat('en-US', { timeZone: 'America/Chicago', hour: 'numeric', minute: '2-digit' });

/** An instant as 'Sun, Nov 29, 3:00 PM' in the ward's time zone */
export function formatInstant(iso: string): string {
	const d = new Date(iso);
	return `${DAY_FMT.format(d)}, ${TIME_FMT.format(d)}`;
}
