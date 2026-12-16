# auto_call_pc

auto_call 的 Windows 端 PC Hub：与手机端共享联系人/同步契约，并通过局域网同步。

- 依赖 `../../packages/auto_call_contract`（`CustomerContact` / 同步引擎 / 协议常量）。
- `bin/pc_hub_server.dart`：HTTP + WebSocket + Bearer/配对码鉴权服务入口。
- 桌面 UI（`lib/main.dart`）：启动/展示 Hub、配对码、客户增改删、固定模板导入导出。
- 数据持久化：`PcHubStorage` 抽象，运行时用 `FilePcHubStorage` 落盘为 JSON。
- mDNS 广播：`PcHubMdnsBroadcaster`（bonsoir）广播 `_autocall._tcp`，手机端可自动发现。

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
`flutter config --enable-windows-desktop`.

启动后自动：

- 在 `47832`（或可用端口）监听 HTTP/WebSocket；
- 把记录持久化到 `Documents/auto_call/pc_hub_store.json`；
- 通过 mDNS 广播 `_autocall._tcp`，供手机端发现；
- 固定模板导入/导出的默认路径为 `Documents/auto_call/客户固定模板.xlsx`。

> mDNS 广播依赖 `bonsoir`（含 `bonsoir_windows`）。首次广播时 Windows 防火墙可能弹窗，
> 需允许专用/公用网络访问；若被拦截，状态卡会显示「mDNS 错误」，但 HTTP/WebSocket 服务不受影响。

## Package via CI (Windows)

产物通过 GitHub Actions 构建，不在本机打包（本机 Flutter 版本可能与 CI 不一致）。

1. Actions 页面选 `Build Windows (PC Hub)` → `Run workflow`；
2. 选分支：`master` 构建并发布 Release（tag `pc-v<version>`），其它分支只上传 artifact；
3. 下载 artifact `AutoCall-PC-v<version>-b<run>`（内含 `外呼助手电脑端-v<version>.zip`），解压后运行 `auto_call_pc.exe`。

工作流固定 Flutter `3.50.1`（满足 `apps/pc/pubspec.lock` 的 `dart >=3.14.0 / flutter >=3.47.0`），
产物目录为 `build/windows/x64/runner/Release`。首次运行需放行防火墙（HTTP/WS + mDNS）。
