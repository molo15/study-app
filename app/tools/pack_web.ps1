# pack_web.ps1 —— 把 build/web 打成可直接上传到静态托管的 zip
# 关键修复：PowerShell 的 Compress-Archive 在 zip 内用反斜杠(\)，
# Linux 后端(Netlify/Vercel/GitHub)会把它当成文件名的一部分，导致所有子目录资源 404。
# 本脚本用 .NET ZipArchive 手动写入，强制条目路径用正斜杠(/)，符合 ZIP 规范。
#
# 用法：
#   .\pack_web.ps1 -Target netlify      # base href=/，输出 study-app-netlify.zip
#   .\pack_web.ps1 -Target github       # base href=/study-app/，输出 study-app-github.zip
param(
  [ValidateSet("netlify","github")][string]$Target = "netlify",
  [string]$Src = "$PSScriptRoot\..\build\web"
)
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$Src = (Resolve-Path $Src).Path
$stage = Join-Path ([System.IO.Path]::GetDirectoryName($Src)) ("pack-" + $Target)
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null

# 复制：剔除 .gz / zip / 测试图 / 空壳 SW / last_build_id
Get-ChildItem $Src -File -Force | Where-Object {
  $_.Name -notlike "*.gz" -and $_.Name -notlike "*.zip" -and $_.Name -notlike "user_upload*" `
  -and $_.Name -ne ".last_build_id" -and $_.Name -ne "flutter_service_worker.js"
} | ForEach-Object { Copy-Item $_.FullName $stage }
foreach ($d in @("assets","canvaskit","icons")) {
  $p = Join-Path $Src $d; if (Test-Path $p) { Copy-Item $p (Join-Path $stage $d) -Recurse -Force }
}
Get-ChildItem $stage -Recurse -File -Filter "*.gz" | Remove-Item -Force

# 按目标写 base href
$base = if ($Target -eq "github") { "/study-app/" } else { "/" }
$idx = Join-Path $stage "index.html"
$html = [System.IO.File]::ReadAllText($idx)
$html = [regex]::Replace($html, '<base href="[^"]*">', "<base href=`"$base`">")
[System.IO.File]::WriteAllText($idx, $html)

# 用正斜杠打包
$zip = Join-Path (Split-Path $stage -Parent) ("study-app-" + $Target + ".zip")
if (Test-Path $zip) { Remove-Item $zip -Force }
$fs = [System.IO.File]::Open($zip,[System.IO.FileMode]::CreateNew)
$arch = New-Object System.IO.Compression.ZipArchive($fs,[System.IO.Compression.ZipArchiveMode]::Create)
$stageFull = $stage.TrimEnd('\')
$n=0
Get-ChildItem $stage -Recurse -File | ForEach-Object {
  $rel = $_.FullName.Substring($stageFull.Length+1) -replace '\\','/'
  $e = $arch.CreateEntry($rel,[System.IO.Compression.CompressionLevel]::Optimal)
  $os = $e.Open(); $b=[System.IO.File]::ReadAllBytes($_.FullName); $os.Write($b,0,$b.Length); $os.Close()
  $n++
}
$arch.Dispose(); $fs.Close()

# 校验：不得有反斜杠条目
$bad = 0
try {
  $z = [System.IO.Compression.ZipFile]::OpenRead($zip)
  $bad = @($z.Entries | Where-Object { $_.FullName -match '\\' }).Count
} finally {
  if ($z) { $z.Dispose() }
}
Write-Host ("entries={0} backslashEntries={1} (must be 0) base={2}" -f $n,$bad,$base)
Write-Host ("out: {0}  {1:N2} MB" -f $zip,((Get-Item $zip).Length/1MB))
Remove-Item $stage -Recurse -Force
if ($bad -ne 0) { Write-Error "zip still has backslash entries - do not upload"; exit 1 }
