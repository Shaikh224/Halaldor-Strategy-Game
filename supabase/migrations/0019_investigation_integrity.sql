-- Transactional investigation entry point: debit Evidence and create the investigation together.
create or replace function start_investigation(p_investigator uuid, p_target uuid, p_type text, p_evidence integer default 1) returns uuid language plpgsql security definer set search_path = public as $fn$
declare
  season_week integer; new_id uuid; available integer;
begin
  if p_target is null or p_target = p_investigator then raise exception 'An investigation needs another player as its target'; end if;
  if p_evidence < 1 then raise exception 'At least 1 Evidence is required'; end if;
  if exists(select 1 from investigations where investigator_id = p_investigator and target_id = p_target and investigation_type = p_type and status in ('active','resolved_fail')) then raise exception 'A recent investigation of this target and type already exists'; end if;
  select evidence into available from players where id = p_investigator for update;
  if available is null or available < p_evidence then raise exception 'Not enough Evidence'; end if;
  select current_week into season_week from season_config where id = 1;
  update players set evidence = evidence - p_evidence, last_active_at = now() where id = p_investigator;
  insert into investigations(investigator_id,target_id,investigation_type,evidence_spent,week_opened) values(p_investigator,p_target,p_type,p_evidence,coalesce(season_week,0)) returning id into new_id;
  return new_id;
end;
 $fn$;
