// 电话列定位 + 可见行提取与清洗（对齐原 C# PhoneExtractor）。
var PHONE_VALID = /^1[3-9]\d{9}$/;

// 规范化：全角转半角、只留数字、去 86 前缀。
function normalizePhone(raw) {
  if (raw === null || raw === undefined) return "";
  var s = String(raw), out = "";
  for (var i = 0; i < s.length; i++) {
    var ch = s.charCodeAt(i);
    if (ch >= 0xFF10 && ch <= 0xFF19) ch = ch - 0xFF10 + 48;
    if (ch >= 48 && ch <= 57) out += String.fromCharCode(ch);
  }
  if (out.length === 13 && out.indexOf("86") === 0) out = out.substring(2);
  return out;
}

function isValidPhone(p) { return PHONE_VALID.test(p || ""); }

// 拆分单元格内多个号码（逗号/分号/斜杠/空格/换行/顿号/竖线）。
function splitCell(text) {
  if (!text) return [];
  return String(text).split(/[\r\n\t,，;；/、|\s]+/).map(function (t) {
    return t.trim();
  }).filter(function (t) { return t.length > 0; });
}

function columnLetterToIndex(letter) {
  var n = 0, up = String(letter).toUpperCase();
  for (var i = 0; i < up.length; i++) {
    var c = up.charCodeAt(i);
    if (c < 65 || c > 90) return -1;
    n = n * 26 + (c - 65 + 1);
  }
  return n;
}

function cellText(sheet, r, c) {
  try {
    var v = sheet.Cells.Item(r, c).Text;
    return (v === null || v === undefined) ? "" : String(v);
  } catch (e) { return ""; }
}

// 定位电话列：先用配置，再按表头自动匹配 电话1/电话2/电话3。
function locatePhoneColumns(sheet, used, cfg) {
  var result = [];
  if (cfg.phoneColumns) {
    var tokens = String(cfg.phoneColumns).split(/[,，]/);
    for (var i = 0; i < tokens.length; i++) {
      var t = tokens[i].trim();
      if (!t) continue;
      var col = columnLetterToIndex(t);
      if (col > 0) result.push({ columnIndex: col, header: t.toUpperCase() });
    }
    if (result.length > 0) return result;
  }
  var rowCount = used.Rows.Count, colCount = used.Columns.Count;
  var startRow = used.Row, startCol = used.Column;
  for (var c = 0; c < colCount; c++) {
    var header = cellText(sheet, startRow, startCol + c).trim();
    if (header === "电话1" || header === "电话2" || header === "电话3") {
      result.push({ columnIndex: startCol + c, header: header });
    }
    if (result.length >= 3) break;
  }
  return result;
}

// 定位姓名列：先用配置；再按表头自动匹配 姓名/名称/客户/联系人/称呼/人名/名字；都没有返回 0（不显示姓名）。
function locateNameColumn(sheet, used, cfg) {
  if (cfg.nameColumn) {
    var cfgCol = columnLetterToIndex(String(cfg.nameColumn).trim());
    if (cfgCol > 0) return cfgCol;
  }
  if (used.Rows.Count < 1) return 0;
  var startRow = used.Row, startCol = used.Column, colCount = used.Columns.Count;
  var keys = ["姓名", "名称", "客户", "联系人", "称呼", "人名", "名字"];
  for (var c = 0; c < colCount; c++) {
    var h = cellText(sheet, startRow, startCol + c).trim();
    for (var i = 0; i < keys.length; i++) {
      if (h.indexOf(keys[i]) >= 0) return startCol + c;
    }
  }
  return 0;
}

// 判断首行是否表头：命中“电话/号码/手机”则数据从下一行开始。
function detectDataStart(sheet, cols, startRow, rowCount) {
  if (rowCount <= 1 || cols.length === 0) return startRow;
  for (var i = 0; i < cols.length; i++) {
    var head = cellText(sheet, startRow, cols[i].columnIndex).trim();
    if (head.indexOf("电话") >= 0 || head.indexOf("号码") >= 0 || head.indexOf("手机") >= 0) {
      return startRow + 1;
    }
  }
  return startRow;
}

function isRowHidden(sheet, r) {
  try {
    var row = sheet.Rows.Item(r);
    if (row.RowHeight !== undefined && Number(row.RowHeight) <= 0) return true;
  } catch (e) {}
  try {
    var row2 = sheet.Rows.Item(r);
    if (row2.Hidden === true) return true;
  } catch (e) {}
  return false;
}

// 按可见行从上到下提取号码；跳过隐藏行、空值与非法号。
function extractPhones(app, cfg) {
  var rows = [];
  try {
    var sheet = app.ActiveSheet;
    if (!sheet) return { rows: rows, error: "请先打开一个表格并选中数据" };
    var used = sheet.UsedRange;
    var rowCount = used.Rows.Count, startRow = used.Row;
    var cols = locatePhoneColumns(sheet, used, cfg);
    if (cols.length === 0) {
      return { rows: rows, error: "未找到电话列（电话1/2/3），请在“设置”中指定列（如 F,H,J）" };
    }
    var dataStart = detectDataStart(sheet, cols, startRow, rowCount);
    var merge = String(cfg.readStrategy || "").toLowerCase() === "merge";
    var nameCol = locateNameColumn(sheet, used, cfg);

    for (var r = dataStart; r < startRow + rowCount; r++) {
      if (isRowHidden(sheet, r)) continue;
      var name = nameCol > 0 ? cellText(sheet, r, nameCol) : "";
      if (merge) {
        for (var ci = 0; ci < cols.length; ci++) {
          var parts = splitCell(cellText(sheet, r, cols[ci].columnIndex));
          for (var pi = 0; pi < parts.length; pi++) {
            var p = normalizePhone(parts[pi]);
            if (isValidPhone(p)) rows.push({ name: name, phone: p, sourceColumn: cols[ci].header });
          }
        }
      } else {
        for (var cj = 0; cj < cols.length; cj++) {
          var parts2 = splitCell(cellText(sheet, r, cols[cj].columnIndex));
          var found = false;
          for (var pj = 0; pj < parts2.length; pj++) {
            var p2 = normalizePhone(parts2[pj]);
            if (isValidPhone(p2)) {
              rows.push({ name: name, phone: p2, sourceColumn: cols[cj].header });
              found = true;
              break;
            }
          }
          if (found) break;
        }
      }
    }
  } catch (e) {
    return { rows: rows, error: "读取表格失败：" + (e && e.message ? e.message : e) };
  }
  return { rows: rows, error: null };
}
