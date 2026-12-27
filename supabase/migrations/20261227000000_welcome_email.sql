-- Sends one welcome email when a person's email address is first confirmed.
-- The address and shared secret of the function that sends it are kept in Vault. Without them nothing is sent.

create extension if not exists pg_net;

create function public.send_welcome_email()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target text;
  secret text;
begin
  select decrypted_secret into target from vault.decrypted_secrets where name = 'welcome_email_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'welcome_email_secret';
  if new.email is not null and target is not null and secret is not null then
    -- Queued, so signing up never waits for the email.
    perform net.http_post(url := target, body := jsonb_build_object('email', new.email),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-welcome-secret', secret));
  end if;
  return new;
exception when others then
  -- A missed welcome email must never stop someone from signing up.
  raise warning 'welcome email not queued: %', sqlerrm;
  return new;
end;
$$;

revoke all on function public.send_welcome_email() from public, anon, authenticated;

-- Email accounts are confirmed after they are created. Apple and Google accounts can arrive already confirmed.
create trigger welcome_on_confirm after update of email_confirmed_at on auth.users
  for each row when (old.email_confirmed_at is null and new.email_confirmed_at is not null)
  execute function public.send_welcome_email();
create trigger welcome_on_create after insert on auth.users
  for each row when (new.email_confirmed_at is not null)
  execute function public.send_welcome_email();
