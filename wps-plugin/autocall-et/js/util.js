// WPS ET 加载项公共工具：配置读写、选区读取、向本机 PC Hub 提交拨号任务。
// 这里的函数同时被 index.html（功能区上下文）与 ui/dial.html（对话框）复用。

// 现阶段人工定义常用枚举（新版 WPS 会自动提供 wps.Enum）。
var WPS_Enum = {
  msoCTPDockPositionLeft: 0,
  msoCTPDockPositionRight: 2
}

function GetUrlPath() {
  let e = document.location.toString()
  return -1 != (e = decodeURI(e)).indexOf('/') && (e = e.substring(0, e.lastIndexOf('/'))), e
}

var AUTOCALL_DEFAULT_PORT = 47832
var AUTOCALL_DIAL_PATH = '/api/wps/dial-task'
var AUTOCALL_KEY_PORT = 'autocall_port'
var AUTOCALL_KEY_TOKEN = 'autocall_token'

// 优先写 WPS 的 PluginStorage（随加载项持久化），失败退回 localStorage。
function AutoCallStorageGet(key, defVal) {
  try {
    if (window.Application && window.Application.PluginStorage) {
      var v = window.Application.PluginStorage.getItem(key)
      if (v !== null && v !== undefined && v !== '') return v
    }
  } catch (e) { /* 退回 localStorage */ }
  try {
    if (window.localStorage) {
      var v2 = window.localStorage.getItem(key)
      if (v2 !== null && v2 !== undefined) return v2
    }
  } catch (e) { /* 忽略 */ }
  return defVal
}

function AutoCallStorageSet(key, val) {
  try {
    if (window.Application && window.Application.PluginStorage) {
      window.Application.PluginStorage.setItem(key, String(val))
      return
    }
  } catch (e) { /* 退回 localStorage */ }
  try { window.localStorage.setItem(key, String(val)) } catch (e) { /* 忽略 */ }
}

function AutoCallGetPort() {
  var p = parseInt(AutoCallStorageGet(AUTOCALL_KEY_PORT, String(AUTOCALL_DEFAULT_PORT)), 10)
  if (!p || isNaN(p)) p = AUTOCALL_DEFAULT_PORT
  return p
}

function AutoCallGetToken() {
  var t = AutoCallStorageGet(AUTOCALL_KEY_TOKEN, '')
  return t == null ? '' : String(t)
}

function AutoCallSaveConfig(port, token) {
  AutoCallStorageSet(AUTOCALL_KEY_PORT, port || AUTOCALL_DEFAULT_PORT)
  AutoCallStorageSet(AUTOCALL_KEY_TOKEN, token || '')
}

// 按常见分隔符拆分号码文本。
function AutoCallSplitNumbers(text) {
  if (!text) return []
  return String(text)
    .split(/[\r\n\t,，;；、|]+/)
    .map(function (s) { return s.trim() })
    .filter(function (s) { return s.length > 0 })
}

// 读取当前选区里的号码：多单元格逐格读取，单格退回整体 Text。
function AutoCallReadSelection() {
  var app = window.Application
  if (!app) throw new Error('未获取到 WPS 应用对象，请在 WPS 表格中使用')
  var sel = app.Selection
  if (!sel) return []
  var collected = []
  try {
    var cells = sel.Cells
    if (cells && cells.Count) {
      for (var i = 1; i <= cells.Count; i++) {
        var t = cells.Item(i).Text
        if (t !== undefined && t !== null) collected = collected.concat(AutoCallSplitNumbers(t))
      }
      return collected
    }
  } catch (e) { /* 单格无 Cells 集合，退回 Text */ }
  return AutoCallSplitNumbers(sel.Text)
}

// 优先使用 WPS 提供的 XHR（可绕开部分跨域限制），否则用标准 XMLHttpRequest。
function AutoCallCreateXHR() {
  try {
    if (typeof WpsInvoke !== 'undefined' && WpsInvoke && WpsInvoke.CreateXHR) {
      return WpsInvoke.CreateXHR()
    }
  } catch (e) { /* 退回标准 XHR */ }
  return new XMLHttpRequest()
}

// 提交号码到本机 PC Hub。onDone 收到 { ok, status, data, message }。
function AutoCallPostDial(port, token, numbers, onDone) {
  var url = 'http://127.0.0.1:' + port + AUTOCALL_DIAL_PATH
  var payload = JSON.stringify({ numbers: numbers, source: 'wps', autoStart: true })
  var finished = false
  function finish(result) { if (!finished) { finished = true; onDone(result) } }
  var xhr
  try { xhr = AutoCallCreateXHR() } catch (e) {
    finish({ ok: false, status: 0, data: {}, message: '无法创建网络请求：' + e }); return
  }
  try {
    xhr.open('POST', url, true)
    xhr.setRequestHeader('Content-Type', 'application/json')
    xhr.setRequestHeader('X-Autocall-Token', token)
    xhr.onreadystatechange = function () {
      if (xhr.readyState !== 4) return
      var data = {}
      try { data = xhr.responseText ? JSON.parse(xhr.responseText) : {} } catch (e) { data = { raw: xhr.responseText } }
      finish({ ok: !!(data && data.success), status: xhr.status, data: data })
    }
    xhr.onerror = function () {
      finish({ ok: false, status: xhr.status || 0, data: {}, message: '网络错误：请确认 PC Hub 已启动、端口 ' + port + ' 正确' })
    }
    xhr.send(payload)
  } catch (e) {
    finish({ ok: false, status: 0, data: {}, message: '请求异常：' + e })
  }
}

// 把服务端返回整理成一句可读提示。
function AutoCallDescribe(r) {
  var d = (r && r.data) || {}
  if (d.success) {
    return '已提交 ' + d.accepted + ' 个号码（去重 ' + (d.duplicated || 0) +
      '，无效/超限 ' + (d.rejected || 0) + '）。批次 ' + (d.batchId || '')
  }
  var map = {
    invalid_token: 'Token 错误或未启用，请在 PC 端「WPS 表格接入」卡片核对',
    no_online_device: '没有在线手机，请先在手机端连接本机',
    not_loopback: '接口仅允许本机调用',
    invalid_body: '没有可提交的有效号码',
    method_not_allowed: '请求方法错误'
  }
  var msg = map[d.error] || d.message || (r && r.message) || '提交失败'
  return msg + '（HTTP ' + ((r && r.status) || 0) + '）'
}
