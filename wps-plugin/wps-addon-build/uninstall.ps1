param(
    [string]$JsAddonsRoot = (Join-Path $env:APPDATA 'kingsoft\wps\jsaddons')
)
$ErrorActionPreference = 'Stop'
$name = 'autocall-wps'
$version = '1.0.1'
$folder = "${name}_${version}"

# 删除所有历史版本目录（autocall-wps_*），避免升级后残留旧版本
if (Test-Path -LiteralPath $JsAddonsRoot) {
    $dirs = Get-ChildItem -LiteralPath $JsAddonsRoot -Directory -Filter "${name}_*" -ErrorAction SilentlyContinue
    foreach ($d in $dirs) {
        Remove-Item -LiteralPath $d.FullName -Recurse -Force
        Write-Host "[OK] 已删除目录: $($d.FullName)"
    }
}

$xmlPath = Join-Path $JsAddonsRoot 'publish.xml'
if (Test-Path -LiteralPath $xmlPath) {
    $raw = Get-Content -LiteralPath $xmlPath -Raw
    if (-not [string]::IsNullOrWhiteSpace($raw)) {
        [xml]$doc = $raw
        $root = $doc.DocumentElement
        $removed = $false
        foreach ($tag in @('jsplugin', 'jspluginonline')) {
            $nodes = @($root.SelectNodes($tag))
            foreach ($n in $nodes) {
                if ($n.GetAttribute('name') -eq $name) { [void]$root.RemoveChild($n); $removed = $true }
            }
        }
        if ($removed) { $doc.Save($xmlPath); Write-Host "[OK] 已从 publish.xml 移除发布项" }
    }
}
Write-Host "卸载完成，请重启 WPS。"
