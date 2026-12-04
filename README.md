# 🎟️ ChatTicket Events

> **🚧 Status:** System Architecture & Active Development (MVP Phase)  
> **Venture:** [Fixera Platforms](https://eugineweks.vercel.app)

**ChatTicket Events** is a conversational WhatsApp-first event ticketing platform designed to make event creation and ticket booking effortless for everyone—eliminating app downloads, complex forms, and technical friction.

---

## 💡 The Problem & Solution
Traditional ticketing platforms require users to navigate multi-page websites, create accounts, and download PDFs—creating friction for everyday attendees and campus/community organizers.

**ChatTicket brings the entire lifecycle inside WhatsApp:**
1. **Instant Event Creation:** Organizers message the ChatTicket bot via a `wa.me` link, enter event details (name, venue, date, capacity, price), and immediately receive a shareable booking link.
2. **One-Tap Booking & M-Pesa STK Push:** Attendees click the link in WhatsApp groups, confirm their ticket, and receive an M-Pesa USSD PIN prompt directly on their phone.
3. **Cryptographic QR Delivery:** Upon payment confirmation, a tamper-proof QR code ticket is generated and delivered straight to the buyer's WhatsApp chat.
4. **Instant Organizer Payouts:** The platform retains a 5–10% service fee and immediately disburses 90–95% of ticket proceeds to the organizer via M-Pesa B2C to fund event preparations.

---

## 🏗️ System Architecture & Tech Stack

* **Conversational Interface:** Meta WhatsApp Business Cloud API (Webhooks & Interactive Messages)
* **Backend API:** Node.js, Express, TypeScript
* **QR Microservice:** Python (FastAPI, `qrcode`, Pillow)
* **Database:** PostgreSQL hosted on Supabase
* **Payments:** Safaricom M-Pesa Daraja API (STK Push & B2C Disbursements)
* **Frontend & Admin Dashboard:** React, TypeScript, Tailwind CSS

---

## 🗄️ Core Database Entities (Supabase / PostgreSQL)
* `organizers` — Organizer profiles, verification status, and M-Pesa payout numbers
* `events` — Event metadata, capacity tracking, dynamic `wa.me` slugs, and fee tiers
* `bookings` — M-Pesa STK transaction logs, gross revenue, platform cut, and net payout
* `tickets` — Unique signed `qr_token` records and gate check-in timestamps (`is_used`)
* `payouts` — Instant B2C disbursement audit trail

---

## 🗺️ Development Roadmap
Track live engineering progress in the **[Issues](../../issues)** tab and our **GitHub Project Board**:
- [ ] **Phase 1:** Supabase PostgreSQL Schema & ER Diagram (`#1`)
- [ ] **Phase 2:** Express + TypeScript Server & WhatsApp Cloud API Webhook (`#2`)
- [ ] **Phase 3:** Organizer Create-Event Flow & `wa.me` Link Generator (`#3`)
- [ ] **Phase 4:** M-Pesa Daraja STK Push & Instant B2C Payout Engine (`#4`)
- [ ] **Phase 5:** Python QR Ticket Generator & WhatsApp Media Delivery (`#5`)
- [ ] **Phase 6:** React Marketing Site, Gate QR Scanner & Admin Revenue Dashboard (`#6`)

---

## 👨‍💻 Author
**Eugine Weks** — Full-Stack Developer & Founder of **Fixera Platforms**  
* Portfolio: [eugineweks.vercel.app](https://eugineweks.vercel.app)  
* LinkedIn: [https://www.linkedin.com/in/eugine-weks-b22652384](https://www.linkedin.com/in/eugine-weks-b22652384)
* 
