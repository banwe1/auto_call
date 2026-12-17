// 容量与数量计算（与 Hub 口径一致，用于预览实时提示）。
// 容量 = 单台上限 × 每台次数 × 在线机数；单台上限 0 视为不限。
function allocCapacity(perPhoneLimit, roundsPerPhone, onlineCount) {
  if (onlineCount <= 0) return 0;
  if (perPhoneLimit <= 0) return Number.MAX_SAFE_INTEGER;
  return perPhoneLimit * roundsPerPhone * onlineCount;
}

// 本次将发送数量 = min(可用号码数, 总数量(0=不限), 容量)。
function allocPlannedCount(available, totalLimit, capacity) {
  var n = available;
  if (totalLimit > 0 && totalLimit < n) n = totalLimit;
  if (capacity < n) n = capacity;
  return n < 0 ? 0 : n;
}
