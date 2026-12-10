# ChatTicket Events — Entity Relationship Diagram

This diagram is the visual map for `schema.sql`. It uses Mermaid ER notation and renders in GitHub Markdown.

## Core relationship map

```mermaid
erDiagram
    AUTH_USERS ||--o{ ORGANIZER_ACCOUNTS : creates
    AUTH_USERS ||--o{ ORGANIZER_MEMBERS : belongs_to
    ORGANIZER_ACCOUNTS ||--o{ ORGANIZER_MEMBERS : has_members
    ORGANIZER_ACCOUNTS ||--o{ EVENTS : owns
    EVENTS ||--o{ EVENT_STAFF : assigns
    AUTH_USERS ||--o{ EVENT_STAFF : works_as

    EVENTS ||--o{ BOOKINGS : receives
    BOOKINGS ||--o{ PAYMENTS : payment_attempts
    BOOKINGS ||--o{ TICKETS : issues
    EVENTS ||--o{ TICKETS : contains

    TICKETS ||--o{ TICKET_SCANS : scan_history
    AUTH_USERS ||--o{ TICKET_SCANS : performs

    BOOKINGS ||--o{ PAYOUTS : settles
    ORGANIZER_ACCOUNTS ||--o{ PAYOUTS : receives

    WEBHOOK_EVENTS }o..o| PAYMENTS : may_update
    WEBHOOK_EVENTS }o..o| PAYOUTS : may_update

    AUTH_USERS {
      uuid id PK
    }
    ORGANIZER_ACCOUNTS {
      uuid id PK
      text account_type
      text display_name
      text verification_status
      uuid created_by FK
    }
    ORGANIZER_MEMBERS {
      uuid id PK
      uuid organizer_account_id FK
      uuid user_id FK
      text role
      text membership_status
    }
    EVENTS {
      uuid id PK
      uuid organizer_account_id FK
      text slug UK
      text title
      timestamptz starts_at
      int capacity
      int tickets_reserved
      int tickets_sold
      bigint ticket_price_kes
      text status
    }
    EVENT_STAFF {
      uuid id PK
      uuid event_id FK
      uuid user_id FK
      text role
      text status
    }
    BOOKINGS {
      uuid id PK
      uuid event_id FK
      text booking_reference UK
      text buyer_phone
      int quantity
      bigint gross_amount_kes
      bigint platform_fee_kes
      bigint organizer_net_kes
      text status
    }
    PAYMENTS {
      uuid id PK
      uuid booking_id FK
      text checkout_request_id UK
      text mpesa_receipt_number UK
      bigint amount_kes
      text status
    }
    TICKETS {
      uuid id PK
      uuid booking_id FK
      uuid event_id FK
      text ticket_code UK
      text qr_token_hash UK
      text status
    }
    TICKET_SCANS {
      uuid id PK
      uuid ticket_id FK
      uuid event_id FK
      uuid scanned_by FK
      text scan_result
      timestamptz scanned_at
    }
    PAYOUTS {
      uuid id PK
      uuid booking_id FK
      uuid organizer_account_id FK
      text transaction_receipt UK
      bigint amount_kes
      text status
    }
    WEBHOOK_EVENTS {
      uuid id PK
      text provider
      text external_event_id
      text event_type
      text processing_status
    }
```

## How to read the model

1. **Identity and access:** Supabase Auth owns the user identity. An organizer account can be an individual or an institution. `organizer_members` allows multiple people to manage one institutional account with distinct roles.
2. **Event operations:** One organizer account owns many events. Event staff are assigned per event, so a gate attendant does not automatically gain access to every event belonging to an organizer.
3. **Checkout:** An event receives bookings. Each booking can have multiple payment attempts because an STK push can fail, time out, or be retried.
4. **Admission:** A confirmed booking produces one ticket row per attendee/admission unit. Each ticket has a QR-token hash and a scan history.
5. **Settlement:** A booking can have payout attempts. Payouts are linked to both the booking and the organizer account for traceability.
6. **Callback reliability:** Webhook events record provider callbacks and enforce a unique provider/event identifier so duplicate deliveries can be detected.

## Important design notes

- The diagram shows structural relationships, not every business rule or policy.
- The current schema intentionally keeps payment, ticket issuance, scan mutations and payout mutations behind trusted server-side operations.
- `auth.users` is managed by Supabase; it is not created by this migration.
- The webhook-to-payment/payout links are logical associations through provider identifiers and callback processing. They are not direct foreign keys in this first version.
- Capacity counters must be changed only inside an atomic database transaction. Do not calculate remaining capacity solely in application memory.
- Use high-entropy QR bearer tokens. Store only a cryptographic hash in `tickets.qr_token_hash`; never put a predictable ticket ID in a QR code and treat it as authorization.
