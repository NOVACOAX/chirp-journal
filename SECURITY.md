# Security

Chirp Journal holds people's private writing, so we take security reports
seriously.

## Reporting a problem

Please report it privately, not in a public issue: on GitHub, open the
**Security** tab of this repository and choose **Report a vulnerability**.
For problems in the self-hosted server, use the same tab in
[chirp-journal-server](https://github.com/NOVACOAX/chirp-journal-server).

Include what you found, how to reproduce it, and what someone could do with
it. We'll reply within a week, keep you updated, and credit you when the fix
ships unless you'd rather not be named.

## What's in scope

- The app and the server in these repositories.
- The end-to-end encryption used for server sync
  (`lib/services/sync/journal_crypto.dart`, described in the server's
  README under "How encryption works").
- Firebase security rules (`firestore.rules`, `storage.rules`).

Out of scope: issues in Firebase, Google Drive or other services themselves,
and attacks that need an unlocked phone that's already in someone else's
hands.

## Supported versions

Fixes go into the latest release. Please update before reporting.
