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
dart test
dart run bin/verify_contract.dart
```

`dart test` 覆盖序列化、合并判定、协议常量与 UID 生成；`bin/verify_contract.dart` 为最小自检，
离线环境下也能运行，预期输出 `CONTRACT OK`。