# Interview checks

## Edge-case probes (ask once the happy path is clear)
Empty state, duplicate or repeated action, concurrent action, offline or slow network, permission boundary, abuse or farming, partial failure, data deletion, expiry and time zones, minors and privacy, migration of existing data.

## "Fully functional" checks (answered or explicitly cut before closing)
- Entry and exit points (where users arrive from, where they go next).
- Persistence and ownership (who can see, edit, delete; what happens on account deletion).
- Failure UX (what the user sees when it breaks) and recovery.
- Admin or operator needs (visibility, support, moderation).
- Analytics or success measurement.
- Existing data and users (backfill, grandfathering, or explicit "start fresh").
- Money, auth, permissions, personal data: flag as high-stakes.
