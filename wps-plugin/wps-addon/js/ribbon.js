// 加载项首个执行的函数：保存 ribbonUI，供后续按钮状态刷新使用
function OnAddinLoad(ribbonUI) {
    if (typeof (window.Application.ribbonUI) != "object") {
        window.Application.ribbonUI = ribbonUI;
    }
    return true;
}

// 功能区按钮回调
function OnAction(control) {
    const eleId = control.Id;
    const dpr = window.devicePixelRatio || 1;
    switch (eleId) {
        case "btnSend":
            window.Application.ShowDialog(
                GetUrlPath() + "/ui/preview.html",
                "AutoCall · 预览并提交拨号任务",
                760 * dpr, 640 * dpr, false
            );
            break;
        case "btnControl":
            window.Application.ShowDialog(
                GetUrlPath() + "/ui/control.html",
                "AutoCall · 拨号控制台",
                600 * dpr, 640 * dpr, false
            );
            break;
        case "btnSettings":
            window.Application.ShowDialog(
                GetUrlPath() + "/ui/settings.html",
                "AutoCall · 设置",
                520 * dpr, 540 * dpr, false
            );
            break;
        default:
            break;
    }
    return true;
}

function OnGetEnabled(control) { return true; }
function OnGetVisible(control) { return true; }
