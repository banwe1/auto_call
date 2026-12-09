# auto_call_pc

PC Hub skeleton for auto_call.

- Depends on `../../packages/auto_call_contract`.
- Flutter screen verifies the shared contract and merge engine.
- `bin/pc_hub_server.dart` provides HTTP/WebSocket/token server skeleton.

## Run the hub server

```powershell
flutter pub get
dart run bin/pc_hub_server.dart
```

Optional environment variables:

```powershell
$env:AUTO_CALL_PC_PORT = '47832'
$env:AUTO_CALL_PC_TOKEN = 'fixed-dev-token'
$env:AUTO_CALL_PC_PAIRING_CODE = '1234'
dart run bin/pc_hub_server.dart
```

> The token is printed only for local development. Do not commit real tokens.

## Endpoints

- `GET /api/health` public
- `POST /api/pair` `{ "pairingCode": "..." }` -> `{ token }`
- `GET /api/sync/changes?since=...` Bearer token
- `POST /api/sync/push` Bearer token, body `{ "records": [...] }`
- `WS /api/sync/ws?token=...`

## Export the fixed template

```powershell
dart run bin/pc_xlsx_export_demo.dart
```

This writes `build/pc_fixed_template_demo.xlsx`. The writer generates OOXML
parts directly, so frozen rows, hidden P–AF columns, C/D formulas and the
overdue conditional format are preserved. `PcXlsxFixedTemplate.parse` reads the
same file back; hidden P–T columns carry UID/version/updatedAt/deletedAt/createdAt
so a write → read round-trip keeps the sync anchor.

## Run the desktop UI

```powershell
flutter run -d windows
```

Windows desktop requires Visual Studio C++ desktop workload and
`flutter config --enable-windows-desktop`. mDNS advertising is not implemented yet.
