/* 功能区回调桥接：ribbon.xml 的按钮事件在此实现，核心逻辑见 main.js。
 * 打开对话框（index.html）后由 AutoCallWps 完成读取选区与提交。 */
(function (global) {
  'use strict';

  var _ribbonUI = null;

  global.OnAddinLoad = function (ribbonUI) {
    _ribbonUI = ribbonUI;
    return true;
  };

  global.OnGetEnabled = function () {
    return true;
  };

  global.OnAction = function () {
    openPanel();
  };

  global.OnSettings = function () {
    openPanel();
  };

  function openPanel() {
    try {
      if (global.wps && global.wps.ShowDialog) {
        global.wps.ShowDialog('index.html', 'AutoCall 选号拨号', 640, 540, false);
        return;
      }
    } catch (e) { /* 退回提示 */ }
    try {
      if (global.alert) {
        global.alert('请在 WPS 加载项环境中打开 index.html 使用选号拨号');
      }
    } catch (e) { /* ignore */ }
  }
})(typeof window !== 'undefined' ? window : this);
