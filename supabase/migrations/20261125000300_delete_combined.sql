-- Deleting several gatherings at once failed when the set held a combined gathering and a slot
-- merged into it ("tuple to be updated was already modified"): the per-row BEFORE DELETE trigger
-- tried to restore a merged slot that the same statement was deleting. Restore merged slots once,
-- after the statement, instead. The foreign key nulls merged_into_id first, so for that moment a
-- merged slot may have no target; the check now only requires that a target means "merged".

drop trigger gatherings_before_delete on public.gatherings;
drop function public.gathering_before_delete();

alter table public.gatherings drop constraint merged_has_target;
alter table public.gatherings
  add constraint merged_has_target check (merged_into_id is null or status = 'merged');

-- Deleting a combined gathering gives the merged groups their own slots back.
create function public.gathering_after_delete() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.gatherings set status = 'planned'
   where status = 'merged' and merged_into_id is null;
  return null;
end $$;

create trigger gatherings_after_delete
  after delete on public.gatherings
  for each statement execute function public.gathering_after_delete();
