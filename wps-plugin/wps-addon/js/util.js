// 取当前页面所在目录（去掉末尾文件名），用于拼对话框 url
function GetUrlPath() {
    let e = document.location.toString();
    return -1 != (e = decodeURI(e)).indexOf("/") && (e = e.substring(0, e.lastIndexOf("/"))), e;
}
