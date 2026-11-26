export type Location = { id: string; name: string; is_gym: boolean; in_building: boolean };
export type Blackout = { date: string; reason: string; applies_to: 'activity' | 'sunday' | 'all' };
export type Mode = 'activity' | 'lesson' | 'assignments' | 'oneoff';
export type GroupSet = { id: string; name: string; sort: number; community_id: string; members: string[] };
