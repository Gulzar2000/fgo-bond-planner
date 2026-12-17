param([string]$Output = '')

$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$manifest = Get-Content -LiteralPath (Join-Path $project 'android/AndroidManifest.xml') -Raw
if ($manifest -notmatch 'android:versionName="([0-9]+\.[0-9]+\.[0-9]+)"') { throw 'Missing release version.' }
$version = $Matches[1]
if (!$Output) { $Output = Join-Path $project "releases/fgo-bond-planner-web-$version.zip" }
$Output = [IO.Path]::GetFullPath($Output)
$work = Join-Path $project ('.build/web-' + [Guid]::NewGuid().ToString('N'))
$source = Join-Path $work 'fgo-bond-planner-web'
[IO.Directory]::CreateDirectory($source) | Out-Null
try {
    foreach ($name in @('index.html', 'style.css', 'catalog.js', 'quest-index.js', 'quest-classes.js', 'portrait-data.js', 'engine.js',
            'data-update.js', 'app-update.js', 'app.js', 'quests.js', 'LICENSE', 'README.md', 'Open Planner.cmd',
            'Update Planner.cmd', 'Update Planner.ps1')) {
        Copy-Item -LiteralPath (Join-Path $project $name) -Destination $source
    }
    foreach ($folder in @('portraits', 'class-icons')) {
        $destination = Join-Path $source $folder
        [IO.Directory]::CreateDirectory($destination) | Out-Null
        Get-ChildItem -LiteralPath (Join-Path $project $folder) -File -Filter '*.png' |
            Where-Object { $_.Name -match '^(svt|ce|class)-[0-9]+\.png$' } |
            Copy-Item -Destination $destination
    }
    [IO.File]::WriteAllText((Join-Path $source 'version.txt'), $version)
    [IO.Directory]::CreateDirectory((Split-Path -Parent $Output)) | Out-Null
    Compress-Archive -LiteralPath $source -DestinationPath $Output -Force
    Get-Item -LiteralPath $Output | Select-Object FullName, Length
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}
