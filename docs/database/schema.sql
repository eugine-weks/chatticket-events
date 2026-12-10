-- ChatTicket Events — PostgreSQL / Supabase foundation
-- Migration: 001_initial_schema.sql
-- Target: Supabase PostgreSQL (auth.users, auth.uid(), pgcrypto available)
-- Money is stored in integer KES cents? No: all monetary amounts below are whole KES.
-- If sub-shilling pricing is ever required, migrate deliberately to BIGINT minor units.
--
-- IMPORTANT:
-- 1. Apply in a Supabase migration, not by exposing the service-role key to a client.
-- 2. Payment callbacks, ticket issuance, capacity reservation and payouts must run
--    through trusted server-side transactions/RPCs with idempotency.
-- 3. Review RLS against the deployed API before production launch.

begin;

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- 1. ORGANIZER ACCOUNTS & MEMBERSHIP
-- One account can represent an individual OR an institution/team.
-- Multiple auth.users can collaborate on an institutional account.
-- ---------------------------------------------------------------------------

create table public.organizer_accounts (
  id uuid primary key default gen_random_uuid(),
  account_type text not null check (account_type in ('individual', 'organization')),
  display_name text not null check (length(trim(display_name)) between 2 and 160),
  legal_name text,
  registration_number text,
  contact_email text,
  contact_phone text not null,
  payout_phone text,
  payout_name text,
  verification_status text not null default 'unverified'
    check (verification_status in ('unverified', 'pending', 'verified', 'rejected', 'suspended')),
  status text not null default 'active'
    check (status in ('active', 'suspended', 'closed')),
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (
    (account_type = 'individual' and legal_name is null and registration_number is null)
    or account_type = 'organization'
  )
);

create unique index organizer_accounts_registration_number_uidx
  on public.organizer_accounts (registration_number)
  where registration_number is not null;

create table public.organizer_members (
  id uuid primary key default gen_random_uuid(),
  organizer_account_id uuid not null references public.organizer_accounts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner', 'admin', 'event_manager', 'finance', 'viewer')),
  membership_status text not null default 'active'
    check (membership_status in ('invited', 'active', 'suspended', 'removed')),
  invited_by uuid references auth.users(id) on delete set null,
  joined_at timestamptz,
  created_at timestamptz not null default now(),
  unique (organizer_account_id, user_id)
);

create index organizer_members_user_idx on public.organizer_members(user_id);
create index organizer_members_account_role_idx
  on public.organizer_members(organizer_account_id, role)
  where membership_status = 'active';

-- ---------------------------------------------------------------------------
-- 2. EVENTS & EVENT-LEVEL STAFF
-- ---------------------------------------------------------------------------

create table public.events (
  id uuid primary key default gen_random_uuid(),
  organizer_account_id uuid not null references public.organizer_accounts(id) on delete restrict,
  slug text not null unique,
  title text not null check (length(trim(title)) between 3 and 180),
  description text,
  category text,
  venue_name text not null,
  venue_address text,
  city text,
  country_code char(2) not null default 'KE',
  starts_at timestamptz not null,
  ends_at timestamptz,
  timezone text not null default 'Africa/Nairobi',
  capacity integer not null check (capacity > 0),
  tickets_reserved integer not null default 0 check (tickets_reserved >= 0),
  tickets_sold integer not null default 0 check (tickets_sold >= 0),
  ticket_price_kes bigint not null check (ticket_price_kes >= 0),
  currency char(3) not null default 'KES' check (currency = 'KES'),
  platform_fee_percent numeric(5,2) not null default 7.50
    check (platform_fee_percent >= 0 and platform_fee_percent <= 100),
  sales_open_at timestamptz,
  sales_close_at timestamptz,
  status text not null default 'draft'
    check (status in ('draft', 'published', 'paused', 'sold_out', 'completed', 'cancelled')),
  refund_policy text,
  cover_image_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at is null or ends_at > starts_at),
  check (sales_close_at is null or sales_open_at is null or sales_close_at > sales_open_at),
  check (tickets_reserved + tickets_sold <= capacity)
);

create index events_organizer_idx on public.events(organizer_account_id);
create index events_status_start_idx on public.events(status, starts_at);
create index events_public_listing_idx on public.events(starts_at)
  where status = 'published';

create table public.event_staff (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.events(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'attendant'
    check (role in ('event_manager', 'attendant', 'supervisor')),
  status text not null default 'active'
    check (status in ('invited', 'active', 'suspended', 'removed')),
  assigned_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (event_id, user_id)
);

create index event_staff_user_idx on public.event_staff(user_id, status);

-- ---------------------------------------------------------------------------
-- 3. BOOKINGS, PAYMENT ATTEMPTS & TICKETS
-- A booking is the buyer's order. A booking can have multiple payment attempts.
-- Never issue tickets merely because an STK push was initiated.
-- ---------------------------------------------------------------------------

create table public.bookings (
  id uuid primary key default gen_random_uuid(),
  booking_reference text not null unique
    default ('CT-' || upper(substr(encode(gen_random_bytes(8), 'hex'), 1, 12))),
  event_id uuid not null references public.events(id) on delete restrict,
  buyer_name text,
  buyer_phone text not null,
  buyer_email text,
  quantity integer not null check (quantity between 1 and 20),
  unit_price_kes bigint not null check (unit_price_kes >= 0),
  gross_amount_kes bigint not null check (gross_amount_kes >= 0),
  platform_fee_kes bigint not null check (platform_fee_kes >= 0),
  organizer_net_kes bigint not null check (organizer_net_kes >= 0),
  status text not null default 'pending'
    check (status in ('pending', 'payment_pending', 'confirmed', 'expired', 'cancelled', 'failed', 'refunded')),
  expires_at timestamptz not null default (now() + interval '15 minutes'),
  confirmed_at timestamptz,
  cancelled_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (gross_amount_kes = unit_price_kes * quantity),
  check (gross_amount_kes = platform_fee_kes + organizer_net_kes)
);

create index bookings_event_created_idx on public.bookings(event_id, created_at desc);
create index bookings_status_expiry_idx on public.bookings(status, expires_at);
create index bookings_buyer_phone_idx on public.bookings(buyer_phone);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete restrict,
  provider text not null default 'safaricom_daraja'
    check (provider in ('safaricom_daraja')),
  merchant_request_id text,
  checkout_request_id text unique,
  mpesa_receipt_number text unique,
  phone_number text not null,
  amount_kes bigint not null check (amount_kes > 0),
  status text not null default 'initiated'
    check (status in ('initiated', 'pending', 'succeeded', 'failed', 'cancelled', 'reversed')),
  result_code text,
  result_description text,
  raw_callback jsonb,
  initiated_at timestamptz not null default now(),
  completed_at timestamptz,
  created_at timestamptz not null default now()
);

create index payments_booking_idx on public.payments(booking_id, created_at desc);
create index payments_status_idx on public.payments(status, created_at);
create index payments_merchant_request_idx on public.payments(merchant_request_id)
  where merchant_request_id is not null;

create table public.tickets (
  id uuid primary key default gen_random_uuid(),
  ticket_code text not null unique
    default ('TKT-' || upper(substr(encode(gen_random_bytes(10), 'hex'), 1, 16))),
  booking_id uuid not null references public.bookings(id) on delete restrict,
  event_id uuid not null references public.events(id) on delete restrict,
  qr_token_hash text not null unique,
  status text not null default 'valid'
    check (status in ('valid', 'used', 'revoked', 'refunded')),
  issued_at timestamptz not null default now(),
  first_scanned_at timestamptz,
  created_at timestamptz not null default now()
);

create index tickets_booking_idx on public.tickets(booking_id);
create index tickets_event_status_idx on public.tickets(event_id, status);

-- ---------------------------------------------------------------------------
-- 4. GATE SCANS, PAYOUTS & WEBHOOK IDEMPOTENCY
-- ---------------------------------------------------------------------------

create table public.ticket_scans (
  id uuid primary key default gen_random_uuid(),
  ticket_id uuid not null references public.tickets(id) on delete restrict,
  event_id uuid not null references public.events(id) on delete restrict,
  scanned_by uuid references auth.users(id) on delete set null,
  scan_result text not null
    check (scan_result in ('accepted', 'already_used', 'invalid', 'revoked', 'wrong_event', 'refunded')),
  device_reference text,
  scanned_at timestamptz not null default now()
);

create index ticket_scans_event_time_idx on public.ticket_scans(event_id, scanned_at desc);
create index ticket_scans_ticket_idx on public.ticket_scans(ticket_id, scanned_at desc);

create table public.payouts (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bookings(id) on delete restrict,
  organizer_account_id uuid not null references public.organizer_accounts(id) on delete restrict,
  provider text not null default 'safaricom_daraja'
    check (provider in ('safaricom_daraja')),
  conversation_id text,
  originator_conversation_id text,
  transaction_receipt text unique,
  recipient_phone text not null,
  amount_kes bigint not null check (amount_kes > 0),
  status text not null default 'queued'
    check (status in ('queued', 'processing', 'succeeded', 'failed', 'reversed')),
  result_code text,
  result_description text,
  requested_at timestamptz not null default now(),
  completed_at timestamptz,
  created_at timestamptz not null default now()
);

create index payouts_account_status_idx on public.payouts(organizer_account_id, status, created_at desc);
create index payouts_booking_idx on public.payouts(booking_id);

create table public.webhook_events (
  id uuid primary key default gen_random_uuid(),
  provider text not null,
  external_event_id text not null,
  event_type text not null,
  payload jsonb not null,
  processing_status text not null default 'received'
    check (processing_status in ('received', 'processing', 'processed', 'failed', 'ignored')),
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  last_error text,
  unique (provider, external_event_id)
);

create index webhook_events_status_idx on public.webhook_events(processing_status, received_at);

-- ---------------------------------------------------------------------------
-- 5. UPDATED_AT TRIGGER
-- ---------------------------------------------------------------------------

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger organizer_accounts_set_updated_at
before update on public.organizer_accounts
for each row execute function public.set_updated_at();

create trigger events_set_updated_at
before update on public.events
for each row execute function public.set_updated_at();

create trigger bookings_set_updated_at
before update on public.bookings
for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------------
-- 6. RLS HELPER FUNCTIONS
-- SECURITY DEFINER avoids recursive RLS checks on membership lookup tables.
-- Keep search_path fixed and grant execution only as appropriate.
-- ---------------------------------------------------------------------------

create or replace function public.is_active_account_member(
  p_account_id uuid,
  p_roles text[] default null
)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1
    from public.organizer_members m
    where m.organizer_account_id = p_account_id
      and m.user_id = auth.uid()
      and m.membership_status = 'active'
      and (p_roles is null or m.role = any(p_roles))
  );
$$;

create or replace function public.is_active_event_staff(p_event_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
  select exists (
    select 1 from public.event_staff s
    where s.event_id = p_event_id
      and s.user_id = auth.uid()
      and s.status = 'active'
  );
$$;

-- ---------------------------------------------------------------------------
-- 7. ROW LEVEL SECURITY
-- Public visitors can read published events only.
-- Financial mutations, payment callbacks, ticket issuance and payouts belong
-- to trusted server-side code (service role / hardened database functions).
-- ---------------------------------------------------------------------------

alter table public.organizer_accounts enable row level security;
alter table public.organizer_members enable row level security;
alter table public.events enable row level security;
alter table public.event_staff enable row level security;
alter table public.bookings enable row level security;
alter table public.payments enable row level security;
alter table public.tickets enable row level security;
alter table public.ticket_scans enable row level security;
alter table public.payouts enable row level security;
alter table public.webhook_events enable row level security;

create policy "members read their organizer accounts"
on public.organizer_accounts for select to authenticated
using (public.is_active_account_member(id));

create policy "authenticated users create own organizer account"
on public.organizer_accounts for insert to authenticated
with check (created_by = auth.uid());

create policy "owners and admins update organizer account"
on public.organizer_accounts for update to authenticated
using (public.is_active_account_member(id, array['owner', 'admin']))
with check (public.is_active_account_member(id, array['owner', 'admin']));

create policy "members read account memberships"
on public.organizer_members for select to authenticated
using (public.is_active_account_member(organizer_account_id));

create policy "owners and admins manage memberships"
on public.organizer_members for all to authenticated
using (public.is_active_account_member(organizer_account_id, array['owner', 'admin']))
with check (public.is_active_account_member(organizer_account_id, array['owner', 'admin']));

create policy "public read published events"
on public.events for select to anon, authenticated
using (
  status = 'published'
  or public.is_active_account_member(organizer_account_id)
  or public.is_active_event_staff(id)
);

create policy "authorized members create events"
on public.events for insert to authenticated
with check (
  public.is_active_account_member(organizer_account_id, array['owner', 'admin', 'event_manager'])
);

create policy "authorized members update events"
on public.events for update to authenticated
using (
  public.is_active_account_member(organizer_account_id, array['owner', 'admin', 'event_manager'])
)
with check (
  public.is_active_account_member(organizer_account_id, array['owner', 'admin', 'event_manager'])
);

create policy "account members read event staff"
on public.event_staff for select to authenticated
using (
  public.is_active_event_staff(event_id)
  or exists (
    select 1 from public.events e
    where e.id = event_id
      and public.is_active_account_member(e.organizer_account_id)
  )
);

create policy "event managers manage event staff"
on public.event_staff for all to authenticated
using (
  exists (
    select 1 from public.events e
    where e.id = event_id
      and public.is_active_account_member(e.organizer_account_id, array['owner', 'admin', 'event_manager'])
  )
)
with check (
  exists (
    select 1 from public.events e
    where e.id = event_id
      and public.is_active_account_member(e.organizer_account_id, array['owner', 'admin', 'event_manager'])
  )
);

create policy "organizer members read bookings"
on public.bookings for select to authenticated
using (
  exists (
    select 1 from public.events e
    where e.id = event_id
      and public.is_active_account_member(e.organizer_account_id)
  )
);

create policy "organizer finance roles read payments"
on public.payments for select to authenticated
using (
  exists (
    select 1
    from public.bookings b
    join public.events e on e.id = b.event_id
    where b.id = booking_id
      and public.is_active_account_member(e.organizer_account_id, array['owner', 'admin', 'finance'])
  )
);

create policy "event team read tickets"
on public.tickets for select to authenticated
using (
  public.is_active_event_staff(event_id)
  or exists (
    select 1 from public.events e
    where e.id = event_id
      and public.is_active_account_member(e.organizer_account_id)
  )
);

create policy "event team read scans"
on public.ticket_scans for select to authenticated
using (
  public.is_active_event_staff(event_id)
  or exists (
    select 1 from public.events e
    where e.id = event_id
      and public.is_active_account_member(e.organizer_account_id)
  )
);

create policy "finance roles read payouts"
on public.payouts for select to authenticated
using (public.is_active_account_member(organizer_account_id, array['owner', 'admin', 'finance']));

-- No client-facing policies are intentionally created for webhook_events.
-- No client-facing INSERT/UPDATE/DELETE policies are intentionally created for
-- bookings, payments, tickets, ticket_scans or payouts. Use trusted backend
-- endpoints / narrowly scoped RPCs after validating payment and scan callbacks.

-- ---------------------------------------------------------------------------
-- 8. PRIVILEGE BASELINE
-- RLS is not a replacement for SQL privileges. Review grants in each project.
-- ---------------------------------------------------------------------------

revoke all on public.webhook_events from anon, authenticated;
revoke all on public.payments from anon, authenticated;
revoke all on public.payouts from anon, authenticated;

commit;

-- ---------------------------------------------------------------------------
-- PRODUCTION IMPLEMENTATION CHECKLIST (not performed by this DDL)
-- [ ] Implement atomic capacity reservation and expiry/release transaction.
-- [ ] Verify Daraja callback authenticity/expected identifiers and amount.
-- [ ] Make callback handling idempotent using webhook_events unique key.
-- [ ] On successful payment, atomically confirm booking and issue exactly
--     quantity tickets; never trust a client-supplied payment success flag.
-- [ ] Generate high-entropy QR bearer token; store only a cryptographic hash.
-- [ ] Scan through a transaction/row lock so the same ticket cannot enter twice.
-- [ ] Calculate fee and payout server-side; reconcile B2C result callbacks.
-- [ ] Add retention/redaction policy for raw callbacks and buyer PII.
-- [ ] Test every RLS policy using anon, organizer roles, attendants and finance.
-- [ ] Add database tests for overbooking, duplicate callbacks and duplicate scans.
