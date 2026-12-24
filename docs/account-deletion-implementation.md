# HourX Home account deletion

Implemented on 2026-11-19 for the consumer app. Android and iOS share this Flutter implementation; supplier ADMIN/staff identities use a separate lifecycle and are outside this change.

## User flow

The Account page has a direct **Delete account** entry. The user can review deletion scope, required transaction retention and the agreed service commitment: complete within **7 business days**, notifying the user of a reason and expected date if an extension is needed. The flow verifies the current password and confirms the user's intent before posting an authenticated request. Passwords are not persisted or added to URLs.

`requested` and `processing` mean the durable request has been received, not that the account has already been erased. The user stays signed in to check its status. Requests have no cancellation endpoint. Unknown or failed responses never count as completed deletion; uncertain submission outcomes are reconciled by reading status rather than automatically reposting.

The website offers the same authenticated self-service flow at `/data-deletion`, including a shared H5 route and login return. The platform queue is `/admin/account-deletions`, restricted to database-assigned platform SUPER_ADMIN users. Operators perform actual data erasure, review necessary retention and notify the customer. Completion recording requires explicit evidence and absence checks against primary personal-data tables; the button does not perform external data cleanup.

## Repositories and contract

- Flutter: `/Users/join/jwu/hourx-app/lib/features/account/account_deletion.dart` and `account_deletion_page.dart`.
- Website/H5 and queue: `/Users/join/jwu/OasiAart-interiors-LLC/src/modules/client/components/AccountDeletionFlow.vue` and `src/modules/admin/pages/account-deletions/index.vue`.
- Backend: `/Users/join/jwu/oasis-interiors-llc`, `ClientAccountDeletionApplication`, `ClientAccountDeletionCompletion` and their controllers.
- Customer API: GET and POST `/client/user/account-deletion`; POST body contains only the raw password and literal `confirmation: "DELETE"`. The server obtains the customer ID from the current authenticated CLIENT context.
- Public state: `none`, `requested`, `processing`, `completed`; a submitted request includes its reference/time and completion carries its completion time. `completionWithinBusinessDays` is 7.
- Platform APIs: list/detail, `/{requestId}/start`, `/{requestId}/complete` beneath `/api/platform/account-deletions`.

The backend stores requests and password-failure limits in dedicated tables. Both API JWT filters check that a CLIENT account still exists, without an account-existence cache, so removing an account invalidates signed tokens on all devices. The old arbitrary-user DELETE endpoint is retired. Legacy customer administration requires a database SUPER_ADMIN check and returns safe DTOs.

## Rollout status

The user reports that the backend and website/H5 were deployed on 2026-11-19. V101/V102/V103 were subsequently executed against the authorised production `oai` MySQL 5.7.43 database over TLS and verified: two tables, four explicit timestamp defaults with no auto-update, one active queue menu and grants for all three SUPER_ADMIN holders, with zero non-super-admin grants. No customer account was deleted.

Consumer Android 1.0.4 (5) is published to the original Google Play internal test track. Consumer iOS 1.0.4 (5) has completed upload and Apple processing, is assigned to HourX Team Beta (11 testers, 3 builds), and is waiting for Beta Review with automatic tester notification enabled. Existing testers are unchanged. This is test distribution, not a public store release. Existing published release artifacts are preserved. The online API check passed against the production origin with verified HTTPS: health, review-account login and authenticated deletion-status GET all returned 200, with completionWithinBusinessDays=7. No deletion request was submitted. Earlier individual connection attempts were intermittent. Backend migrations are explicit, not automatically run at startup.

The rollout order is V101/V102/V103 schema/menu and timestamp definitions, llc-min and llc-web, website/H5/admin, isolated end-to-end validation and then new Android/iOS builds. Actual deletion remains a supervised operations process with a monitored queue and confirmed retention decisions. The complete data inventory and fulfilment/notification procedure are in `/Users/join/jwu/oasis-interiors-llc/docs/account-deletion-runbook.md`.

## Validation

- Flutter full suite: **426 passed**; `flutter analyze --no-pub`: no issues.
- Backend focused request, persistence, completion, authorization and token tests: **36 passed**, including actual migration SQL against isolated H2 MySQL-mode fixtures.
- Consumer website and platform queue offline behavior/API tests: **27 passed**.
- Website production build and isolated Web/Admin feature type checks passed. The isolated check is not a claim that the repository's pre-existing top-level TypeScript configuration has been repaired.
- No production database, Stripe/OSS service or real deletion endpoint was used for these checks. A deployed disposable-account test remains a rollout gate.

Validation and source hashes are recorded in `output/account-deletion-validation.json`.
