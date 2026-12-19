# WPS 表格接入（AutoCall）

本目录提供 **WPS 表格 → 本机 PC Hub 拨号任务** 的接入方案。

## 现行方案：JS 加载项（免 DLL / 免编译）

请使用 `wps-addon/` 下的 JS 加载项（WPS 表格 `et`）。它从当前表格读取电话号，预览并勾选在线手机后，直接以 HTTP 调用本机 Hub `http://127.0.0.1:47832`，**无需 COM / DLL / FFI / C 编译**。早期尝试的 COM DLL 方案在 WPS 个人版无法加载，已废弃（见下）。

- 开发调试：见 [`wps-addon/README.md`](wps-addon/README.md)（本目录执行 `npx wpsjs@2.2.3 debug`）。
- 其它电脑离线安装：使用**版本化安装包** `AutoCall-WPS-v<版本>.zip`（如 `AutoCall-WPS-v1.0.1.zip`；`AutoCall-WPS-latest.zip` 为同内容的最新版副本），由 `wps-addon-build/` 打包，含 `install.cmd`/`install.ps1`、`uninstall.cmd`/`uninstall.ps1` 与安装说明，解压后双击 `install.cmd`，完全重启 WPS 即可，**不需要 Node.js，也不需要命令行窗口常驻**。

## 快速开始

1. 电脑端运行 AutoCall PC Hub；手机端连接并与本机配对在线。
2. PC Hub「设置 → WPS 表格接入」→ 点「启用 WPS 接入」→ 复制 Token（启用后加载项需填相同 Token，否则会提示“Token 无效”）。
3. 让 WPS 加载本项：
   - 开发调试：`cd wps-addon` 后执行 `npx wpsjs@2.2.3 debug`，会自动拉起 WPS；
   - 其它电脑：解压 `AutoCall-WPS-v<版本>.zip`，双击 `install.cmd`。
4. **完全退出并重开** WPS 表格（et.exe），顶部出现「AutoCall」选项卡即成功。
5. 表格准备数据（**姓名默认 E 列**；电话列表头「电话1/2/3」，或在「设置」指定列如 `F,H,J`）→ 点「发送本批任务」→ 预览勾选手机、设数量次数 → 「确认发送」→ 到电脑端拨号任务/记录查看。
6. 需要单台手机远程控制时，点「**拨号控制台**」：选在线手机 → 面板每秒显示倒计时与「下一通」→ 开始（继续/选批次）、暂停/继续、停止、重拨、下一个。

> **版本号**：功能区选项卡显示为「AutoCall v<版本>」，三个弹窗标题与「设置」页也会显示当前版本，便于区分不同安装包。

## 已废弃：C# COM 加载项（Win32 DLL）

`legacy-csharp-com/WpsDialAddin/`（原 `csharp/`，COM DLL）在 WPS 个人版封锁未签名 COM 加载项，**已废弃**；代码保留仅供追溯，请勿再参考或使用。

## 目录

- `wps-addon/`：**现行** JS 加载项源码（唯一真源）。
- `wps-addon-build/`：离线安装器构建副本（`AutoCall-WPS-v<版本>/`，当前 `AutoCall-WPS-v1.0.1/` + `install.*` / `uninstall.*`），由 `pack-wps.ps1` 生成安装 zip。
- `AutoCall-WPS-v<版本>.zip`：对外分发的版本化离线安装包（由 `pack-wps.ps1` 生成）；`AutoCall-WPS-latest.zip` 恒为最新版副本（勿手改）。
- `pack-wps.ps1`：一键打包脚本（从 `package.json` 读版本，同步版本号并出包）。
- `legacy-csharp-com/WpsDialAddin/`：已废弃的 COM DLL 方案（原 `csharp/`，保留追溯）。
- `README.md`：本文件。

## 维护提示

修改加载项时：先改 `wps-addon/`（真源）→ 在 `wps-addon/package.json` 改版本号 → 在 `wps-plugin/` 运行 `pwsh -NoProfile -File .\\pack-wps.ps1`（自动生成 `js/version.js`、同步功能区标签与安装/卸载脚本版本、同步 `wps-addon-build` 并按版本出包），避免分发旧包。

## 前提

- 电脑端 AutoCall（PC Hub）运行在 `127.0.0.1:47832` 且已与手机配对在线；
- Token：PC Hub 启用 WPS 接入后生成，加载项「设置」需填相同值。
