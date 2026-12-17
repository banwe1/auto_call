# AutoCall WPS 表格选号拨号插件

把 WPS 表格里选中的号码，提交到本机 PC Hub 的本地拨号接口
`POST http://127.0.0.1:47832/api/wps/dial-task`，由已连接的手机执行拨号。

插件只做「读取选中号码 + 提交」，不维护本地拨号队列；去重、清洗、20 个上限、
多设备轮询分发与真正的拨号批次，全部由 PC Hub 与手机端负责。

---

## ⚠️ 重要：加载项类型与加载方式

WPS 的「加载宏 / 自动化服务器」对话框（文件类型为 `*.xlam;*.xla;*.xll` 与
`*.dll;*.exe;*.ocx`）**只用于 Excel 式加载宏和 COM 加载项，不能加载 JS 加载项**。
本插件是 **WPS JS 加载项（wpsjs）**，必须通过 `wpsjs debug`（开发调试）或
`wpsjs publish`（发布安装页）来加载，不能在上述对话框里选到。

本目录 `autocall-et/` 是按官方 `wpsjs` 的 `et`（电子表格 / 无框架）模板搭建的
**标准 JS 加载项工程**，包含 `manifest.xml`、`ribbon.xml`、`js/`、`ui/`、`images/`、
`vite.config.js`、`package.json`，可被 WPS 正常识别。

---

## 一、先决条件

1. PC 端 PC Hub 已启动，且手机端已连接（在线设备才会收到任务）。
2. 在 PC Hub「设置 → WPS 表格接入」卡片里点「启用 WPS 接入」，复制生成的 Token。
3. 端口默认 47832；若 PC Hub 改过端口，配置时同步修改。
4. 本机安装 Node.js（用于 `wpsjs` 调试/发布）；WPS 桌面版个人版建议 ≥ 12.1.0.16910。

## 二、两种接入方式

| 方式 | 适用 | 优点 | 目录 |
| --- | --- | --- | --- |
| **WPS JS 加载项（推荐）** | WPS 桌面版 | 有功能区按钮与设置对话框，选中即提交，可发布分发 | `autocall-et/` |
| **JS 宏（备用）** | 无法安装加载项时 | 粘贴即用，无需打包 | `js-macro/dial-task-macro.js` |

### 方式甲：WPS JS 加载项（wpsjs）—— 推荐

工程目录：`wps-plugin/autocall-et/`

1. 安装依赖（首次）：
   ```
   cd wps-plugin/autocall-et
   npm install
   ```
2. 本地调试加载（会自动启动 WPS，并在功能区出现「AutoCall 拨号」选项卡）：
   ```
   npx wpsjs debug
   ```
   > `wpsjs debug` 会把本加载项注册到 WPS 并拉起 WPS 客户端。关闭它可还原测试环境：`npx wpsjs debug -c`。
3. 使用：
   - 点功能区「接入设置」，填入 **PC 端口** 与 **接入 Token**，保存。
   - 在表格中选中号码单元格（单列、多行或整片区域均可）。
   - 点「提交选中号码拨号」，弹出结果提示。
4. 分发给他人：`npx wpsjs publish` 生成安装页，按页面提示安装 / 更新 / 卸载。

> 配置保存在 WPS 加载项的 `PluginStorage` 中（失败时退回浏览器本地存储），换机器或换 Token 时重新填写即可。

### 方式乙：JS 宏（桌面备用）

1. 打开 WPS 表格 → 开发工具 → JS 宏（WPS 宏编辑器）。
2. 把 `js-macro/dial-task-macro.js` 内容整体粘贴进去。
3. 修改脚本顶部 `AUTOCALL_PORT` 与 `AUTOCALL_TOKEN` 为实际值。
4. 选中号码区域，运行函数 `提交选中号码拨号()`。

---

## 三、请求约定

- 方法：`POST`
- 头：`Content-Type: application/json`、`X-Autocall-Token: <Token>`
- 体：`{ "numbers": ["138...", "..."], "source": "wps", "autoStart": true }`
- 号码分隔：逗号、分号、顿号、制表符、换行、竖线均可，插件会自动拆分。
- 超过 20 个只提交前 20 个，其余计入「已过滤/超限」。
- 仅允许本机回环调用；未启用或 Token 错误返回 401，无在线手机返回 409。
- 服务端已开启 CORS（`Access-Control-Allow-Origin: *`、允许 `X-Autocall-Token` 头与 `OPTIONS` 预检），加载项可正常跨源调用。

## 四、返回示例

```json
{ "success": true, "batchId": "wps_1700000000000",
  "accepted": 12, "duplicated": 2, "rejected": 1,
  "message": "已下发 12 个号码到 2 台手机" }
```

## 五、排错

- 功能区没有「AutoCall 拨号」：确认用 `npx wpsjs debug` 启动的是本工程、WPS 版本满足要求。
- 401：PC 端未启用 WPS 接入或 Token 不一致 —— 在设置卡片核对后重新复制。
- 409：没有在线手机 —— 先在手机端连接本机。
- 网络错误：确认 PC Hub 正在运行，且端口一致。

> 历史说明：早期 `wps-plugin/wpsjs/` 目录只是源码骨架、缺少 `manifest.xml` 等必需件，WPS 无法加载，已由本 `autocall-et/` 工程取代。
