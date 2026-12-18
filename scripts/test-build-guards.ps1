# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 JimmeYoumu
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'build-inputs.ps1')
function Test-GuardRejection([scriptblock]$Action, [string]$Reason) {
    try { & $Action }
    catch {
        if ($_.Exception.Message -notlike "*$Reason*") { throw }
        return
    }
    throw "Did not reject: $Reason"
}
Assert-VersionSequence @{0='1.0.0'}
Assert-VersionSequence @{1='1.0.0-alpha.1'; 2='1.0.0-alpha.2'; 3='1.0.0-rc.1'; 4='1.0.0'}
Test-GuardRejection { Assert-VersionSequence @{1='1.0.0-alpha.2'} } 'stage serial'
Test-GuardRejection { Assert-VersionSequence @{1='1.0.0-alpha.1';2='1.0.0-alpha.1'} } 'stage serial'
Test-GuardRejection { Assert-VersionSequence @{1='1.0.0-beta.1';2='1.0.0-alpha.1'} } 'Stage regression'
Test-GuardRejection { Assert-VersionSequence @{1='1.0.0-alpha.1';3='1.0.0'} } 'Missing Windows revision'
Test-GuardRejection { Assert-VersionSequence @{0='1.0.0';1='1.0.0-rc.1'} } 'after stable'
$root = Join-Path (Split-Path $PSScriptRoot -Parent) ('build-check/guards-' + [guid]::NewGuid().ToString('N'))
$prior = Join-Path $root 'release/1.0.0-alpha.1'
New-Item -ItemType Directory -Path $prior,(Join-Path $root 'docs') | Out-Null
$doc = Join-Path $root 'docs/RPD.md'
$exe = Join-Path $prior 'WindowTool.exe'
$record = Join-Path $prior 'BUILD-INPUTS.json'
Set-Content -LiteralPath $exe -Value 'fixture' -Encoding ascii
$hash = (Get-FileHash $exe).Hash
@{binarySHA256=$hash} | ConvertTo-Json | Set-Content -LiteralPath $record
Set-Content -LiteralPath $doc -Encoding utf8 -Value ('**本地试用交付记录** `1.0.0-alpha.1` ' + $hash)
$v = [pscustomobject]@{Product='1.0.0-alpha.2';File=[version]'1.0.0.2';History=@{1='1.0.0-alpha.1';2='1.0.0-alpha.2'}}
Assert-NewBuild $root $v
Add-Content -LiteralPath $exe -Value 'changed'
Test-GuardRejection { Assert-NewBuild $root $v } 'SHA256 mismatch'
@{binarySHA256=(Get-FileHash $exe).Hash} | ConvertTo-Json | Set-Content -LiteralPath $record
Test-GuardRejection { Assert-NewBuild $root $v } 'SHA256 mismatch'
$v.History.Remove(1)
Test-GuardRejection { Assert-NewBuild $root $v } 'Previously delivered'
$v.Product='1.0.0-alpha.1'
Test-GuardRejection { Assert-NewBuild $root $v } 'Output already exists'
Write-Output 'PASS 12 build guard checks'
