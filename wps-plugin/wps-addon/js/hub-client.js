// 本机 PC Hub 客户端：GET /api/wps/devices、POST /api/wps/dial-task。
// 用原生 XMLHttpRequest（加载项运行在内嵌浏览器内核，原生 XHR 可用）。

function hubBaseUrl(cfg) {
  var u = (cfg && cfg.hubUrl ? cfg.hubUrl : "http://127.0.0.1:47832").trim();
  return u.replace(/\/+$/, "");
}

function hubRequest(cfg, method, path, bodyObj, timeoutMs) {
  return new Promise(function (resolve) {
    var url = hubBaseUrl(cfg) + path;
    var xhr = new XMLHttpRequest();
    var done = false;
    var timer = setTimeout(function () {
      if (!done) {
        done = true;
        try { xhr.abort(); } catch (e) {}
        resolve({ success: false, code: "NETWORK", message: "请求超时（5 秒）" });
      }
    }, timeoutMs || 5000);

    try { xhr.open(method, url, true); } catch (e) {
      clearTimeout(timer);
      resolve({ success: false, code: "NETWORK", message: "无法发起请求：" + e });
      return;
    }
    try { xhr.setRequestHeader("Content-Type", "application/json"); } catch (e) {}
    if (cfg && cfg.token) {
      try { xhr.setRequestHeader("Authorization", "Bearer " + cfg.token); } catch (e) {}
      try { xhr.setRequestHeader("X-Autocall-Token", cfg.token); } catch (e) {}
    }

    xhr.onreadystatechange = function () {
      if (xhr.readyState === 4 && !done) {
        done = true;
        clearTimeout(timer);
        var data = null;
        try { data = JSON.parse(xhr.responseText); } catch (e) { data = null; }
        if (data) {
          resolve(data);
        } else {
          resolve({
            success: false,
            code: "BAD_RESPONSE",
            message: "HTTP " + xhr.status + "：" + (xhr.responseText || "")
          });
        }
      }
    };
    xhr.onerror = function () {
      if (!done) {
        done = true;
        clearTimeout(timer);
        resolve({
          success: false,
          code: "NETWORK",
          message: "无法连接本机 Hub（" + hubBaseUrl(cfg) + "），请在电脑端启动 AutoCall 电脑端"
        });
      }
    };
    try {
      xhr.send(bodyObj ? JSON.stringify(bodyObj) : null);
    } catch (e) {
      if (!done) {
        done = true;
        clearTimeout(timer);
        resolve({ success: false, code: "NETWORK", message: "发送失败：" + e });
      }
    }
  });
}

function hubGetDevices(cfg) {
  return hubRequest(cfg, "GET", "/api/wps/devices", null, 5000);
}

function hubSubmitDialTask(cfg, payload) {
  return hubRequest(cfg, "POST", "/api/wps/dial-task", payload, 5000);
}

function hubGetStatus(cfg, deviceId) {
  var path = "/api/wps/status";
  if (deviceId) path += "?deviceId=" + encodeURIComponent(deviceId);
  return hubRequest(cfg, "GET", path, null, 5000);
}

function hubSendControl(cfg, payload) {
  return hubRequest(cfg, "POST", "/api/wps/dial-control", payload, 5000);
}

// ---- 拨号控制台（/api/console/*）----
function hubConsoleState(cfg, sinceRevision) {
  var path = "/api/console/state";
  if (sinceRevision !== null && sinceRevision !== undefined && sinceRevision >= 0) {
    path += "?sinceRevision=" + encodeURIComponent(sinceRevision);
  }
  return hubRequest(cfg, "GET", path, null, 5000);
}

function hubConsoleDevices(cfg) {
  return hubRequest(cfg, "GET", "/api/console/devices", null, 5000);
}

function hubConsoleBatches(cfg, deviceId) {
  var path = "/api/console/batches";
  if (deviceId) path += "?deviceId=" + encodeURIComponent(deviceId);
  return hubRequest(cfg, "GET", path, null, 5000);
}

function hubConsoleAction(cfg, payload) {
  return hubRequest(cfg, "POST", "/api/console/action", payload, 5000);
}
