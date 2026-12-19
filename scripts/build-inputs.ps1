# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 JimmeYoumu
function Get-ProjectVersionInfo([string]$ProjectRoot) {
    $entry = Get-Content -LiteralPath (Join-Path $ProjectRoot 'WindowTool.ahk') -Raw
    $numeric = [regex]::Match($entry, '(?m)^;@Ahk2Exe-SetVersion (\d+\.\d+\.\d+(?:\.\d+)?)\s*$').Groups[1].Value
    $display = [regex]::Match($entry, '(?m)^;@Ahk2Exe-SetProductVersion (\d+\.\d+\.\d+(?:-(?:alpha|beta|rc)\.[1-9]\d*)?)\s*$').Groups[1].Value
    if (!$display) { $display = $numeric }
    if ($display -notmatch '^(\d+\.\d+\.\d+)(?:-(?:alpha|beta|rc)\.([1-9]\d*))?$') { throw 'Invalid release version.' }
    $expected = $Matches[1]
    $isPrerelease = $display.Contains('-')
    $fileVersion = [version]$numeric
    if ($fileVersion.ToString(3) -ne $expected) { throw 'The first three file version components must match the product version.' }
    if ($fileVersion.Revision -lt 0) { $fileVersion = [version]"$numeric.0" }
    if (($fileVersion.ToString().Split('.') | Where-Object { [int]$_ -gt 65535 })) { throw 'Windows file version component exceeds 65535.' }

    $changes = Get-Content -LiteralPath (Join-Path $ProjectRoot 'CHANGELOG.md') -Raw -Encoding utf8
    $heading = '^## (?<product>\d+\.\d+\.\d+(?:-(?:alpha|beta|rc)\.\d+)?)(?=[\s（(]|$)'
    $fileLine = '(?m)^Windows 文件版本：`(?<file>\d+\.\d+\.\d+\.\d+)`[ \t]*\r?$'
    $history = @{}
    $currentCount = 0
    $lastRevision = -1
    foreach ($section in [regex]::Split($changes, '(?m)(?=^## )')) {
        if ($section -notmatch $heading) { continue }
        $product = $Matches['product']
        if ($product.Split('-')[0] -ne $expected) { continue }
        if ($section -notmatch $fileLine) { throw "Missing Windows file version for $product." }
        $recorded = [version]$Matches['file']
        if ($recorded.ToString(3) -ne $expected) { throw "Invalid file version for $product." }
        if ($history.ContainsKey($recorded.Revision)) { throw "Duplicate Windows revision: $recorded" }
        $history[$recorded.Revision] = $product
        if ($product -eq $display) {
            $currentCount++
            if ($recorded -ne $fileVersion) { throw 'File version differs from the changelog.' }
        } else {
            $lastRevision = [Math]::Max($lastRevision, $recorded.Revision)
        }
    }
    if ($currentCount -ne 1) { throw 'Expected one changelog record for the current product and Windows file version.' }
    $nextRevision = if ($lastRevision -ge 0) { $lastRevision + 1 } elseif ($isPrerelease) { 1 } else { 0 }
    if ($fileVersion.Revision -ne $nextRevision) { throw "Expected Windows file revision $nextRevision for $display." }
    Assert-VersionSequence $history
    return [pscustomobject]@{ Product = $display; File = $fileVersion; History = $history }
}

function Assert-VersionSequence([hashtable]$History) {
    $rank = 0
    $serial = 0
    $revision = if ($History.ContainsKey(0)) { 0 } else { 1 }
    foreach ($key in ($History.Keys | Sort-Object)) {
        $product = $History[$key]
        if ($key -ne $revision) { throw "Missing Windows revision $revision before $product." }
        $revision++
        if ($rank -eq 4) { throw "Cannot build another version after stable: $product" }
        if ($product -notmatch '-') { $rank = 4; continue }
        if ($key -eq 0 -or $product -cnotmatch '-(alpha|beta|rc)\.([1-9]\d*)$') {
            throw "Invalid prerelease: $product"
        }
        $nextRank = @{alpha=1; beta=2; rc=3}[$Matches[1]]
        if ($nextRank -lt $rank) { throw "Stage regression: $product" }
        if ($nextRank -gt $rank) { $serial = 0 }
        $rank = $nextRank
        $serial++
        if ([int]$Matches[2] -ne $serial) { throw "Expected stage serial $serial for $product." }
    }
}

function Assert-NewBuild([string]$ProjectRoot, $Versions) {
    $release = Join-Path $ProjectRoot 'release'
    $base = $Versions.File.ToString(3)
    $current = $Versions.Product
    if (Test-Path -LiteralPath (Join-Path $release $current)) { throw "Output already exists: $current" }
    $pattern = '^' + [regex]::Escape($base) + '(?:-(?:alpha|beta|rc)\.\d+)?$'
    $known = @($Versions.History.Values)
    if (Test-Path -LiteralPath (Join-Path $ProjectRoot '.git')) {
        $tags = @(& git -C $ProjectRoot tag --list "v$base*")
        if ($LASTEXITCODE) { throw 'Cannot check local tags.' }
        foreach ($tag in $tags) {
            $name = $tag.Substring(1)
            if ($name -match $pattern -and ($name -eq $current -or $name -notin $known)) {
                throw "Already tagged or missing from changelog: $tag"
            }
        }
    }
    $rpd = Get-Content -LiteralPath (Join-Path $ProjectRoot 'docs/RPD.md') -Raw -Encoding utf8
    $receipts = @{}
    foreach ($line in ($rpd -split "\r?\n")) {
        if ($line -match '^\*\*本地试用交付记录.*?`([^\x60]+)`.*?([A-Fa-f0-9]{64})') {
            $name = $Matches[1]
            $receipts[$name] = $Matches[2]
            if ($name -match $pattern -and ($name -eq $current -or $name -notin $known)) {
                throw "Previously delivered or missing from changelog: $name"
            }
        }
    }
    if (!(Test-Path -LiteralPath $release)) { return }
    foreach ($dir in (Get-ChildItem -LiteralPath $release -Directory -Force)) {
        if ($dir.Name -notmatch $pattern) { continue }
        if ($dir.Name -notin $known) { throw "Unrecorded build: $($dir.Name)" }
        $exe = Join-Path $dir.FullName 'WindowTool.exe'
        $record = Get-Content -LiteralPath (Join-Path $dir.FullName 'BUILD-INPUTS.json') -Raw | ConvertFrom-Json
        $hash = (Get-FileHash -LiteralPath $exe).Hash
        if ($hash -ne $record.binarySHA256 -or ($receipts.ContainsKey($dir.Name) -and $hash -ne $receipts[$dir.Name])) {
            throw "Historical SHA256 mismatch: $($dir.Name)"
        }
    }
}

function Get-ProjectVersion([string]$ProjectRoot) {
    return (Get-ProjectVersionInfo $ProjectRoot).Product
}

function Assert-ExecutableVersion([string]$Path, $Expected) {
    $info = (Get-Item -LiteralPath $Path).VersionInfo
    $fixed = [version]::new($info.FileMajorPart, $info.FileMinorPart, $info.FileBuildPart, $info.FilePrivatePart)
    if ($info.ProductVersion -ne $Expected.Product -or $fixed -ne $Expected.File) {
        throw "Unexpected EXE versions: $($info.ProductVersion) / $fixed."
    }
}

function Get-BuildInputs([string]$ProjectRoot) {
    $paths = @(Get-ChildItem -LiteralPath $ProjectRoot -Filter '*.ahk' -File)
    $paths += @(Get-ChildItem -LiteralPath (Join-Path $ProjectRoot 'tests') -Filter '*.ahk' -File)
    $paths += @(Get-ChildItem -LiteralPath (Join-Path $ProjectRoot 'scripts') -Filter '*.ps1' -File)
    $paths += @(Get-Item -LiteralPath (Join-Path $ProjectRoot 'LICENSE'))
    $inputs = [ordered]@{}
    foreach ($file in ($paths | Sort-Object FullName)) {
        $relative = $file.FullName.Substring($ProjectRoot.TrimEnd('\').Length + 1).Replace('\', '/')
        $normalized = [IO.File]::ReadAllText($file.FullName).Replace("`r`n", "`n")
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $inputs[$relative] = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($normalized))).Replace('-', '') }
        finally { $sha.Dispose() }
    }
    $inputs['assets/WindowTool.ico'] = (Get-FileHash -LiteralPath (Join-Path $ProjectRoot 'assets\WindowTool.ico')).Hash
    return $inputs
}

function Assert-BackgroundTestSupport([string]$Path) {
    # 本项目以 /compress 0 嵌入 AHK 源码。旧版会忽略第二个参数，不能通过试运行探测。
    $image = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($Path))
    $dispatch = 'RunSelfTests\(\)\s*\{\s*global WT\s+if A_Args\.Length = 2 && A_Args\[2\] = "--background"\s+RunBackgroundTests\(\)'
    if ($image -cnotmatch $dispatch -or !$image.Contains('RunBackgroundTests() {') -or
        !$image.Contains('\tests\background-results.txt')) {
        throw 'Background tests unsupported or unverified. No executable was started. Use source tests with -Background.'
    }
}

function Assert-BuildInputs([string]$ProjectRoot, [string]$ReleaseDirectory) {
    $recordPath = Join-Path $ReleaseDirectory 'BUILD-INPUTS.json'
    if (!(Test-Path -LiteralPath $recordPath)) { throw 'Build record missing; rebuild before packaging.' }
    $record = Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json
    $current = Get-BuildInputs $ProjectRoot
    if (@($record.inputs.PSObject.Properties).Count -ne $current.Count) { throw 'Build input list changed; rebuild before packaging.' }
    foreach ($path in $current.Keys) {
        if ($record.inputs.$path -ne $current[$path]) { throw "Build input changed: $path. Rebuild before packaging." }
    }
    if ($record.binarySHA256 -ne (Get-FileHash -LiteralPath (Join-Path $ReleaseDirectory 'WindowTool.exe')).Hash) {
        throw 'Executable differs from the recorded build.'
    }
}
