param(
    [string]$Sdk = "$env:USERPROFILE\AppData\Local\Android\sdk",
    [string]$BuildTools = '36.0.0',
    [string]$Platform = 'android-35',
    [string]$Output = ''
)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$tools = Join-Path $Sdk "build-tools\$BuildTools"
$api = Join-Path $Sdk "platforms\$Platform\android.jar"
$work = Join-Path $project ('.build\android-' + [Guid]::NewGuid().ToString('N'))
$signing = Join-Path $PSScriptRoot '.signing'
$releases = Join-Path $project 'releases'

function Invoke-Native([string]$Program, [string[]]$Arguments) {
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program returned $LASTEXITCODE" }
}

if (!(Test-Path -LiteralPath $api)) { throw "Missing Android platform JAR at $api" }
New-Item -ItemType Directory -Force "$work\classes", "$work\dex", $signing, $releases | Out-Null
$passwordFile = Join-Path $signing 'password.txt'
$keyFile = Join-Path $signing 'planner.p12'
if (!(Test-Path -LiteralPath $keyFile)) {
    if (!(Test-Path -LiteralPath $passwordFile)) {
        [IO.File]::WriteAllText($passwordFile, [Guid]::NewGuid().ToString('N'))
    }
    Invoke-Native 'keytool.exe' @('-genkeypair', '-alias', 'bond-planner', '-keyalg', 'RSA', '-keysize', '2048',
        '-storetype', 'PKCS12', '-keystore', $keyFile, '-storepass:file', $passwordFile,
        '-dname', 'CN=FGO Bond Planner', '-validity', '10000')
}

Invoke-Native "$tools\aapt2.exe" @('compile', '--dir', "$PSScriptRoot\res", '-o', "$work\resources.zip")
Invoke-Native "$tools\aapt2.exe" @('link', '-I', $api, '--manifest', "$PSScriptRoot\AndroidManifest.xml",
    '-o', "$work\base.apk", "$work\resources.zip")
Invoke-Native 'javac.exe' @('--release', '8', '-classpath', $api, '-encoding', 'UTF-8', '-d', "$work\classes",
    "$PSScriptRoot\PlannerActivity.java", "$PSScriptRoot\AppUpdater.java", "$PSScriptRoot\UpdateApkProvider.java")
Invoke-Native 'jar.exe' @('--create', '--file', "$work\classes.jar", '-C', "$work\classes", '.')
Invoke-Native "$tools\d8.bat" @('--release', '--lib', $api, '--min-api', '26', '--output', "$work\dex", "$work\classes.jar")

$archive = [IO.Compression.ZipFile]::Open("$work\base.apk", [IO.Compression.ZipArchiveMode]::Update)
try {
    $compression = [IO.Compression.CompressionLevel]::Optimal
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, "$work\dex\classes.dex", 'classes.dex', $compression) | Out-Null
    foreach ($file in @('index.html','style.css','catalog.js','quest-index.js','quest-classes.js','engine.js','data-update.js','app-update.js','app.js','quests.js','LICENSE')) {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, (Join-Path $project $file), "assets/$file", $compression) | Out-Null
    }
    foreach ($portrait in Get-ChildItem -LiteralPath (Join-Path $project 'portraits') -File -Filter '*.png') {
        if ($portrait.Name -match '^(svt|ce)-[0-9]+\.png$') {
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $portrait.FullName, "assets/portraits/$($portrait.Name)", $compression) | Out-Null
        }
    }
    foreach ($icon in Get-ChildItem -LiteralPath (Join-Path $project 'class-icons') -File -Filter 'class-*.png') {
        if ($icon.Name -match '^class-[0-9]+\.png$') {
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $icon.FullName, "assets/class-icons/$($icon.Name)", $compression) | Out-Null
        }
    }
} finally {
    $archive.Dispose()
}

Invoke-Native "$tools\zipalign.exe" @('-P', '16', '-f', '4', "$work\base.apk", "$work\aligned.apk")
Invoke-Native "$tools\apksigner.bat" @('sign', '--ks', $keyFile, '--ks-key-alias', 'bond-planner',
    '--ks-pass', "file:$passwordFile", '--v4-signing-enabled', 'false', '--out', "$work\signed.apk", "$work\aligned.apk")
Invoke-Native "$tools\apksigner.bat" @('verify', '--verbose', "$work\signed.apk")
$result = if ($Output) { [IO.Path]::GetFullPath($Output) } else { Join-Path $releases 'fgo-bond-planner.apk' }
Copy-Item -LiteralPath "$work\signed.apk" -Destination $result -Force
Get-Item -LiteralPath $result | Select-Object FullName,Length
