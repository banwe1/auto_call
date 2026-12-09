# auto_call_contract

Shared contract for the auto_call phone app and PC Hub.

## Contents

- `CustomerContact`: UID-anchored contact snapshot.
- `CustomerSyncEngine`: pure merge by `updatedAt -> version -> PC Hub wins`.
- `SyncProtocol`: shared HTTP/WebSocket/mDNS path and port constants.
- `ContactUid`: UID generator.

## Verify

```powershell
cd packages/auto_call_contract
dart pub get
dart run bin/verify_contract.dart
```

Expected output: `CONTRACT OK`.