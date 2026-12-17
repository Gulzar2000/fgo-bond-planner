$ErrorActionPreference = 'Stop'
$repository = 'Gulzar2000/fgo-bond-planner'
$versionFile = Join-Path $PSScriptRoot 'version.txt'
$files = @('index.html', 'style.css', 'catalog.js', 'quest-index.js', 'quest-classes.js', 'portrait-data.js', 'engine.js',
    'data-update.js', 'app-update.js', 'app.js', 'quests.js', 'LICENSE', 'README.md', 'Open Planner.cmd',
    'Update Planner.cmd', 'Update Planner.ps1')

function Install-Release([string]$Source, [string]$Backup, [ref]$CanClean) {
    $changed = [Collections.Generic.List[string]]::new()
    try {
        # Record the installed version only after the program files have been replaced.
        foreach ($name in ($files + @('portraits', 'class-icons', 'version.txt'))) {
            $incoming = Join-Path $Source $name
            $target = Join-Path $PSScriptRoot $name
            $previous = Join-Path $Backup $name
            if (Test-Path -LiteralPath $target -PathType Container) {
                [IO.Directory]::Move($target, $previous)
                $changed.Add($name)
                [IO.Directory]::Move($incoming, $target)
            } elseif (Test-Path -LiteralPath $target -PathType Leaf) {
                [IO.File]::Replace($incoming, $target, $previous)
                $changed.Add($name)
            } else {
                Move-Item -LiteralPath $incoming -Destination $target
                $changed.Add($name)
            }
        }
    } catch {
        for ($index = $changed.Count - 1; $index -ge 0; $index--) {
            $name = $changed[$index]
            $target = Join-Path $PSScriptRoot $name
            $previous = Join-Path $Backup $name
            $discarded = Join-Path $Source $name
            if (Test-Path -LiteralPath $target) { Move-Item -LiteralPath $target -Destination $discarded }
            if (Test-Path -LiteralPath $previous) { Move-Item -LiteralPath $previous -Destination $target }
        }
        $CanClean.Value = $true
        throw
    }
}

function Update-Planner {
    if (Test-Path -LiteralPath (Join-Path $PSScriptRoot '.git')) {
        throw 'Run this updater in the extracted release ZIP. Use git pull --ff-only for a Git checkout.'
    }
    if (!(Test-Path -LiteralPath $versionFile -PathType Leaf)) { throw 'Extract the complete release ZIP first.' }

    $work = Join-Path $PSScriptRoot '.planner-update'
    $lock = $null
    $stage = $null
    $canClean = $true
    try {
        [IO.Directory]::CreateDirectory($work) | Out-Null
        $lock = [IO.File]::Open((Join-Path $work 'lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        $current = [version]([IO.File]::ReadAllText($versionFile).Trim())
        Write-Host "Checking for updates (installed: $current)..."
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $headers = @{ Accept = 'application/vnd.github+json' }
        $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$repository/releases/latest" `
            -Headers $headers -UserAgent 'FGO-Bond-Planner' -TimeoutSec 12
        if ($release.tag_name -cnotmatch '^v([0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9})$') { throw 'Unexpected release tag.' }
        $tag = $release.tag_name
        $latest = [version]$Matches[1]
        if ($latest -le $current) {
            Write-Host 'The installed version is up to date.'
            return
        }
        $assetName = "fgo-bond-planner-web-$latest.zip"
        $downloadUrl = "https://github.com/$repository/releases/download/$tag/$assetName"
        $asset = $release.assets | Where-Object { $_.name -ceq $assetName -and $_.browser_download_url -ceq $downloadUrl } | Select-Object -First 1
        if (!$asset -or $asset.digest -cnotmatch '^sha256:([a-f0-9]{64})$' -or $asset.size -le 0 -or $asset.size -gt 100MB) {
            throw 'The release has no verifiable Windows ZIP.'
        }
        $expectedHash = $Matches[1]
        $stage = Join-Path $work ([Guid]::NewGuid().ToString('N'))
        $zip = Join-Path $stage $assetName
        $extracted = Join-Path $stage 'extracted'
        $backup = Join-Path $stage 'backup'
        [IO.Directory]::CreateDirectory($backup) | Out-Null
        Write-Host "Downloading $tag..."
        Invoke-WebRequest -Uri $downloadUrl -UserAgent 'FGO-Bond-Planner' -UseBasicParsing -TimeoutSec 60 -OutFile $zip
        if ((Get-Item -LiteralPath $zip).Length -ne $asset.size -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $expectedHash) {
            throw 'The ZIP failed the size or SHA-256 check.'
        }
        Expand-Archive -LiteralPath $zip -DestinationPath $extracted
        $source = Join-Path $extracted 'fgo-bond-planner-web'
        foreach ($name in ($files + 'version.txt')) {
            if (!(Test-Path -LiteralPath (Join-Path $source $name) -PathType Leaf)) { throw "The ZIP is missing $name." }
        }
        foreach ($name in @('portraits', 'class-icons')) {
            if (!(Test-Path -LiteralPath (Join-Path $source $name) -PathType Container)) { throw "The ZIP is missing $name." }
        }
        if ([IO.File]::ReadAllText((Join-Path $source 'version.txt')).Trim() -cne $latest.ToString()) {
            throw 'The ZIP version does not match the release tag.'
        }
        $canClean = $false
        Install-Release $source $backup ([ref]$canClean)
        $canClean = $true
        Write-Host "Updated to $tag. Reopen the planner or reload its tab."
    } finally {
        if ($stage -and $canClean -and (Test-Path -LiteralPath $stage)) {
            Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
        } elseif ($stage -and !$canClean) {
            Write-Host "The update was interrupted while replacing files. Recovery files: $stage"
        }
        if ($lock) { $lock.Dispose() }
    }
}

try {
    Update-Planner
} catch {
    Write-Host "Update failed: $($_.Exception.Message)" -ForegroundColor Yellow
    if ($Host.Name -eq 'ConsoleHost' -and [Environment]::UserInteractive -and ![Console]::IsInputRedirected) {
        [void](Read-Host 'Press Enter to close')
    }
    exit 1
}
