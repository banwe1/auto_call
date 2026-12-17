// 功能区回调：ribbon.xml 的按钮事件入口，业务细节依赖 util.js。

// 整个加载项中第一个执行的函数。
function OnAddinLoad(ribbonUI) {
  if (typeof (window.Application.ribbonUI) != 'object') {
    window.Application.ribbonUI = ribbonUI
  }
  if (typeof (window.Application.Enum) != 'object') {
    window.Application.Enum = WPS_Enum
  }
  return true
}

function OnAction(control) {
  const eleId = control.Id
  switch (eleId) {
    case 'btnSubmit':
      AutoCallSubmit()
      break
    case 'btnSettings':
      AutoCallOpenSettings()
      break
    default:
      break
  }
  return true
}

// 读取选区并提交；未配置 Token 时引导去设置。
function AutoCallSubmit() {
  var token = AutoCallGetToken()
  if (!token) {
    alert('请先点击「接入设置」填写 PC 端口与接入 Token')
    AutoCallOpenSettings()
    return
  }
  var numbers
  try {
    numbers = AutoCallReadSelection()
  } catch (e) {
    alert('读取选区失败：' + e)
    return
  }
  if (!numbers || numbers.length === 0) {
    alert('当前选区没有可读号码，请先在表格中选中号码单元格')
    return
  }
  AutoCallPostDial(AutoCallGetPort(), token, numbers, function (r) {
    alert(AutoCallDescribe(r))
  })
}

function AutoCallOpenSettings() {
  try {
    window.Application.ShowDialog(
      GetUrlPath() + '/ui/dial.html',
      'AutoCall 接入设置',
      460 * window.devicePixelRatio,
      540 * window.devicePixelRatio,
      false
    )
  } catch (e) {
    alert('打开设置窗口失败：' + e)
  }
}

function GetImage(control) {
  switch (control.Id) {
    case 'btnSubmit':
      return 'images/1.svg'
    case 'btnSettings':
      return 'images/2.svg'
    default:
      return 'images/newFromTemp.svg'
  }
}

function OnGetEnabled(control) {
  return true
}

function OnGetVisible(control) {
  return true
}

function OnGetLabel(control) {
  return ''
}
