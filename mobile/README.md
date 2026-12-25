# SEAS School — Flutter client

## Platforms
Android and Windows. The repository keeps the Dart application source; CI generates the standard platform runner scaffolding using the pinned app identity.

- Dart package: `seas_mobile`
- Android applicationId: `edu.seas.seas_mobile`
- Release version baseline: `1.0.0+1`

## Setup
```bash
flutter create --platforms=android,windows --project-name seas_mobile --org edu.seas .
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

Cloud login can be configured with compile-time values:
```bash
flutter run --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_ANON_KEY
```

Never pass a service-role key to the app. The self-hosted API adapter, offline credential policy, and complete module repositories are not yet implemented in this foundation.

## Local data
Drift stores its SQLite database under the operating system application-support directory, outside the installation directory. The initial schema includes institution/student cache tables and a durable Outbox table. The UI must not claim an event is synced until a server acknowledgment is stored.

## Code generation
```bash
dart run build_runner build --delete-conflicting-outputs
```
