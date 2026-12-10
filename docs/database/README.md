# ChatTicket Events database

This directory contains the initial relational database design for ChatTicket Events, targeting PostgreSQL on Supabase.

## Files

| File | Purpose |
|---|---|
| [schema.sql](./schema.sql) | Initial DDL: tables, constraints, indexes, helper functions and row-level security policies. |
| [er-diagram.md](./er-diagram.md) | Visual entity relationship diagram and explanation of the relationships. |
| [002_initial_owner_membership.sql](./002_initial_owner_membership.sql) | Follow-up migration: automatically grants the account creator the initial owner membership. |

## Domain model at a glance

```text
Supabase Auth user
   |
   +-- Organizer account (individual OR organization)
   |       |
   |       +-- Organizer members (owner/admin/event manager/finance/viewer)
   |       |
   |       +-- Events
   |              |
   |              +-- Event staff (event manager/attendant/supervisor)
   |              +-- Bookings
   |                     +-- Payment attempts (M-Pesa STK Push)
   |                     +-- Tickets (QR credential)
   |                            +-- Ticket scan history
   |                     +-- Payout attempts (M-Pesa B2C)
   |
   +-- Staff identities are also Supabase Auth users
```

## Key decisions

- **Individual and institutional organizers:** one `organizer_accounts` model supports a solo promoter and a university/church/team with several members.
- **Membership-based authorization:** account roles live in `organizer_members`; event-specific access lives in `event_staff`.
- **KES whole-shilling amounts:** monetary columns use `BIGINT` and the event currency is constrained to KES. Calculations must use integer arithmetic. If fractional shillings become a requirement, adopt a deliberate minor-unit strategy rather than floating point.
- **Bookings are not payments:** one booking can have multiple payment attempts, preserving failed and retried STK requests.
- **Tickets are separate records:** quantity N means N ticket credentials, each independently scanned.
- **Payouts are auditable attempts:** failed/retried transfers are retained instead of overwriting history.
- **Idempotent webhooks:** the provider plus external event ID is unique.
- **RLS by default:** organizer and event access is scoped; sensitive financial mutations are backend-only in this initial design.

## Apply migrations

Apply the SQL files in numeric order in a development Supabase project first:

1. `schema.sql`
2. `002_initial_owner_membership.sql`

The initial schema expects Supabase's `auth.users`, `auth.uid()` and the `pgcrypto` extension. Use the Supabase SQL editor or the Supabase CLI migration workflow. Do not run production migrations without reviewing the SQL and testing the policies.

## Critical application workflows still to implement

The schema creates the durable data model; it does **not** implement the application workflows by itself.

1. **Organizer onboarding:** create an auth user, create an organizer account, and let the database migration grant the creator the owner role.
2. **Event creation:** authorize account roles and validate event dates, price, capacity and slug.
3. **Capacity reservation:** reserve capacity atomically before initiating payment; expire/release abandoned reservations.
4. **M-Pesa STK:** persist the payment attempt before sending the request; persist provider identifiers; validate callback amount, phone, merchant/checkout IDs and result code.
5. **Ticket issuance:** after verified successful payment, confirm the booking and create exactly `quantity` tickets in one transaction. Make callback retries harmless.
6. **QR verification:** generate a cryptographically random token, store its hash, and scan under a transaction/row lock to prevent duplicate entry.
7. **M-Pesa B2C:** calculate the platform fee and organizer net on the trusted server; record every payout attempt and reconcile asynchronous results.
8. **Privacy and retention:** define access, retention and redaction rules for buyer phone numbers, email addresses and raw provider callback payloads.

## Before production

- Test every RLS policy using anonymous users, organizer owners, admins, event managers, finance users, attendants and unrelated authenticated users.
- Test race conditions: last-ticket concurrency, duplicate payment callbacks, payment timeout/retry, duplicate QR scans and duplicate payout callbacks.
- Review whether event capacity counts confirmed tickets only or both reserved and sold tickets; this design tracks both.
- Decide the operational rules for refunds, partial refunds, cancellations, charge reversals, payout timing and reconciliation.
- Add database-level workflow functions or carefully scoped backend transactions for booking confirmation, ticket issuance, scan acceptance and payout state transitions.
- Do not expose the Supabase service-role key in a browser or mobile application.
- Have the migration and payment/security design reviewed before handling real customer money.

## Status

This is the first documented schema baseline for engineering review. It is not a claim that the payment, QR, refund or payout workflows are production-ready.
