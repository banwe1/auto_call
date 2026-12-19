# 00 plan — 基线方案（增量 0）

> 规范化整理日期：2026-12-15
> 基线来源：旧 `plan.md` 的 `§1–§31`（2026-12-12 至 2026-12-14）全部有效设计与规划。
> 原 `plan.md` 保持不动，仅作为历史存档；本文件是唯一基线入口，历史内容已按新规则重组，日常阅读不需要再回看旧文件。
> 增量规则：从 `[增量 1]` 起写入 `plans/日期.md`；本文件只保留基线 + 增量索引。

## 0. 基线结论

- 产品：PC 联系人表格 + PC Hub 服务 + 手机端联系人同步 / 拨号任务联动。
- 正式交付端：PC Windows、手机 Android/iOS；Flutter Web 只是脚手架，不作为正式交付与验收端。
- 已完成主线：表格重构、设备身份与配对、联系人双向同步、通话记录事件同步、跟进记录、Excel 导入、数据位置设置、性能 P0、拨号任务快速选号。
- 当前存储路线：PC 使用明文 SQLite；SQLCipher 库级加密尚未落地；手机端使用 Isar，Web 使用 SharedPreferences 兜底。
- 当前安全现状：PC 已有最小密码锁屏（设置 PIN、启动解锁、固定 5 分钟自动锁），但缺少设置页改密码、自动锁定配置、锁定停 Hub/关库、根级锁屏覆盖等完整闭环。
- 当前主要缺口：PC 安全设置完整化、数据库位置迁移真正搬库、SQLCipher、手机端锁屏、Excel V–Z 与全链路清洗、搜索索引与防抖。2026-12-14 的 `[增量 1]`（P0-1）与 `[增量 2]`（P0-2）处理 PC 安全与迁移；2026-12-15 的 `[增量 3]` 记录旧规划审查与补强。

### 0.1 平台与数据规模假设

| 项 | 默认假设 | 状态 |
|---|---|---|
| PC 系统 | Windows 10 及以上 | 已确认（2026-12-15） |
| Android | 保持当前 `minSdk = 24`（Android 7.0） | 已确认 |
| iOS | 暂不做 iOS（当前无 `ios/` 计划） | 已确认（2026-12-15） |
| Web | 仅脚手架，不作为正式交付端 | 保持 |
| PC 联系人规模 | 1 万条，默认每页 20 条 | 已确认（2026-12-15） |
| 手机联系人规模 | 同步后的全量联系人；不设独立自定义目录 | 保持 |

## 1. 组件结构

### 1.1 工程结构

| 层 | 目录 | 职责 |
|---|---|---|
| PC Hub | `apps/pc/lib/` | Flutter Windows 主程序：联系人表格、Hub 服务、设备配对、设置、拨号任务、数据库存储 |
| 共享契约 | `packages/auto_call_contract/lib/` | 纯 Dart 模型与协议：联系人、UID、合并引擎、同步协议、设备身份、配对载荷、拨号任务、批次、通话记录 |
| 手机端 | 根目录 `lib/` | Flutter 手机 App：联系人页面、同步页、拨号、跟进、设置、本地存储 |
| 纯解析层 | `apps/pc/lib/pc_hub/import/` | PC 端纯 Dart 导入解析：日期、号码、CSV、跟进记录、通话记录、导入结果模型 |
| 规划中的共享数据层 | `packages/auto_call_data` | 原设计中的 SQLCipher、Excel codec、统一清洗层；当前未创建，导入能力先落在 PC 本地 |

### 1.2 PC Hub 组件

| 组件/文件 | 职责 |
|---|---|
| `main.dart` | `PcHubApp`、`PcHubHomePage`；标题栏、工具栏、联系人表格、底部页签、拨号弹窗编排、设置页入口、导入导出接线 |
| `pc_hub/pc_hub_server.dart` | HTTP/WebSocket Hub：配对、鉴权、设备会话、联系人/批次/通话记录同步、广播、维护窗口、落盘 |
| `pc_hub/table/contact_table.dart` | 自绘联系人表格：左固定复选框+姓名、右侧滚动列、横向/纵向同步、行高计算、页签/分页 |
| `pc_hub/table/contact_table_row.dart` | 行渲染：单元格、状态徽章、记录单元格、行悬停、行内编辑入口 |
| `pc_hub/table/contact_table_cell.dart` | 可编辑单元格、状态徽章等基础单元格 |
| `pc_hub/table/contact_records_cell.dart` | 跟进记录单元格：逐条展示、悬停删除、就地追加、限高滚动 |
| `pc_hub/table/contact_table_columns.dart` | 列定义：字段、宽度、可编辑、类型、冻结、状态列等 |
| `pc_hub/table/contact_table_controller.dart` | 表格选择、Shift 范围选择、当前页/筛选结果选择等纯逻辑 |
| `pc_hub/dial/dial_selection.dart` | 智能选号：当前页签/搜索/筛选、顺序、号码去重、2N 备用池、预览删除补位 |
| `pc_hub/dial/dial_task_distributor.dart` | 多手机轮询分配、任务拆分 |
| `pc_hub/dial/send_dial_task_dialog.dart` | 发送拨号任务弹窗：智能/手动模式、预览、目标手机、批次名、执行方式 |
| `pc_hub/storage/pc_hub_storage.dart` | 存储抽象：全量 `load/save` + 增量接口 |
| `pc_hub/storage/pc_hub_sqlite_storage.dart` | `autocall.db` 的 SQLite 实现：contacts、contact_records、call_batches、call_logs、meta |
| `pc_hub/storage/pc_hub_config.dart` | `%APPDATA%\auto_call\config.json`，只保存 `{version, dbPath}` |
| `pc_hub/security/pc_pin_store.dart` | PBKDF2-HMAC-SHA256 310k、16 字节 salt、32 字节 key、verifier、失败计数；只存 secure storage |
| `pc_hub/security/pc_security_controller.dart` | 锁状态、设置/解锁、失败冷却、自动锁定计时 |
| `pc_hub/security/pc_lock_gate.dart` / `pc_lock_screen.dart` / `pc_set_pin_page.dart` | 启动锁门、锁屏、首次设置 PIN |
| `pc_hub/device/` | 设备注册表、设备 token、在线设备与授权弹窗 |
| `pc_hub/import/` | PC 导入解析器与编排器 |
| `pc_hub/pc_xlsx_fixed_template.dart` | 固定模板导出；当前仍为主要导出路径 |

### 1.3 手机端组件

| 组件/文件 | 职责 |
|---|---|
| `lib/main.dart` | App 入口、Riverpod `ProviderScope`、启动同步 |
| `lib/models/` | `Customer` 等联系人模型 |
| `lib/stores/NativeStorage.dart` / `StorageService.dart` / `WebStorage.dart` | 本地存储：移动端 Isar；Web 端 SharedPreferences 兜底；保留 CRUD API |
| `lib/services/PcHubAutoSync.dart` | 自动同步编排：联系人只拉不推，通话记录/批次上行 |
| `lib/services/PcHubLiveSync.dart` | WebSocket 长连接、设备 hello、延迟/遥测 |
| `lib/services/PcHubManualSync.dart` | 手动上传/获取汇总 |
| `lib/services/PcHubSyncService.dart` | Push/Pull、ACK、outbox 出队 |
| `lib/services/CallLogSyncService.dart` | 通话记录事件型同步 |
| `lib/services/CustomerXlsxService.dart` | 手机 Excel 导入导出（当前不是主导入端） |
| `lib/services/NumberMeta.dart` | `note` 读写：跟进记录、通话记录、拨号统计 |
| `lib/pages/` | 联系人、同步、拨号、设置、跟进等页面 |

### 1.4 共享契约

- `CustomerContact`：联系人主模型，含 `uid/name/phone/phone2/tag/rating/createdAt/updatedAt/version/note` 等。
- `CustomerSyncEngine`：按 `updatedAt → version → PC 优先` 的合并规则。
- `SyncProtocol`：协议版本、设备身份头、同步消息常量。
- `device_identity.dart`：UUID v4 生成与校验，不读取 MAC/硬件指纹。
- `pairing.dart`：配对载荷编码/解析，用于二维码、粘贴、手输。
- `dial_task.dart`：拨号任务 DTO。
- `CallBatch`、`CallLog`：批次与通话记录 DTO；通话记录采用事件模型，事实字段不互相覆盖。

### 1.5 组件树（PC）

```text
PcHubApp
 └─ PcLockGate（启动锁屏门；当前位于 MaterialApp.home，后续增量改为 builder 根门）
     └─ PcHubHomePage
         ├─ 标题栏 / 工具栏 / 在线设备状态
         ├─ ContactTable
         │   ├─ ContactTableRow / EditableCell / RecordsCell
         │   └─ 状态徽章、行悬停、列设置
         ├─ 底部页签（四向滚动、右键菜单、工作表导航）
         ├─ SendDialTaskDialog / DialSelection / DialTaskDistributor
         └─ PcHubSettingsPage
             ├─ 配对码 / 本机名称 / 局域网 IP
             ├─ 数据存储（路径、迁移、备份）
             └─ 安全设置（当前仅最小密码，待增量 1 完整化）
```

## 2. 状态管理设计

### 2.1 PC 端

| 状态 | 持有对象 | 说明 |
|---|---|---|
| 表格数据快照 | `PcHubServer._store` + `_recordsCache` + `_recordsRevision` | 服务端缓存联系人列表；写入点统一失效 revision |
| 表格界面偏好 | `PcHubUiState`（JSON v7） | 标签、分页、排序、筛选、字体/缩放、列宽/列序/隐藏列、边框、护眼、记录限高、自动锁定、页签顺序、额外页签、拨号上次选择 |
| 行内编辑草稿 | `_inlineDrafts` + `_pendingEdits` + `_flushTimer` | 300ms 防抖后 `upsertMany`，单次广播、单次落盘 |
| 当前页/搜索/筛选 | `PcHubHomePage` 本地派生缓存 | `recordsRevision`、草稿版本、查询、筛选签名共同作为缓存 key |
| 安全状态 | `PcSecurityController`（ChangeNotifier） | `locked/pinConfigured/initialized/failCount/autoLockMinutes`；当前自动锁固定 5 分钟 |
| 存储状态 | `PcHubServer` | 维护窗口、串行落盘、`swapStorage/persistNow` |
| 弹窗/选择状态 | 各 Dialog / 页面 State | 手动选号、预览删除、目标手机、批次名、执行方式 |

### 2.2 手机端

- 使用 Riverpod：`customerListProvider` 负责联系人列表；同步服务使用 `PcHubAutoSync`、`PcHubLiveSync`、`PcHubManualSync` 的 `ValueNotifier`。
- 同步待办：`PcHubOutbox` 保存待推送 UID/记录；ACK 后出队；通话记录与批次独立通道。
- 手机只读联系人：`PcHubSyncService.sync` 的 `pushed` 恒为 0；手机只上报通话事实和批次。
- 业务页面不直接访问存储/网络；通过 `StorageService` 与同步服务。

### 2.3 状态与副作用边界

- UI 只调用 controller/service，不直接打开数据库、不直接做 PBKDF2、不直接读写 secure storage。
- 编辑、追加记录、删除记录都走同一 `_queueContactUpdate`；避免多入口造成落盘顺序错乱。
- 锁定、迁移、备份等长操作必须进入 busy 状态，禁用相关按钮，避免并发。
- 缓存失效必须覆盖所有写入点；新增 `upsert/delete/restore/load` 时要同时检查 revision。

## 3. 持久化方案

### 3.1 PC 数据

| 内容 | 位置/介质 | 说明 |
|---|---|---|
| 数据库 | `Documents\auto_call\autocall.db`（可配置） | SQLite 明文；WAL、`synchronous=NORMAL`、`foreign_keys=ON`、`busy_timeout=5000` |
| 配置 | `%APPDATA%\auto_call\config.json` | 只存 `{version: 1, dbPath}`，不存 token/密码 |
| 旧 JSON 数据 | `pc_hub_store.json` 及 `*.batches.json` / `*.calls.json` | 首次启动迁移到 SQLite；旧文件改名保留，不删除 |
| 设备注册表 | `pc_hub_devices.json` | 设备信任、别名、历史、黑名单；不存 token |
| UI 偏好 | `pc_hub_ui_state.json` | `PcHubUiState`，非敏感 |
| 设备 token | `flutter_secure_storage` | 按设备键 `pc_hub_device_token_v1_<deviceId>` |
| 备份 | 用户选择路径 `AutoCall_Backup_YYYYMMDD.db` | `VACUUM INTO` 一致性快照 + `integrity_check` |

SQLite 表：`contacts`、`contact_records`、`call_batches`、`call_logs`、`meta`。联系人 `note_json` 继续承载跟进记录、通话记录等扩展字段；`search_text` 用于搜索。

### 3.2 手机数据

- 移动端：Isar 数据库；`StorageService` 保留现有 CRUD API。
- Web 端：SharedPreferences JSON 兜底，仅用于脚手架/调试，不作为正式交付。
- 同步元数据：`recordId/uid`、`sourceDeviceId`、`updatedAt`、`version`、`deletedAt`；通话记录独立事件通道。

### 3.3 凭据与身份

- PC 本机 UUID/名称：`pc_hub_devices.json` + secure storage 镜像 `pc_hub_local_device_id_v1`。
- 手机本机 UUID/名称、最近服务器、黑名单：SharedPreferences。
- token：secure storage；比较使用常量时间；不写日志。
- PC PIN：`autocall_pc_pin_salt_v1`、`autocall_pc_pin_verifier_v1`、`autocall_pc_pin_iterations_v1`、`autocall_pc_pin_fail_v1`；只存派生材料，不存明文。

### 3.4 备份、迁移与恢复

- 现状：设置页支持选择数据目录、另存备份；迁移流程设计存在，但当前实现只写配置、不搬旧库，属于 `[增量 2]` P0-2 要修复的缺口。
- 正确迁移原则：先 flush，再快照旧库到临时文件，校验完整性，写配置，切换存储，失败回滚；旧库保留。
- 备份现状：`VACUUM INTO` 单文件 `.db`，包含个人信息，提示用户妥善保管。
- 恢复导入：当前未实现，格式预留版本号。

## 4. 边界与异常

- 空态：无联系人、无标签、无设备、无批次、无记录时显示空态提示，不显示假数据。
- 加载态：启动数据库、导入、导出、迁移、备份、同步均显示 loading 并禁用重复操作。
- 错误态：数据库损坏、配置路径失效、写盘失败、配对失败、设备离线、同步超时、导入坏行，均给出明确中文提示；不显示堆栈/内部路径。
- 配置路径失效：回退默认路径并显示黄色警告，不擅自覆盖配置。
- 数据库损坏：`PRAGMA quick_check/integrity_check` 失败时提示，不自动重建空库。
- 迁移中崩溃：配置未写则继续用旧库；配置已写则启动 resolver 校验目标，失败回退旧库并提示。
- 锁屏失败：flush 失败不得锁定，保持解锁并提示“保存失败，未锁定”，避免丢数据。
- 多设备同步：在线会话不落库；离线重连不伪造成功；黑名单在配对、WebSocket、API 多处拦截。
- 大数据量：分页、快照缓存、记录限高、行高缓存；搜索索引与防抖为后续 P1。
- 平台差异：PC Windows 为主要交付；手机 Isar/Web SharedPreferences 仅作兼容；SQLCipher 在 PC/手机均未启用。

## 5. 风险与取舍

| 决策 | 选择 | 理由 | 退路/风险 |
|---|---|---|---|
| PC 存储 | SQLite 明文（路线 B） | 为 SQLCipher 铺路，同时先解决 JSON 全量写性能 | 明文含个人信息；SQLCipher 需后续单独实现 |
| SQLCipher | 暂不做 | Windows/MSIX hook 需先验证，避免阻塞主链路 | 失败关闭，不降级明文；后续单独立项 |
| 联系人同步 | PC 单写、手机只读 | 消除双端并发写冲突 | 旧版手机若仍推送联系人，靠服务端兼容/后续拒绝 |
| 通话记录 | 事件模型 | 通话是事实，不能用 LWW 覆盖 | 需做跨来源指纹去重，避免合并真实连续通话 |
| 记录编辑 | 行内追加 + 限高滚动 | 减少二级弹窗，保持表格密度 | 行高/输入框高度需纳入计算，防止裁切 |
| Excel | PC 单一导入；导出旧模板 | 降低两端格式漂移风险 | V–Z、统一 codec、全链路清洗仍未做 |
| 安全门 | 当前最小门；增量 1 改为根级 builder | 先可用，再补齐设置与停服务 | 当前设置页可盖住锁屏，需本轮修复 |
| 性能 | 服务端缓存 + 页面派生缓存 + 记录限高 | 先解 P0，搜索索引/防抖后置 | 缓存失效遗漏会显示旧数据，必须统一写入口 |

### 5.1 关键选型备选表

| 选型 | 方案甲 | 方案乙 | 结论 |
|---|---|---|---|
| 锁屏门位置 | `MaterialApp.builder` 根级覆盖：设置页、弹窗、对话框都在锁屏之下 | 继续放在 `home`：改动小，但设置页可盖住锁屏 | 选方案甲；安全边界优先 |
| 自动锁定实现 | `PcSecurityController` 内计时：状态集中，跨页面不丢失 | 页面层 `Timer`：实现简单，但页面重建会丢计时 | 选方案甲 |
| 数据库迁移顺序 | 先快照并校验 → 写配置 → 切换存储 | 先切换存储 → 写配置：失败时可能配置/存储不一致 | 选方案甲 |
| 安全设置入口 | 设置页安全卡片：与现有设置同层级 | 独立顶级页面：入口更显眼，但增加导航复杂度 | 选方案甲 |
| PC 存储加密 | SQLite 明文（当前路线 B） | SQLCipher（P1-1 再评估） | 当前选明文；加密单独立项，避免阻塞 P0 |

## 6. 验收标准

- 基线功能：联系人表格可横向/纵向滚动，姓名冻结，行内编辑、记录追加/删除、页签切换、列设置、筛选、排序、分页均可正常工作。
- 设备与同步：PC/手机 UUID 持久化；扫码/手输/剪贴板/搜索配对可用；信任、黑名单、token、重连、同步 ACK/outbox 行为符合设计。
- 数据安全：PIN 不存明文；失败冷却有效；锁定/退出时 flush→stop→close（本轮增量补齐）；数据库路径与配置不互相污染。
- 数据完整性：导入导出往返、旧 JSON → SQLite 迁移、设备注册表/UI 偏好读写、备份快照完整性检查通过。
- 性能：1 万联系人场景下表格可操作，搜索/翻页无明显卡顿；P0 缓存生效。
- 工程门禁：`flutter analyze` 三个工程 0 issue；`flutter test` 根工程、`apps/pc`、契约测试全绿；`gates.ps1` 全套 PASS（纯文档阶段可用 `-DocsOnly`）。
- 历史验收清单中未回勾的规格项，以当前实现和测试结果为准；不代表未实现。

## 7. 历史规划演进（按旧章节重组）

| 旧章节 | 日期 | 主题 | 重组后的结论 |
|---|---|---|---|
| §1–§12 | 2026-12-12 | 首版基线：表格重构 + PC↔手机 L3–L8 联动 | 两区表格、行内编辑、记录 Popover、批量操作、拨号任务、设备面板、协议契约 |
| §13 | 2026-12-12 前后 | 第二轮 UI/UX 精修 | 无边框、内边距、行高不设上限、悬停提示、表头排序、列宽/列序记忆、状态提示 |
| §14 | 2026-12-12 前后 | 第三轮：横向滚动、字体/缩放、列设置、提醒筛选 | `PcHubUiState` 扩展；横向滚动修复；字体/全局缩放；列设置；逾期筛选 |
| §15 | 2026-12-13 | 第四轮：设备身份、信任/黑名单、Hub 设置、极简配对 | UUID、设备注册表、per-device token、6 位码、二维码、mDNS/UDP、授权弹窗 |
| §16 | 2026-12-13 | 第五轮：核心数据与安全重构 | PIN/SQLCipher 设计、Excel 统一列契约、`parseFollowUpRecord`、唯一清洗入口、双向同步、通话事件模型；多项后置 |
| §17 | 2026-12-14 | §16.4.3 导入口径确认 | 导入只在 PC；不新建 `auto_call_data`；PC `pc_hub/import/` 纯解析器落地 |
| §18 | 2026-12-14 | 跟进记录极简录入 + WPS 式 Sheet 导航 | `RecordsCell` 行内追加；四向滚动、右键菜单、工作表导航、页签拖动 |
| §19 | 2026-12-14 | PC 高频功能追加（设计要求7） | 局域网 IP 分级、配对码刷新、边框开关、护眼模式、最小密码锁屏；SQLCipher 不做 |
| §20 | 2026-12-14 | 跟进记录单元格限高 + 悬停滚轮 | 记录视图模型、限高、悬停滚动、行高截断、设置页行数 |
| §21 | 2026-12-14 | 数据库位置自定义与备份 | 配置只存路径；SQLite 路线 B；迁移/备份设计；当前迁移实现仍是最小版，待增量 1 修复 |
| §22 | 2026-12-14 | 上万条数据性能治理 | 服务端快照缓存、页面派生缓存、记录限高已落地；搜索索引/防抖后置 |
| §23–§27 | 2026-12-14 | 未完成项、缺口修复、图标、滚动条 | `rejected` 回传、墓碑清理、先落盘后 ACK 已修；跟进记录事件化明确不实现 |
| §28–§29 | 2026-12-14 | 构建产物与真机手测 | PC b15 / APK b83 手测清单；自动化测试覆盖主要链路 |
| §30–§31 | 2026-12-14 | 拨号快速选号 + 构建存档 | 智能/手动选号、2N 备用、轮询分发、10/页、启动页签恢复；b16 构建成功 |
| §32 | 2026-12-15 | 差距修复实施计划 | 已拆入 2026-12-14 的 `[增量 1]`/`[增量 2]` 与 2026-12-15 的 `[增量 3]`，见 `plans/2026-12-14.md`、`plans/2026-12-15.md` |

## 8. 当前有效缺口与不做项

| 项 | 状态 | 后续归属 |
|---|---|---|
| PC 安全设置完整化（改密码、自动锁定、立即锁定、根级锁门、停 Hub/关库） | 已完成（2026-12-15） | `[增量 1]` P0-1 |
| 数据库位置迁移真正搬库、回滚、启动 resolver | 已取消（2026-12-15） | `[增量 2]` P0-2 |
| PC SQLCipher 库级加密 | 方案已定，未做 | P1-1 |
| 手机端 PIN / 生物识别 | 方案已定，未做 | P1-2 |
| Excel V–Z、统一 codec、全链路 `ContactNormalizer` | 方案已定，未做 | P1-3 |
| 搜索索引与输入防抖、行高缓存 | 方案已定，未做 | P2 |
| 备份恢复导入 | 未做 | 后续按需 |
| 迁移后清理旧位置按钮 | 已取消（随 P0-2） | 可选 |
| 迁移窗口 `503 maintenance` 拒写 | 已取消（随 P0-2） | 可选 |
| 跟进记录逐条事件化 | 明确不实现 | 架构决定：联系人只由 PC 单写，随 `note` LWW 足够 |
| 手机端自定义数据目录 | 后续以导出/分享替代 | 非本轮 |

## 9. 关键设计细节（基线保留）

### 9.1 表格与交互

- 两区布局：左侧固定「复选框 + 姓名」，右侧其余列横向滚动；表头高 44；去除 AppBar 标题，工具按钮左置。
- 行内编辑：单击进入、自动聚焦全选；`Enter`/失焦提交，`Esc` 取消；可编辑列为 `name/phone/phone2/phone3/type/remark/extra1..3/contactAt/intervalDays`；`nextAt/reminder/updatedAt` 只读；跟进记录用 `RecordsCell` 就地追加/删除。
- 行高：动态计算；跟进记录列默认最多 10 行，可设置 5/10/15/20/30 行，超出后在单元格内滚动查看。
- 排序与筛选：仅点击表头排序；搜索覆盖姓名、电话、备注与跟进记录；提醒筛选支持全部/逾期/今天/明天。
- 分页：`0/10/20/50/100`，默认 20；`0` 表示全部。
- 列设置：列宽、列序、隐藏列均持久化到 `PcHubUiState`；当前页签、页签顺序、额外页签也持久化。
- 视觉：默认无竖线、表头 `#F5F7FA` 加粗、斑马纹、整行悬停；可开网格边框；可开护眼底色（仅数据区）。
- 字体/缩放：数据字体家族、字号、全局界面缩放均持久化。
- 页签：底部下划线高亮，支持四向滚动、右键重命名/删除/定位、工作表导航浮层、页签拖动排序。

### 9.2 设备身份与配对

- 设备身份：PC/手机首次启动生成 UUID v4，不使用 MAC 或硬件指纹；PC 本机 UUID 双写 `pc_hub_devices.json` 与 secure storage。
- 设备记录：`deviceId/alias/lastIp/lastConnectedAt/isTrusted/isBlacklisted`；历史最多 500 条，黑名单永久保留直到解除。
- 设备令牌：每设备独立 token，仅存 `flutter_secure_storage`；比较使用常量时间；注册表 JSON 不出现 token。
- 配对方式：6 位数字码、二维码 `autocall://pair`、手动 IP/端口、局域网 mDNS + UDP 广播兜底。
- 首次连接：未信任设备弹全局授权弹窗；同意后发 token；拒绝后连接失败且不反复弹。
- 鉴权与拦截：所有 API/WebSocket 带 `X-Device-Id` 与 token；黑名单在配对、WebSocket、API 多处拦截；WS 设备不匹配按 4003 关闭。

### 9.3 同步协议

- HTTP：`/api/pair`、`/api/sync/push`、`/api/sync/changes`、`/api/sync/calls/push`、`/api/sync/calls/changes`、`/api/sync/batches/push`、`/api/sync/batches/changes`。
- WebSocket：`hello`、`hello_ack`、`dial_task`、`dial_control`、`batch_query`、`sync_request`、`sync_request_ack`、`latency_ping/pong`、`device_telemetry`。
- 联系人：PC 是唯一写者，手机只读拉取；`CustomerSyncEngine` 按 `updatedAt → version → PC 优先` 合并。
- 通话记录：事件型通道，并集去重；同一 `recordId` 幂等；跨来源按号码 + 拨号时刻 ≤60 秒 + 来源不同做指纹去重；事实字段不互相覆盖，只接受 `voidedAt` 作废标记。
- 批次：独立通道，与联系人载荷不混用；删除写墓碑；PC 列表隐藏但保留统计。
- ACK：事务提交成功后才 ACK；失败返回 `503 storage_error` 或 `error`，手机保留待上传；`rejected/invalid_payload` 回传后手机按 ACK 并集出队。

### 9.4 Excel 与导入

- 当前导出：PC 固定模板，工作表名 = 标签；A–Q 可见，R–V 隐藏同步元数据。
  - A 联系时间（文本 `YYYY-MM-DD`）、B 间隔（天）、C 下次联系（公式）、D 提醒（公式）、E 姓名、F 电话1、G 电话1跟进记录、H 电话2、I 电话2跟进记录、J 电话3、K 电话3跟进记录、L 客户类型、M–O 其他信息①②③、P 更新时间、Q 备注。
  - R 隐藏 UID、S 隐藏版本、T 隐藏删除时间、U 隐藏创建时间、V 隐藏预留；W–AF 预留。
- 当前导入：只在 PC；`PcContactImporter` 支持 `.xlsx/.xlsm/.csv`；F 电话1必填，H/J 可选；日期支持多格式并做月末截断；跟进记录走 `parseFollowUpRecord`；X/Y/Z 通话记录→`note.callLog1..3`；行级错误隔离并汇总 `PcContactImportResult`。
- 尚未实现：`§16.4.2` 统一 `excel` 导出、V/W 通话次数/分钟公式、X/Y/Z 原文列、`packages/auto_call_data`、全链路 `ContactNormalizer`。
- 计划目标：Excel、手动新建、同步、任务回写全部经过同一清洗入口；导入→清洗→入库→导出→再导入逐字段闭环。

### 9.5 拨号任务

- 模式优先级：有勾选→手动选号；无勾选但有 Hover「📞+」队列→按队列发送；都没有→智能发送当前页签+搜索+列筛选结果。
- 智能取号：按表格当前显示顺序，不按提醒重排；每个客户按电话1→电话2→电话3取；trim 后至少 3 位数字；同号码全局去重；数量 N 默认 10，范围 1–999；共取 2N，前 N 发送、后 N 备用。
- 预览删除：固定列 `序号/姓名/号码/来源/✕`；删除后从备用队首补 1 条；备用耗尽则数量递减；可用号码不足按实际数量发送。
- 目标手机：多选在线手机；默认上次选择，空则全选；多台按轮询分配，每台独立 taskId、批次名相同，避免同一客户被重复拨号。
- 批次：默认 `PC-yyyyMMdd-HHmm` 可编辑；执行方式沿用上次“立即拨号/只生成批次”。
- 表格减操作：全选当前页/全选当前筛选结果/清空选择；Shift 范围选择；冻结列 Hover「📞+」加入队列；勾选或队列非空时浮出底部操作条。
- 独立修复：新增 `10/页`；启动恢复页签；竖向滚动条固定在视口最右侧。

### 9.6 SQLite 表结构（PC 当前）

```sql
meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
contacts(
  uid TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  phone TEXT NOT NULL,
  phone2 TEXT,
  tag TEXT NOT NULL,
  rating INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  deleted_at TEXT,
  version INTEGER NOT NULL,
  source_device_id TEXT,
  note_json TEXT NOT NULL,
  search_text TEXT NOT NULL
);
contact_records(
  contact_uid TEXT NOT NULL,
  group_key TEXT NOT NULL,
  seq INTEGER NOT NULL,
  at TEXT NOT NULL,
  text TEXT NOT NULL,
  PRIMARY KEY(contact_uid, group_key, seq)
);
call_batches(record_id TEXT PRIMARY KEY, payload TEXT NOT NULL);
call_logs(record_id TEXT PRIMARY KEY, payload TEXT NOT NULL);
```

- 索引：`idx_contacts_tag`、`idx_contacts_updated`、`idx_records_contact`。
- 连接参数：`journal_mode=WAL`、`synchronous=NORMAL`、`foreign_keys=ON`、`busy_timeout=5000`。
- `contacts.note_json` 承载跟进记录、通话记录、间隔等扩展字段；`search_text` 供搜索使用。

## 10. 假设与未知项

| 问题 | 影响面 | 默认假设 | 假设错误的代价 |
|---|---|---|---|
| Windows 最低版本 | PC 构建、文件 API、依赖 | Windows 10 及以上（已确认） | 中：旧系统需兼容分支 |
| Android 是否继续 `minSdk = 24` | 手机端兼容、原生库 | 保持 24（已确认） | 中：需增加兼容分支 |
| iOS 最低版本 | 手机端安全门、构建 | 暂不做 iOS（已确认） | 低：不进入本轮范围 |
| PC 联系人规模上限 | 分页、搜索、内存、行高 | 1 万条、每页 20（已确认） | 高：超出后需提前做搜索索引/虚拟列表 |
| 锁屏时是否必须关闭 Hub 与数据库 | 安全边界、服务生命周期 | 必须关闭 | 高：否则可绕过界面访问数据 |
| 迁移时是否允许旧库与新库并存 | 数据一致性、回滚 | 允许，旧库保留 | 中：回滚空间不足 |
| SQLCipher 构建工具链是否可用 | P1-1 加密路线 | 未验证，先做构建 spike | 高：可能改用 SQLite3MultipleCiphers |
| 手动选号是否受 N 限制 | 拨号弹窗交互 | 不受 N 限制 | 中：可能误发或操作不顺手 |
| 手动超过 N 是否二次确认 | 拨号弹窗交互 | 需要二次确认 | 中：误操作风险 |
| P1/P2 是否只保留路线图 | 本轮范围与工期 | 是，不进入本轮编码 | 中：过早设计会拖慢 P0 |

## 增量索引

| 编号 | 日期 | 标题 | 文件 | 摘要 |
|---|---|---|---|---|
| 0 | 2026-12-12 | 基线方案（历史 §1–§31 重组） | plans/00-plan.md（本文件） | 2026-12-12 至 2026-12-14 的完整基线：表格、设备、同步、存储、导入、性能、安全 |
| 1 | 2026-12-14 | PC 密码/锁屏与安全设置完整化（P0-1） | plans/2026-12-14.md | 改密码、自动锁定、立即锁定、根级锁屏覆盖、锁定停 Hub/关库 |
| 2 | 2026-12-14 | PC 数据库位置迁移真正搬库（P0-2） | plans/2026-12-14.md | 快照校验、配置切换、启动 resolver、失败回滚、旧库保留 |
| 3 | 2026-12-15 | 旧规划审查与补强 | plans/2026-12-15.md | 按 00-role 检查平台/规模/未知项/备选方案/增量拆分等 |
| 4 | 2026-12-15 | P0-1 实现与验证记录 | plans/2026-12-15.md | 安全卡/改密/自动锁定/根级锁屏/停服务关库/测试与门禁 |
| 5 | 2026-12-15 | 手机应用锁与 PC 远程擦除手机数据 | plans/2026-12-15.md | 手机本地 PIN 锁、远程擦除凭证、离线补发、设备退役与令牌撤销 |
| 6 | 2026-12-15 | 手机待联系页性能优化与标签筛选 | plans/2026-12-15.md | 预计算索引、标签分栏、搜索防抖、局部选中、1–5 万数据适配 |
| 7 | 2026-12-15 | 移动端本地数据清空与 PC 端远程擦除 | plans/2026-12-15.md | 数据管理、二次确认、离线待擦除、回执、令牌撤销与审计 |
| 8 | 2026-12-15 | PC 端跟进记录显示倒序与导出正序 | plans/2026-12-15.md | 单元格/编辑页倒序、顶部新增、导出与复制保持正序 |
| 9 | 2026-12-15 | 产品名称统一为“外呼助手” | plans/2026-12-15.md | 手机/PC 显示名、窗口标题、关于页、构建产物名，不改数据标识 |
| 10 | 2026-12-15 | 计划状态校准与 P0-2 取消 | plans/2026-12-15.md | P0-1 标记完成、P0-2 标记取消、名称验收回勾、增量 5 范围收敛 |
| 11 | 2026-12-15 | 手机本地 PIN / 应用锁 | plans/2026-12-15.md | 6 位 PIN、根级锁屏门、失败冷却、后台超时锁定、设置页卡片 |
| 12 | 2026-12-15 | PC 表格滚动、解锁性能与分页恢复 | plans/2026-12-15.md | 鼠标上下拖、保留主页状态、懒行高与 itemExtentBuilder、分页恢复 |
| 13 | 2026-12-16 | P1-1 M0：SQLCipher Windows 构建可行性验证 | plans/2026-12-16.md | vcpkg sqlcipher 4.6.1 在 windows-latest 编译通过，CMake 目标 sqlcipher::sqlcipher |
| 14 | 2026-12-16 | P1-1 PC 数据库 SQLCipher 库级加密 | plans/2026-12-16.md | source:sqlcipher(4.21.0)、随机DB密钥存DPAPI、启动自动迁移、锁定关库 |
| 15 | 2026-12-16 | PC 表格排序改为按标签页独立、只排当前页 | plans/2026-12-16.md | 每标签排序状态、只排当前标签页、日期键预计算与过滤缓存优化 |
| 16 | 2026-12-16 | 手机应用锁迁入服务中心，后台管理改为应用锁 | plans/2026-12-16.md | 新增 AppLockPage 与 /app-lock 路由，服务中心入口替换占位 |
| 17 | 2026-12-16 | 按设计要求13统一命名与构建产物命名清理 | plans/2026-12-16.md | APK/PC 文件名、artifact、Release 名统一；不改标识/DB/EXE |
| 18 | 2026-12-16 | 取消间隔最大值限制并允许负间隔（PC+手机） | plans/2026-12-16.md | 去掉3650上限与≥0裁剪，仅保留整数校验；计算下次联络防溢出 |
| 19 | 2026-12-16 | 表格快捷操作(设计要求14)第一批：全局快捷键路由 | plans/2026-12-16.md | Ctrl+C/X/V/A/F/H/N/O/Z、Delete、Ctrl+;；查找替换可撤销；第二批待做 |
| 20 | 2026-12-16 | 表格快捷操作(设计要求14)第二批：多选/右键菜单/双击列宽/填充 | plans/2026-12-16.md | Ctrl+左键多选、行右键菜单、双击自适应列宽、编辑态Ctrl+D/Ctrl+Enter填充；光标导航/重做待做 |
| 21 | 2026-12-16 | 电脑版启动程序(exe)统一为 AutoCallPC | plans/2026-12-16.md | BINARY_NAME/Runner.rc/workflow/README 统一为 AutoCallPC；包名与数据路径不变 |
| 22 | 2026-12-16 | PC 表头筛选：文本条件+为空/不为空+数值比较 | plans/2026-12-16.md | 表头漏斗菜单：等于/不等于/开头/结尾/包含/不包含/为空/非空/>≥<≤；缓存签名含运算 |
| 23 | 2026-12-16 | PC 筛选做满：按值多选+日期范围+右键按此值/排除 | plans/2026-12-16.md | inValues 多选、日期早于/晚于/介于、单元格右键按此值/排除此值 |
| 24 | 2026-12-16 | 单元格光标模型：F2/方向键/Tab 移动 + 重做 | plans/2026-12-16.md | 活动单元格高亮与导航、F2/Enter 进入编辑、Ctrl+Shift+Z 重做（快照型） |
| 25 | 2026-12-16 | 活动单元格自动滚动入视口 + 恢复客户支持重做 | plans/2026-12-16.md | 光标变化滚动到可见区；恢复客户 reapply 支持重做 |
| 26 | 2026-12-16 | WPS 表格选号提交本地拨号任务 | plans/2026-12-16.md | PC /api/wps/dial-task 接口(回环+Token+去重/20上限/多机分发)+wps-plugin(加载项/宏) |
| 27 | 2026-12-17 | WPS Hub 接口扩展：设备列表 + 拨号任务增强 | plans/2026-12-17.md | 新增 GET /api/wps/devices；dial-task 增强 code/rejected数组/容量次数分配/Bearer |
| 28 | 2026-12-17 | WPS 表格 COM 加载项 DLL（WpsDialAddin） | plans/2026-12-17.md | C# net48 x86 IDTExtensibility2+IRibbon；WinForms 预览/配置；HKCU 注册；build/install脚本 |
| 29 | 2026-12-17 | Token 改 DPAPI 加密并清理失败 WPS 宏 | plans/2026-12-17.md | 配置 Token 密文存储(DPAPI)；删除 wpsjs/JS宏/VBA 方案；脚本 ASCII 化 |
| 30 | 2026-12-17 | 数据同步自动/手动模式 + 立即同步（与拨号解耦） | plans/2026-12-17.md | 两端持久化 syncMode 与模式同步消息；手动模式停自动、保留立即同步；拨号通道解耦 |
| 31 | 2026-12-17 | WPS 集成改为 JS 加载项 + 直连本机 Hub（COM 废弃） | plans/2026-12-17.md | 实测 COM 个人版不可行；JS 加载项可直连本机 47832；最小连通性验证通过 |
| 32 | 2026-12-17 | WPS 接入 Token 强制启用（不放行） | plans/2026-12-17.md | _wpsTokenOk 未配置即拒绝；提示统一；测试改预期 |
| 33 | 2026-12-17 | WPS 单机控制手机拨号 + 倒计时监控 | plans/2026-12-17.md | 契约DialStatus加countdown/DialControl加batchId；手机_onControl放开next/redial/start_batch+上报countdown；PC新增/api/wps/dial-control与status；WPS控制面板单机轮询 |
| 34 | 2026-12-17 | 手机自动拨号运行页底部四键布局与倒计时居中 | plans/2026-12-17.md | 底部3键→4键常驻(重拨/停止/暂停/下一个)、暂停常驻、倒计时居中、拥挤则缩小 |
| 35 | 2026-12-17 | 电脑端手机拨号完整控制台（与 WPS 对等） | plans/2026-12-17.md | 升级手机批次对话框为控制台(倒计时+开始/暂停/继续/停止/重拨/下一个，开始可选批次)；依赖增量33；工具栏入口调整 |
| 36 | 2026-12-17 | PC 工具栏精简（移除复制/剪切/粘贴按钮，入口改名） | plans/2026-12-17.md | 删除工具栏复制/剪切/粘贴按钮及未用包装；手机批次→拨号控制台；保留快捷键与右键复制 |
| 37 | 2026-12-18 | 手机应用锁自动锁定分钟数持久化 | plans/2026-12-18.md | autoLockMinutes 落盘(安全存储新增键)+initialize 恢复+update 写入；含单测（已完成） |
| 38 | 2026-12-18 | 拨号控制台统一状态 ConsoleState + /api/console/* + revision 广播 + 设备占用互斥 | plans/2026-12-18.md | 方案：ConsoleState(direct/task子状态)+批次状态枚举+原因码；console 状态/批次/设备/action 接口；1秒轮询 revision |
| 39 | 2026-12-18 | 手机即时校验拒绝+取消挂起+待启动批次+原因码+页面状态上报 | plans/2026-12-18.md | 方案：控制/任务前置校验(在线/前台拨号页/批次/忙/通话)否则即拒绝；PENDING_START；stop例外；去拨号提示不补执行 |
| 40 | 2026-12-18 | PC 双页拨号控制台（立即自动拨号/发送自动拨号任务） | plans/2026-12-18.md | 方案：两页独立草稿+顶栏 revision/页签；1秒轮询同步；界面记忆；依赖 38/39 |
| 41 | 2026-12-18 | WPS 双页控制台+改名发送拨号任务+入口默认页+记忆 | plans/2026-12-18.md | 方案：ribbon 改名与入口默认页、control 双页接 console 接口、记忆(config-store)；WinForms/注册表见待确认 Q1 |
| 42 | 2026-12-18 | 双卡策略+SIM上报+参数校准+下一个跳过标记+幂等 | plans/2026-12-18.md | 方案：simStrategy/simSlot/SIM信息；参数 0-100/1-10/0-120；next 标记已跳过+IN_CALL；consumed 幂等 |
| 43 | 2026-12-18 | WPS 预览统一到 console create_task（旧接口删除分步） | plans/2026-12-18.md | 新增 create_task 复用分配逻辑+markExternalMutation；preview 走 /api/console/*；旧 /api/wps/* 删除待办 |
| 44 | 2026-12-18 | 远程开始复刻手动(进运行页+启动)+停止可继续+回执/假忙修复 | plans/2026-12-18.md | _startEngineAndShow 推 DialRunPage 并启动；start_batch/resume 走同路径；start_batch 回执；_busy 被拒/回落清占用；PC/WPS 展示被拒原因 |
| 45 | 2026-12-18 | PC/WPS 拨号控制台倒计时四键与手机对齐 | plans/2026-12-18.md | 重拨/停止/暂停·继续/下一个；暂停按切换继续；PC两页+WPS两页统一 |
| 46 | 2026-12-18 | WPS 插件版本号（界面显示+版本化安装包） | plans/2026-12-18.md | v1.0.1；version.js+pack-wps.ps1；功能区/弹窗/设置显示版本；zip 带版本+日期 |

