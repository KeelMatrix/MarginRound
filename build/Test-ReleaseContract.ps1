$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ReleaseContract.ps1')

$readme = "## Install" + [char]10 + 'dotnet add package KeelMatrix.MarginRound --version 0.1.0'
$changelog = @'
# Changelog

## [Unreleased]

## [0.1.0] — 2026-01-01

- Preserve supplied row and column totals.
'@
$notes = Assert-ReleaseContract 'v0.1.0' '0.1.0' $changelog $readme $readme
if ($notes -cne '- Preserve supplied row and column totals.') { throw 'The valid release did not produce its notes.' }

function Assert-Rejected([scriptblock] $test, [string] $reason) {
    try {
        & $test | Out-Null
    } catch {
        if ($_.Exception.Message -notlike "*$reason*") { throw }
        return
    }
    throw "Expected rejection for $reason."
}

Assert-Rejected { Assert-ReleaseContract 'v0.1.1' '0.1.0' $changelog $readme $readme } 'match the package version'
Assert-Rejected { Assert-ReleaseContract 'v00.1.0' '0.1.0' $changelog $readme $readme } 'match the package version'
Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' ($changelog.Replace('[0.1.0]', '[0.1.1]')) $readme $readme } 'exactly one changelog section'
Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' ($changelog.Replace('2026-01-01', 'Planned')) $readme $readme } 'Finalize the changelog'
Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' ($changelog.Replace('2026-01-01', '2026-02-30')) $readme $readme } 'valid date'
Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $changelog $readme ($readme.Replace('0.1.0', '0.1.1')) } 'install command'
foreach ($phrase in @('now', 'no longer', 'previously', 'formerly', 'used to', 'fixed', 'fixes',
    'corrected', 'resolved', 'addressed', 'this removes', 'this fixes', 'changed from')) {
    Assert-Rejected {
        Assert-ReleaseContract 'v0.1.0' '0.1.0' ($changelog.Replace('Preserve', "$phrase preserve")) $readme $readme
    } 'without referring to earlier development changes'
}

foreach ($marker in @('This project is currently under active development', '![Status: Unreleased]', '## Installation (Coming Soon)')) {
    $unfinished = $marker + [char]10 + $readme
    Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $changelog $unfinished $readme } 'Finalize the repository'
    Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $changelog $readme $unfinished } 'Finalize the repository'
}
Write-Host 'Release contract accepts final documentation and rejects planned, mismatched and unreleased inputs.'
