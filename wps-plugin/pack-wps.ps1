# WPS 加载项打包脚本
# 作用：从 package.json 读取版本 → 生成 js/version.js（界面显示唯一来源）→ 同步功能区标签与
#       安装/卸载脚本版本 → 同步构建副本目录（按版本命名）→ 产出带版本+日期的安装包。
# 用法：pwsh -NoProfile -File .\pack-wps.ps1
param(
    [string]$PluginRoot = $PSScriptRoot
)
$ErrorActionPreference = 'Stop'

$src       = Join-Path $PluginRoot 'wps-addon'
$buildRoot = Join-Path $PluginRoot 'wps-addon-build'
if (-not (Test-Path -LiteralPath $src))       { throw "未找到源码目录: $src" }
if (-not (Test-Path -LiteralPath $buildRoot)) { throw "未找到构建目录: $buildRoot" }

# 1) 读取版本（package.json 为唯一来源）
$pkg = Get-Content -LiteralPath (Join-Path $src 'package.json') -Raw | ConvertFrom-Json
$ver = $pkg.version
if ([string]::IsNullOrWhiteSpace($ver)) { throw 'package.json 缺少 version 字段' }
$folder = "autocall-wps_$ver"
$dest   = Join-Path $buildRoot $folder

# 2) 生成 version.js（界面显示唯一来源）
$verJs = "// 版本号唯一显示来源（由 pack-wps.ps1 从 package.json 自动生成，请勿手改）`r`nvar AUTOCALL_WPS_VERSION = `"$ver`";`r`n"
Set-Content -LiteralPath (Join-Path $src 'js\version.js') -Value $verJs -Encoding utf8 -NoNewline

# 3) 同步功能区标签 AutoCall v<ver>
$ribbon = Join-Path $src 'ribbon.xml'
$rt = Get-Content -LiteralPath $ribbon -Raw
$rt = $rt -replace '(<tab id="autocallTab" label=")AutoCall[^"]*(")', ('${1}AutoCall v' + $ver + '${2}')
Set-Content -LiteralPath $ribbon -Value $rt -Encoding utf8 -NoNewline

# 4) 准备构建目录（若有旧的其它版本目录则改名为当前版本，避免残留旧版本）
if (-not (Test-Path -LiteralPath $dest)) {
    $existing = @(Get-ChildItem -LiteralPath $buildRoot -Directory -Filter 'autocall-wps_*' -ErrorAction SilentlyContinue)
    if ($existing.Count -ge 1) {
        Move-Item -LiteralPath $existing[0].FullName -Destination $dest
    } else {
        New-Item -ItemType Directory -Force -Path $dest | Out-Null
    }
}

# 5) 复制运行时代码到构建目录（白名单，排除只有源码才需要的说明/调试文件）
$include = 'index.html', 'main.js', 'manifest.xml', 'package.json', 'ribbon.xml', 'js', 'ui'
foreach ($n in $include) {
    Copy-Item -LiteralPath (Join-Path $src $n) -Destination $dest -Recurse -Force
}

# 6) 同步安装/卸载脚本里的 $version（必须 UTF-8 带 BOM：install.cmd 用 Windows PowerShell 5.1 读取，
#    无 BOM 会把中文按 ANSI 解码导致乱码并破坏字符串引号）
foreach ($script in 'install.ps1', 'uninstall.ps1') {
    $p = Join-Path $buildRoot $script
    if (Test-Path -LiteralPath $p) {
        $t = Get-Content -LiteralPath $p -Raw
        $t = $t -replace '\$version\s*=\s*''[^'']*''', ('$$version = ''' + $ver + '''')
        Set-Content -LiteralPath $p -Value $t -Encoding utf8BOM -NoNewline
    }
}

# 7) 产出安装包（版本 + 日期）
Add-Type -AssemblyName System.IO.Compression.FileSystem
$date = Get-Date -Format 'yyyyMMdd'
$zipName = "AutoCall-WPS-v$ver-$date.zip"
$zipPath = Join-Path $PluginRoot $zipName
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
[System.IO.Compression.ZipFile]::CreateFromDirectory($buildRoot, $zipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)

# 8) 同步“最新版”固定名副本（兼容旧链接/文档）
$fixed = Join-Path $PluginRoot 'AutoCall-WPS-正式安装包.zip'
Copy-Item -LiteralPath $zipPath -Destination $fixed -Force

Write-Host "[OK] 版本: $ver"
Write-Host "[OK] 安装包: $zipPath"
Write-Host "[OK] 最新版副本: $fixed"
