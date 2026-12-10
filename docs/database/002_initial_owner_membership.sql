-- ChatTicket Events — ensure the account creator becomes its first owner.
-- Apply after schema.sql. This closes the onboarding gap where RLS correctly
-- prevents a user with no membership from inserting their own owner membership.

begin;

create or replace function public.add_creator_as_organizer_owner()
returns trigger
language plpgsql
security definer
set search_path = public, auth
as $$
begin
  insert into public.organizer_members (
    organizer_account_id,
    user_id,
    role,
    membership_status,
    joined_at
  )
  values (
    new.id,
    new.created_by,
    'owner',
    'active',
    now()
  )
  on conflict (organizer_account_id, user_id) do nothing;

  return new;
end;
$$;

create trigger organizer_accounts_add_creator_owner
after insert on public.organizer_accounts
for each row execute function public.add_creator_as_organizer_owner();

commit;
