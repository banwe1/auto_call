// 配置读写：优先用 WPS PluginStorage（随加载项持久化），回退 localStorage。
var AUTOCALL_DEFAULTS = {
  phoneColumns: "",            // 如 "F,H,J"；空则按表头自动匹配 电话1/2/3
  nameColumn: "E",             // 姓名列，本模板固定 E；可在设置修改，清空则按表头(姓名/名称/客户/联系人)自动识别
  readStrategy: "prefer",      // prefer（优先电话1补2/3）| merge（合并1/2/3）
  perPhoneLimit: 10,           // 单台单次上限；0 = 不限
  roundsPerPhone: 1,           // 每台发送次数
  totalLimit: 0,               // 本次总数量；0 = 不限
  hubUrl: "http://127.0.0.1:47832",
  token: "",                   // 本机 Hub 的 wpsToken（必填：电脑端开启接入后复制其 Token）
  confirmBeforeSend: true,
  lastDeviceIds: "",
  consolePage: "direct",
  directDeviceIds: "",
  taskDeviceIds: "",
  simStrategy: "auto"
};

function _storageGet(key) {
  try {
    if (window.Application && window.Application.PluginStorage) {
      var v = window.Application.PluginStorage.getItem(key);
      if (v !== null && v !== undefined) return v;
    }
  } catch (e) {}
  try { return window.localStorage.getItem(key); } catch (e) { return null; }
}

function _storageSet(key, val) {
  try {
    if (window.Application && window.Application.PluginStorage) {
      window.Application.PluginStorage.setItem(key, val);
      return;
    }
  } catch (e) {}
  try { window.localStorage.setItem(key, val); } catch (e) {}
}

function clampInt(v, min, max, def) {
  var n = parseInt(v, 10);
  if (isNaN(n)) n = def;
  if (n < min) n = min;
  if (n > max) n = max;
  return n;
}

function loadConfig() {
  var c = {};
  for (var k in AUTOCALL_DEFAULTS) c[k] = AUTOCALL_DEFAULTS[k];
  var raw = _storageGet("autocall.config");
  if (raw) {
    try {
      var o = (typeof raw === "string") ? JSON.parse(raw) : raw;
      for (var key in c) {
        if (o && o[key] !== undefined && o[key] !== null) c[key] = o[key];
      }
    } catch (e) {}
  }
  c.perPhoneLimit = clampInt(c.perPhoneLimit, 0, 1000, 10);
  c.roundsPerPhone = clampInt(c.roundsPerPhone, 1, 100, 1);
  c.totalLimit = clampInt(c.totalLimit, 0, 1000000, 0);
  if (!c.hubUrl) c.hubUrl = AUTOCALL_DEFAULTS.hubUrl;
  return c;
}

function saveConfig(c) {
  try { _storageSet("autocall.config", JSON.stringify(c)); } catch (e) {}
}
