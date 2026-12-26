-- One saved copy of a person's training data, readable and writable only by them.

create table public.training_snapshots (
  user_id uuid primary key references auth.users (id) on delete cascade,
  revision integer not null check (revision > 0),
  payload jsonb not null,
  updated_at timestamptz not null default now(),
  constraint training_snapshots_payload check (jsonb_typeof(payload) = 'object' and payload ->> 'format' is not distinct from 'setline-backup'),
  -- The app stops at 20 MB. Postgres adds spaces when it writes the value out, so this allows a little more.
  constraint training_snapshots_size check (octet_length(payload::text) <= 24 * 1024 * 1024)
);

alter table public.training_snapshots enable row level security;

revoke all on table public.training_snapshots from public, anon, authenticated;
grant select, insert, update, delete on table public.training_snapshots to authenticated;

create policy "Read own snapshot" on public.training_snapshots
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Create own snapshot" on public.training_snapshots
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Update own snapshot" on public.training_snapshots
  for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "Delete own snapshot" on public.training_snapshots
  for delete to authenticated using ((select auth.uid()) = user_id);

-- Saves only over the revision the device last saw. 0 means the account should have no snapshot yet.
-- PostgREST turns the PT409 error into HTTP 409.
create function public.save_training_snapshot(expected_revision integer, new_payload jsonb)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  me uuid := auth.uid();
  saved public.training_snapshots;
begin
  if me is null then
    raise exception 'sign_in_required' using errcode = '42501';
  end if;
  if expected_revision = 0 then
    insert into public.training_snapshots (user_id, revision, payload)
    values (me, 1, new_payload)
    on conflict (user_id) do nothing
    returning * into saved;
  else
    update public.training_snapshots s
    set revision = s.revision + 1, payload = new_payload, updated_at = now()
    where s.user_id = me and s.revision = expected_revision
    returning * into saved;
  end if;
  if saved.user_id is null then
    raise exception 'stale_revision' using errcode = 'PT409';
  end if;
  return jsonb_build_object('revision', saved.revision, 'updated_at', saved.updated_at);
end;
$$;

revoke all on function public.save_training_snapshot(integer, jsonb) from public, anon;
grant execute on function public.save_training_snapshot(integer, jsonb) to authenticated;

-- Deletes the caller's own account and nothing else. The snapshot goes with it.
create function public.delete_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  me uuid := auth.uid();
begin
  if me is null then
    raise exception 'sign_in_required' using errcode = '42501';
  end if;
  delete from auth.users where id = me;
end;
$$;

revoke all on function public.delete_account() from public, anon;
grant execute on function public.delete_account() to authenticated;
