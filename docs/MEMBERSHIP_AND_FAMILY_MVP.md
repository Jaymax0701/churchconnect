# ChurchConnect — Membership and Family MVP Requirements

Status: product requirements baseline for review. This document does not authorize or contain a database migration.

## 1. Product direction

ChurchConnect is a Bahasa Melayu-first church management platform.

Primary member-facing language: Bahasa Melayu (locale `ms`).
Future additional language: English (`en`).

All member-facing screens, navigation, forms, notifications, validation messages, empty states, and help text should default to Bahasa Melayu. Internal identifiers, database names, API names, and source-code identifiers remain in English.

Product positioning:

**ChurchConnect — Sistem Pengurusan Gereja Bersepadu**

*Satu Gereja. Satu Keluarga. Satu Generasi.*

## 2. Purpose

The first release establishes trusted church membership and household records. These records become the foundation for ministry participation, church programmes, pastoral care, official administration, marriage records, bereavement support, and generational history.

The poster's twelve membership purposes are mapped as follows:

| No. | Purpose | ChurchConnect capability | Initial MVP |
|---:|---|---|---|
| 1 | Identiti | Member identity and profile | Yes |
| 2 | Hubungan | Household and family relationships | Yes |
| 3 | Penjagaan Rohani | Pastoral care and follow-up | Later |
| 4 | Pelayanan | Ministry membership and service assignments | Later |
| 5 | Program-program Gereja | Programme registration and attendance | Later |
| 6 | Rekod Rasmi | Membership status and official records | Basic foundation |
| 7 | Keluarga Dalam Iman | Household records and family links | Yes |
| 8 | Peranan Dalam Gereja | Church and ministry roles | Basic foundation |
| 9 | Urusan Gereja | Administrative requests and official letters | Later |
| 10 | Generasi Akan Datang | Managed children and durable person records | Yes |
| 11 | Perkahwinan | Marriage records and verification | Later |
| 12 | Kematian & Pengkebumian | Deceased-member records and bereavement administration | Later |

## 3. Core domain rules

1. A person, login account, household, and congregation membership are separate concepts and records.
2. `people` is the durable identity record for every individual, including people without login accounts.
3. `profiles` represents an authenticated account and links to one `people` record.
4. `families` represents a household; `family_members` links people to a household.
5. `congregation_memberships` represents church membership independently from household membership and Auth approval.
6. Do not create placeholder Auth users or shared passwords for children.
7. Family Leader status is a household role; it does not automatically establish legal guardian authority.
8. Account approval, church membership approval, household membership, and minor safeguarding review are separate processes.
9. A person must not receive duplicate person records when an existing managed person later links an Auth account.
10. Sensitive information, especially date of birth, consent, safeguarding and pastoral information, must only be exposed to appropriately authorised users.

## 4. Initial member-facing navigation (Bahasa Melayu)

- Laman Utama
- Portal Ahli
- Profil Saya
- Keluarga Saya
- Keahlian Gereja
- Pelayanan Saya (future module)
- Program Gereja (future module)
- Tetapan Akaun
- Log Keluar

Administrative navigation:

- Papan Pemuka
- Pengurusan Ahli
- Pengesahan Pendaftaran
- Pengurusan Keluarga
- Pengurusan Peranan dan Akses
- Pengurusan Pelayanan
- Rekod dan Laporan

## 5. Registration journey

### 5.1 Account registration

Suggested labels and fields:

- Nama penuh
- Tarikh lahir
- Alamat e-mel
- Kata laluan
- Sahkan kata laluan
- Bahasa notis privasi
- Pengakuan dan persetujuan notis privasi

The registration workflow must preserve the existing age and safeguarding rules. Children under 12 are registered as managed family members by an authorised Family Leader and must not create individual login accounts.

### 5.2 Person and family registration

1. An eligible person creates their own account.
2. The person record is created or linked without duplication.
3. The person creates a household or requests to join an existing household.
4. A household has one active primary Family Leader in the initial release.
5. The Family Leader can add managed children under 12 without creating Auth users.
6. Eligible people with their own accounts join through an invitation or join request and must accept/confirm the household link.
7. Household relationships are recorded relative to the Family Leader; reciprocal relationships must not be inferred automatically.
8. Family Leader appointment or transfer must follow the approved acceptance and audit workflow.

### 5.3 Church membership review

Church membership must be recorded separately from account creation and family membership.

The church's authorised administrator reviews the application and supporting information, then records the church membership decision and status. Do not infer congregation membership merely because a person has an Auth account or belongs to a household.

### 5.4 Completion and notifications

The member should receive clear Bahasa Melayu status messages, for example:

- Pendaftaran berjaya dihantar.
- Akaun anda sedang menunggu pengesahan e-mel.
- Akaun anda sedang menunggu kelulusan pentadbir gereja.
- Permohonan menyertai keluarga telah dihantar.
- Keahlian gereja anda telah disahkan.

Messages must accurately describe the workflow stage; account approval must not be described as church membership approval.

## 6. Initial MVP boundaries

Included:
- Person profile foundation.
- Auth account-to-person linking.
- Household creation and membership.
- Managed children without login accounts.
- Household invitations and acceptance.
- Household leader and member views.
- Church membership status foundation.
- Privacy notice acknowledgement and consent record linkage.
- Role-based access and RLS enforcement.

Not included in the first MVP:
- Pastoral counselling notes or sensitive pastoral case management.
- Prayer request workflows.
- Event ticketing or attendance management.
- Ministry rostering and volunteer scheduling.
- Marriage registration.
- Death and funeral administration.
- Automated generational relationship inference.

## 7. Acceptance criteria

1. The default member-facing experience is Bahasa Melayu.
2. A person can have a durable person record without an Auth account.
3. An eligible person can create an Auth account and link it to exactly one person record.
4. A child under 12 can be registered as a managed person without an Auth account.
5. A family can have one active primary Family Leader in the initial release.
6. Family Leader appointment and transfer follow the approved acceptance process and are auditable.
7. A Family Leader cannot access another person's password or private authentication factors.
8. Family Leader status does not substitute for legal guardian consent or minor safeguarding review.
9. Account approval, household membership, church membership, and minor review remain distinct statuses.
10. RLS protects private personal information and limits household access to authorised views.
11. UI hiding is never treated as a security control; privileged writes are enforced server-side/database-side.
12. All core registration, family and approval journeys have positive, negative and permission-boundary tests.

## 8. Existing implementation and known gaps

Based on the current repository and owner-supplied live schema inventory:

- Existing tables include `people`, `profiles`, `families`, `family_members`, `privacy_consent_records`, `ministries`, `modules`, `permissions`, `roles`, `role_permissions`, and `user_roles`.
- The current frontend includes sign-up, a member portal, family management, family invitation acceptance, account settings, and Superadmin account management routes.
- The existing sign-up and portal pages contain English member-facing text; the Bahasa Melayu-first requirement has not yet been implemented consistently.
- The family management UI uses English relationship labels generated from database identifiers; these need explicit Bahasa Melayu labels rather than raw title-casing.
- The live `profiles` table has a required, unique `person_id` relationship to `people`.
- The current family schema and family architecture decisions must be treated as authoritative inputs; do not replay historical migrations blindly.
- The existing `docs/ROADMAP.md` does not reflect the full current implementation and should be reconciled after this requirements baseline is accepted.

## 9. Outstanding verification items

Before preparing or applying any database changes:

1. Capture the exact `families` table columns, constraints, indexes, triggers and RLS policies.
2. Capture `is_active_family_member(uuid)` and any other functions used by family policies.
3. Reconcile the live schema with review-only SQL files and the approved family architecture.
4. Complete the disposable PostgreSQL 17 test baseline and validate scripts locally.
5. Review the current frontend language handling and design a centralized translation strategy.

No Supabase SQL, deployment, merge, or production setting change is authorised by this document.
