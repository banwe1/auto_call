/* AutoCall WPS 表格 JS 宏（桌面备用方案）。
 * 用法：WPS 表格 → 开发工具 → JS 宏 → 粘贴本文件 → 选中号码 → 运行 提交选中号码拨号()
 * 提交前把 AUTOCALL_PORT / AUTOCALL_TOKEN 改成 PC 端「WPS 表格接入」卡片显示的值。
 */
var AUTOCALL_PORT = 47832;
var AUTOCALL_TOKEN = '在此粘贴PC端Token';

function 提交选中号码拨号() {
  var app = Application;
  var sel = app.Selection;
  if (!sel) { alert('请先选中号码单元格'); return; }
  var numbers = splitNumbers(readSelectionText(sel));
  if (!numbers.length) { alert('当前选区没有可读号码'); return; }
  alert(postDialTask(numbers));
}

function readSelectionText(sel) {
  try {
    var cells = sel.Cells;
    if (cells && cells.Count) {
      var parts = [];
      for (var i = 1; i <= cells.Count; i++) {
        var t = cells.Item(i).Text;
        if (t) parts.push('' + t);
      }
      return parts.join('\n');
    }
  } catch (e) { /* 单个单元格无 Cells 集合，退回 Text */ }
  return '' + sel.Text;
}

function splitNumbers(text) {
  return ('' + text).split(/[\r\n\t,，;；、|]+/)
    .map(function (s) { return s.replace(/^\s+|\s+$/g, ''); })
    .filter(function (s) { return s.length > 0; });
}

function postDialTask(numbers) {
  if (!AUTOCALL_TOKEN || AUTOCALL_TOKEN.indexOf('在此') === 0) {
    return '请先在脚本顶部填写 AUTOCALL_TOKEN';
  }
  var payload = JSON.stringify({ numbers: numbers, source: 'wps', autoStart: true });
  try {
    var xhr = new XMLHttpRequest();
    xhr.open('POST', 'http://127.0.0.1:' + AUTOCALL_PORT + '/api/wps/dial-task', false);
    xhr.setRequestHeader('Content-Type', 'application/json');
    xhr.setRequestHeader('X-Autocall-Token', AUTOCALL_TOKEN);
    xhr.send(payload);
    var data = {};
    try { data = xhr.responseText ? JSON.parse(xhr.responseText) : {}; } catch (e) { data = {}; }
    if (data.success) {
      return '已提交 ' + data.accepted + ' 个号码，批次 ' + data.batchId;
    }
    return '提交失败：' + (data.message || data.error || ('HTTP ' + xhr.status));
  } catch (e) {
    return '网络错误：' + e + '（确认 PC Hub 已启动、端口 ' + AUTOCALL_PORT + ' 正确）';
  }
}
