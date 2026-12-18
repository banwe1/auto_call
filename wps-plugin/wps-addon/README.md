# AutoCall WPS 加载项（et，JS 加载项，直连本机 Hub）

本目录是一个 WPS 表格（`et`）JS 加载项：从当前表格提取电话号 → 预览并选择在线手机 → 提交到本机 AutoCall PC Hub 生成拨号任务。**无需 COM/DLL/FFI**，加载项直接以 HTTP 访问 `127.0.0.1:47832`。

## 功能

- 功能区「AutoCall」选项卡：
  - **发送本批任务**：读电话列 → 预览号码（可移除）→ 勾选在线手机 → 设单台上限/次数/总数量 → 确认提交 `POST /api/wps/dial-task`。
  - **拨号控制台**：选择一台在线手机后，每秒刷新显示当前倒计时与「下一通」，可 开始（空闲时选批次）/暂停·继续/停止/重拨/下一个；状态取 `GET /api/wps/status`，控制走 `POST /api/wps/dial-control`。
  - **设置**：Hub 地址、Token、电话列、读取策略、数量次数、发送前确认。

## 目录结构

| 文件 | 作用 |
| --- | --- |
| `index.html` / `main.js` | 入口，按顺序加载 `js/*` |
| `ribbon.xml` | 功能区：「AutoCall」选项卡 +「发送本批任务」「拨号控制台」「设置」按钮 |
| `manifest.xml` | 加载项清单（名称/版本） |
| `package.json` | `name=autocall-wps`、`addonType=et`（供 wpsjs 识别） |
| `js/util.js` | 取当前目录路径 |
| `js/version.js` | 版本号常量（由 `pack-wps.ps1` 从 `package.json` 生成，功能区/设置页显示用） |
| `js/config-store.js` | 配置读写（PluginStorage / localStorage，带默认值与范围钳制） |
| `js/allocator.js` | 容量与数量计算（与 Hub 同口径） |
| `js/phone-extract.js` | 电话列定位 + 可见行提取/清洗/去重（对齐原 C# `PhoneExtractor`） |
| `js/hub-client.js` | `GET /api/wps/devices`、`POST /api/wps/dial-task`、`GET /api/wps/status`、`POST /api/wps/dial-control`（原生 XHR、5 秒超时、Bearer/兼容头） |
| `js/ribbon.js` | `OnAddinLoad` / `OnAction` |
| `ui/preview.html` | 预览与提交页 |
| `ui/settings.html` | 设置页 |
| `ui/control.html` | 拨号控制台（单机状态监控 + 开始/暂停/停止/重拨/下一个） |

## 本地调试加载（个人版，无需管理员）

在本目录执行（首次会自动下载 wpsjs 工具到缓存，不改本工程依赖）：

```powershell
cd "D:\编程\AutoCall-feature-sqlcipher-wps\wps-plugin\wps-addon"
npx wpsjs@2.2.3 debug
```

它会：启动本地静态服务（默认 `http://127.0.0.1:3889`）→ 把发布项写入
`%APPDATA%\kingsoft\wps\jsaddons\publish.xml`（个人版分支，不修改安装目录 `oem.ini`）→
自动拉起 WPS 表格。

随后在 WPS 表格顶部出现「AutoCall」选项卡：

- **发送本批任务**：在表格里准备电话数据（表头含“电话1/2/3”，或在设置里指定列如 `F,H,J`），点按钮 → 弹出预览页：
  - 从当前工作表可见行按顺序提取有效号码（自动清洗、去重、跳过隐藏行）；
  - 勾选在线手机（离线置灰不可选）；
  - 设单台单次上限 / 每台次数 / 本次总数量，实时显示容量与将发送数量；
  - 可移除不发送的号码；点「确认发送」提交到本机 Hub。
- **设置**：配置 Hub 地址、Token、电话列、读取策略、数量次数、发送前确认。

停止调试：在该终端按 `Ctrl+C`。

## 前提与判定

- 需要电脑端 AutoCall（PC Hub）在 `127.0.0.1:47832` 运行，并与手机配对；否则预览页会提示“无在线手机”或“无法连接本机 Hub”。
- 连通性已实测：加载项可直连本机回环地址，无需原生 DLL / FFI / 编译器。
- 个人版 `enable_dev` 属开发调试态；正式常态加载需用 `npx wpsjs@2.2.3 build` 产出可安装的部署页（后续）。
