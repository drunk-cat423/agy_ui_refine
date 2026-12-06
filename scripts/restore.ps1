[CmdletBinding()]
param(
    [switch]$SkipPluginInstall,
    [switch]$DryRun,
    [string]$PowertoolsVersion = "latest"
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$ConfigsDir = Join-Path $RepoRoot "configs"

$ManifestPath = Join-Path $ConfigsDir "plugins-manifest.json"
$AgyUiPatchPath = Join-Path $ConfigsDir "agy-ui-settings.json"
$PowertoolsPatchPath = Join-Path $ConfigsDir "powertools-settings.json"
$CustomCssSourcePath = Join-Path $ConfigsDir "custom.css"

$UserHome = $env:USERPROFILE
if (-not $UserHome) {
    $UserHome = $HOME
}

$AgyConfigTarget = Join-Path $UserHome ".gemini\config\config.json"
$PowertoolsInstallReceipt = Join-Path $UserHome ".gemini\config\plugins\agy-powertools\.agy-install.json"
$PowertoolsDataDir = Join-Path $UserHome ".gemini\antigravity\plugin_data\agy-powertools"
$PowertoolsSettingsTarget = Join-Path $PowertoolsDataDir "settings.json"
$CustomCssTarget = Join-Path $PowertoolsDataDir "custom.css"

$BackupStamp = Get-Date -Format "yyyyMMdd-HHmmss"
$BackupsCreated = New-Object System.Collections.Generic.List[string]

function Write-Utf8NoBom {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content
    )
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent -Force | Out-Null
    }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

function Backup-FileIfExists {
    param(
        [Parameter(Mandatory = $true)][string]$Path
    )
    if (Test-Path $Path) {
        $backupPath = "$Path.bak.$BackupStamp"
        Copy-Item -Path $Path -Destination $backupPath -Force
        $script:BackupsCreated.Add($backupPath)
        Write-Host "[Backup] $Path -> $backupPath" -ForegroundColor DarkGray
        return $backupPath
    }
    return $null
}

function ConvertTo-OrderedMap {
    param($Value)

    if ($null -eq $Value) {
        return $null
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $map = [ordered]@{}
        foreach ($key in $Value.Keys) {
            $map[[string]$key] = ConvertTo-OrderedMap $Value[$key]
        }
        return $map
    }
    if ($Value -is [psobject] -and $Value.PSObject.Properties.Count -gt 0 -and -not ($Value -is [string]) -and -not ($Value -is [ValueType])) {
        $map = [ordered]@{}
        foreach ($prop in $Value.PSObject.Properties) {
            $map[$prop.Name] = ConvertTo-OrderedMap $prop.Value
        }
        return $map
    }
    if (($Value -is [System.Collections.IEnumerable]) -and -not ($Value -is [string])) {
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($item in $Value) {
            $list.Add((ConvertTo-OrderedMap $item))
        }
        return ,$list.ToArray()
    }
    return $Value
}

function Merge-OrderedMaps {
    param(
        [Parameter(Mandatory = $true)]$Base,
        [Parameter(Mandatory = $true)]$Patch
    )

    $result = [ordered]@{}
    foreach ($key in $Base.Keys) {
        $result[$key] = $Base[$key]
    }
    foreach ($key in $Patch.Keys) {
        $patchVal = $Patch[$key]
        if ($result.Contains($key) -and ($result[$key] -is [System.Collections.IDictionary]) -and ($patchVal -is [System.Collections.IDictionary])) {
            $result[$key] = Merge-OrderedMaps -Base $result[$key] -Patch $patchVal
        } else {
            $result[$key] = $patchVal
        }
    }
    return $result
}

function Merge-JsonFile {
    param(
        [Parameter(Mandatory = $true)][string]$TargetPath,
        [Parameter(Mandatory = $true)][string]$PatchPath,
        [switch]$IsDryRun
    )

    if (-not (Test-Path $PatchPath)) {
        throw "Patch file not found: $PatchPath"
    }

    $patchObj = Get-Content -Raw -Encoding UTF8 $PatchPath | ConvertFrom-Json
    $patchMap = ConvertTo-OrderedMap $patchObj

    if (Test-Path $TargetPath) {
        $rawTarget = Get-Content -Raw -Encoding UTF8 $TargetPath
        if ([string]::IsNullOrWhiteSpace($rawTarget)) {
            $baseMap = [ordered]@{}
        } else {
            $baseObj = $rawTarget | ConvertFrom-Json
            $baseMap = ConvertTo-OrderedMap $baseObj
        }
    } else {
        $baseMap = [ordered]@{}
    }

    $merged = Merge-OrderedMaps -Base $baseMap -Patch $patchMap
    $jsonOut = ($merged | ConvertTo-Json -Depth 16) + "`n"

    if ($IsDryRun) {
        Write-Host "[DryRun] Would deep-merge $PatchPath -> $TargetPath" -ForegroundColor Yellow
        return
    }

    Backup-FileIfExists -Path $TargetPath | Out-Null
    Write-Utf8NoBom -Path $TargetPath -Content $jsonOut
    Write-Host "[OK] Merged settings -> $TargetPath" -ForegroundColor Green
}

function Resolve-PowertoolsZipUrl {
    param(
        [Parameter(Mandatory = $true)]$PluginSpec,
        [Parameter(Mandatory = $true)][string]$RequestedVersion
    )

    $repo = $PluginSpec.repo
    $assetPattern = $PluginSpec.assetPattern
    $fallbackUrl = $PluginSpec.fallbackUrl

    if ($RequestedVersion -eq "latest") {
        $apiUrl = "https://api.github.com/repos/$repo/releases/latest"
    } else {
        $normalizedTag = "v" + ($RequestedVersion -replace '^v', '')
        $apiUrl = "https://api.github.com/repos/$repo/releases/tags/$normalizedTag"
    }

    try {
        $release = Invoke-RestMethod -Uri $apiUrl -Headers @{ "User-Agent" = "agy-ui-refine-restore" } -TimeoutSec 20
        $asset = $release.assets | Where-Object { $_.name -like $assetPattern } | Select-Object -First 1
        if ($asset -and $asset.browser_download_url) {
            return [pscustomobject]@{
                Tag = $release.tag_name
                Url = $asset.browser_download_url
                Name = $asset.name
                UsedFallback = $false
            }
        }
    } catch {
        Write-Warning "GitHub API lookup failed ($($_.Exception.Message)); falling back to tested release URL."
    }

    return [pscustomobject]@{
        Tag = "v$($PluginSpec.testedVersion)"
        Url = $fallbackUrl
        Name = (Split-Path -Leaf $fallbackUrl)
        UsedFallback = $true
    }
}

Write-Host "=== Antigravity UI & Plugin Restore (Windows) ===" -ForegroundColor Cyan

foreach ($requiredFile in @($ManifestPath, $AgyUiPatchPath, $PowertoolsPatchPath, $CustomCssSourcePath)) {
    if (-not (Test-Path $requiredFile)) {
        throw "Required repo file missing: $requiredFile"
    }
}

$manifest = Get-Content -Raw -Encoding UTF8 $ManifestPath | ConvertFrom-Json
$powertoolsSpec = $manifest.plugins | Where-Object { $_.id -eq "agy-powertools" } | Select-Object -First 1

# Step 1: Install agy-powertools
if ($SkipPluginInstall) {
    Write-Host "[Skip] Skipping agy-powertools installation (-SkipPluginInstall)" -ForegroundColor Yellow
} elseif (-not $powertoolsSpec) {
    Write-Warning "agy-powertools entry not found in plugins-manifest.json; skipping plugin install."
} else {
    $resolved = Resolve-PowertoolsZipUrl -PluginSpec $powertoolsSpec -RequestedVersion $PowertoolsVersion
    if ($DryRun) {
        Write-Host "[DryRun] Would download $($resolved.Url) ($($resolved.Tag)), extract, and run install.ps1" -ForegroundColor Yellow
    } else {
        $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("agy-powertools-restore-" + [System.Guid]::NewGuid().ToString("N").Substring(0, 8))
        New-Item -ItemType Directory -Path $tempDir -Force | Out-Null
        try {
            $zipPath = Join-Path $tempDir $resolved.Name
            $extractDir = Join-Path $tempDir "extracted"
            Write-Host "[Download] $($resolved.Url)" -ForegroundColor Cyan
            Invoke-WebRequest -Uri $resolved.Url -OutFile $zipPath -UseBasicParsing -TimeoutSec 60
            Expand-Archive -Path $zipPath -DestinationPath $extractDir -Force

            $installScript = Get-ChildItem -Path $extractDir -Filter "install.ps1" -Recurse | Select-Object -First 1
            if (-not $installScript) {
                throw "install.ps1 not found inside extracted archive: $extractDir"
            }

            Write-Host "[Install] Running $($installScript.FullName)" -ForegroundColor Cyan
            Push-Location $installScript.DirectoryName
            try {
                & powershell -NoProfile -ExecutionPolicy Bypass -File $installScript.FullName
                if ($LASTEXITCODE -ne 0) {
                    throw "agy-powertools install.ps1 exited with code $LASTEXITCODE"
                }
            } finally {
                Pop-Location
            }

            if (Test-Path $PowertoolsInstallReceipt) {
                $receipt = Get-Content -Raw -Encoding UTF8 $PowertoolsInstallReceipt | ConvertFrom-Json
                Write-Host "[OK] agy-powertools installed (version: $($receipt.version))" -ForegroundColor Green
            } else {
                Write-Warning "install.ps1 finished, but receipt was not found at $PowertoolsInstallReceipt"
            }
        } finally {
            if (Test-Path $tempDir) {
                Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

# Step 2: Merge native Antigravity UI settings
Merge-JsonFile -TargetPath $AgyConfigTarget -PatchPath $AgyUiPatchPath -IsDryRun:$DryRun

# Step 3: Merge Agy Powertools settings
Merge-JsonFile -TargetPath $PowertoolsSettingsTarget -PatchPath $PowertoolsPatchPath -IsDryRun:$DryRun

# Step 4: Copy custom.css
if ($DryRun) {
    Write-Host "[DryRun] Would copy $CustomCssSourcePath -> $CustomCssTarget" -ForegroundColor Yellow
} else {
    $cssParent = Split-Path -Parent $CustomCssTarget
    if (-not (Test-Path $cssParent)) {
        New-Item -ItemType Directory -Path $cssParent -Force | Out-Null
    }
    Backup-FileIfExists -Path $CustomCssTarget | Out-Null
    Copy-Item -Path $CustomCssSourcePath -Destination $CustomCssTarget -Force
    Write-Host "[OK] Copied custom.css -> $CustomCssTarget" -ForegroundColor Green
}

# Step 5: Summary
Write-Host ""
Write-Host "=== Restore Summary ===" -ForegroundColor Cyan
if ($DryRun) {
    Write-Host "Mode: DryRun (no local files were modified)" -ForegroundColor Yellow
} else {
    Write-Host "Mode: Applied" -ForegroundColor Green
    if ($BackupsCreated.Count -gt 0) {
        Write-Host "Backups created:"
        foreach ($b in $BackupsCreated) {
            Write-Host "  - $b"
        }
    }
}
Write-Host "Optional plugin note: Notion (antigravity-plugins-partners/plugin/notion) is NOT auto-installed; install & sign in via Antigravity Plugins Manager if needed."
Write-Host "Next step: Restart Antigravity manually after your current session finishes to ensure plugins and all UI settings load cleanly (custom.css itself hot-reloads within ~4s)."
