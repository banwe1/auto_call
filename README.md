# auto_call

自动拨号 App（Flutter / Android）。

## 下载

- **最新版 APK（公开下载，无需登录）**
  https://github.com/banwe1/auto_call/releases/latest
  进入页面后在 `Assets` 中下载 `AutoCall-Android-v<版本>.apk`。

- 全部历史版本
  https://github.com/banwe1/auto_call/releases

- 历史 CI 产物（需登录 GitHub，保留 30 天）
  https://github.com/banwe1/auto_call/actions

## 安装

1. 下载 `AutoCall-Android-v<版本>.apk` 传到手机；
2. 点击安装，如提示"未知来源"请允许；
3. 首次启动后授予「电话」权限。

> 说明：当前使用 debug 签名，仅适合侧载安装；上架应用商店需配置正式签名。

## 目录结构

三端并列于 `apps/` 下：手机端 `apps/phone/`、电脑端 `apps/pc/`；共享契约在 `packages/auto_call_contract/`。

## 构建

手机端代码位于 `apps/phone/`，构建/测试命令需在该目录执行（`cd apps/phone`）。

**发布新版本**：修改 `apps/phone/pubspec.yaml` 的版本号（如 `1.0.1` → `1.0.2`）并推送 `master`，
CI 会自动构建并发布 `v<版本号>` 的 Release（文件名 `AutoCall-Android-v<版本>.apk`）。

也可在 Actions 页面手动 `Run workflow`（`feature/**` 分支只上传产物，不发 Release）。

工具链：Flutter 3.50.1 / Gradle 9.5.0 / AGP 9.3.1 / Kotlin 2.4.20 / compileSdk 36。

