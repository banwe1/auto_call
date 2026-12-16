/* AutoCall WPS 加载项核心逻辑：读取当前选区号码，提交到本机 PC Hub 拨号接口。
 * 只做选号与提交，不维护本地拨号队列。 */
(function (global) {
  'use strict';

  var DEFAULT_PORT = 47832;
  var DIAL_PATH = '/api/wps/dial-task';
  var LS_PORT = 'autocall.wps.port';
  var LS_TOKEN = 'autocall.wps.token';

  function getApplication() {
    try { if (global.wps && global.wps.WpsApplication) return global.wps.WpsApplication(); } catch (e) {}
    try { if (global.Application) return global.Application; } catch (e) {}
    return null;
  }

  function getConfig() {
    var rawPort = global.localStorage ? global.localStorage.getItem(LS_PORT) : null;
    var port = parseInt(rawPort, 10);
    if (!port || isNaN(port)) port = DEFAULT_PORT;
    var token = (global.localStorage && global.localStorage.getItem(LS_TOKEN)) || '';
    return { port: port, token: token };
  }

  function saveConfig(port, token) {
    if (!global.localStorage) return;
    global.localStorage.setItem(LS_PORT, String(port || DEFAULT_PORT));
    global.localStorage.setItem(LS_TOKEN, token || '');
  }

  // 按常见分隔符拆分号码，去掉空白项。
  function splitNumbers(text) {
    if (!text) return [];
    return String(text)
      .split(/[\r\n\t,，;；、|]+/)
      .map(function (s) { return s.trim(); })
      .filter(function (s) { return s.length > 0; });
  }

  // 读取当前选中区域的号码文本；多单元格逐个读取，单格退回整体 Text。
  function readSelectedTexts() {
    var app = getApplication();
    if (!app) throw new Error('无法获取 WPS 应用对象，请在 WPS 表格中使用');
    var sel = app.Selection;
    if (!sel) return [];
    var collected = [];
    try {
      var cells = sel.Cells;
      if (cells && cells.Count) {
        for (var i = 1; i <= cells.Count; i++) {
          var t = cells.Item(i).Text;
          if (t !== undefined && t !== null) collected = collected.concat(splitNumbers(t));
        }
        return collected;
      }
    } catch (e) { /* 单个单元格无 Cells 集合，退回 Text */ }
    return splitNumbers(sel.Text);
  }

  function postDialTask(port, token, numbers) {
    var url = 'http://127.0.0.1:' + port + DIAL_PATH;
    var body = JSON.stringify({ numbers: numbers, source: 'wps', autoStart: true });
    return fetch(url, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Autocall-Token': token
      },
      body: body
    }).then(function (resp) {
      return resp.text().then(function (text) {
        var data = {};
        try { data = text ? JSON.parse(text) : {}; } catch (e) { data = { raw: text }; }
        return { status: resp.status, data: data };
      });
    });
  }

  function describeResult(r) {
    var d = r.data || {};
    if (d.success) {
      return '已提交 ' + d.accepted + ' 个号码（去重 ' + (d.duplicated || 0) +
        '，无效/超限 ' + (d.rejected || 0) + '）。批次 ' + d.batchId;
    }
    var map = {
      invalid_token: 'Token 错误或未启用，请在 PC 端“WPS 表格接入”卡片核对',
      no_online_device: '没有在线手机，请先在手机端连接本机',
      not_loopback: '接口仅允许本机调用',
      invalid_body: '没有可提交的有效号码',
      method_not_allowed: '请求方法错误'
    };
    return (map[d.error] || d.message || '提交失败') + '（HTTP ' + r.status + '）';
  }

  function submit() {
    var cfg = getConfig();
    if (!cfg.token) {
      return Promise.resolve({ ok: false, message: '请先填写接入 Token 并保存设置' });
    }
    var numbers;
    try { numbers = readSelectedTexts(); }
    catch (e) { return Promise.resolve({ ok: false, message: e.message }); }
    if (!numbers.length) {
      return Promise.resolve({ ok: false, message: '当前选区没有可读号码' });
    }
    return postDialTask(cfg.port, cfg.token, numbers).then(function (r) {
      return { ok: !!(r.data && r.data.success), message: describeResult(r) };
    }).catch(function (err) {
      return {
        ok: false,
        message: '网络错误：' + err + '（确认 PC Hub 已启动、端口 ' + cfg.port + ' 正确）'
      };
    });
  }

  global.AutoCallWps = {
    getConfig: getConfig,
    saveConfig: saveConfig,
    readSelectedTexts: readSelectedTexts,
    submit: submit,
    DEFAULT_PORT: DEFAULT_PORT,
    DIAL_PATH: DIAL_PATH
  };
})(typeof window !== 'undefined' ? window : this);
