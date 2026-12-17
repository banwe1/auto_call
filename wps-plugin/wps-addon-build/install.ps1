param(
    [string]$JsAddonsRoot = (Join-Path $env:APPDATA 'kingsoft\wps\jsaddons')
)
$ErrorActionPreference = 'Stop'
$name = 'autocall-wps'
$version = '1.0.0'
$folder = "${name}_${version}"
$src = Join-Path $PSScriptRoot $folder
if (-not (Test-Path -LiteralPath $src)) { throw "未找到加载项目录：$src" }

New-Item -ItemType Directory -Force -Path $JsAddonsRoot | Out-Null
$dst = Join-Path $JsAddonsRoot $folder
if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force

# 合并写 publish.xml（保留其它加载项，仅替换本加载项）
$xmlPath = Join-Path $JsAddonsRoot 'publish.xml'
if (Test-Path -LiteralPath $xmlPath) {
    $raw = Get-Content -LiteralPath $xmlPath -Raw
    if ([string]::IsNullOrWhiteSpace($raw)) { $raw = '<jsplugins></jsplugins>' }
    [xml]$doc = $raw
} else {
    [xml]$doc = '<jsplugins></jsplugins>'
}
$root = $doc.DocumentElement
foreach ($tag in @('jsplugin', 'jspluginonline')) {
    $nodes = @($root.SelectNodes($tag))
    foreach ($n in $nodes) {
        if ($n.GetAttribute('name') -eq $name) { [void]$root.RemoveChild($n) }
    }
}
$el = $doc.CreateElement('jsplugin')
$el.SetAttribute('name', $name)
$el.SetAttribute('type', 'et')
$el.SetAttribute('url', $folder)
$el.SetAttribute('version', $version)
$el.SetAttribute('enable', 'enable_dev')
$el.SetAttribute('install', 'null')
$el.SetAttribute('customDomain', '')
[void]$root.AppendChild($el)
$doc.Save($xmlPath)

Write-Host "[OK] 已安装加载项目录: $dst"
Write-Host "[OK] 已写入发布项: $xmlPath"
Write-Host "请完全关闭并重新打开 WPS 表格，顶部应出现「AutoCall」选项卡。"
