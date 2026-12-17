# WPS 表格接入（AutoCall）

本目录提供 **WPS 表格 → 本机 PC Hub 拨号任务** 的接入方案。

## 现行方案：C# COM 加载项（Win32 DLL）

请使用 `csharp/WpsDialAddin/` 下的 COM 加载项。早期尝试的 `wpsjs` JS 加载项
（`autocall-et/`）、JS 宏（`js-macro/`）、VBA（`vba/`）等方案在 WPS 桌面版上无法
正常加载或使用，**已作废并移除**，请勿再参考旧资料，以免误导。

- 编译、安装、卸载、排错、接口与鉴权说明：见
  [`csharp/WpsDialAddin/README.md`](csharp/WpsDialAddin/README.md)。

## 快速开始

1. PC 端运行 AutoCall PC Hub；手机端连接到本机（保证有在线手机）。
2. PC Hub「设置 → WPS 表格接入」→ 点「启用 WPS 接入」→ 复制 Token
   （可选；不启用则本机回环默认放行）。
3. 编译并注册加载项：
   ```bat
   cd csharp\WpsDialAddin
   build.bat
   install.bat
   ```
4. 完全退出并重开 WPS 表格（et.exe），出现「AutoCall」选项卡；在「设置」里填
   Hub 地址 `http://127.0.0.1:47832` 与 Token（Token 以 Windows DPAPI 加密后
   存本机注册表，仅当前用户可解密）。
5. 选好数据行 → 点「自动发送本批任务」→ 勾选在线手机、配置单台上限/次数/总量
   → 确认发送。

## 目录

- `csharp/WpsDialAddin/`：现行 C# COM 加载项工程（唯一现行方案）。
- `README.md`：本文件。
