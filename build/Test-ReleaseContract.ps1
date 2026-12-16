$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ReleaseContract.ps1')

$fence = [string][char]96 * 3
$command = 'dotnet add package KeelMatrix.MarginRound --version 0.1.0'
$readme = "## Install`n${fence}sh`n$command`n$fence"
$heading = '## [0.1.0] - 2024-02-29'
$notes = "### Added`n`n- Preserve supplied row and column totals."
$changelog = "# Changelog`n`n## [Unreleased]`n`n$heading`n`n$notes"
$today = [datetime]::UtcNow.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
$tomorrow = [datetime]::UtcNow.AddDays(1).ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)

function Assert-Rejected([scriptblock] $Test, [string] $Reason, [string] $Case) {
    try {
        & $Test | Out-Null
    } catch {
        if ($_.Exception.Message -notlike "*$Reason*") { throw "Unexpected result for $Case. $_" }
        return
    }
    throw "Expected rejection for $Case."
}

function Assert-Accepted([string] $Log, [string] $Readme) {
    $actual = Assert-ReleaseContract 'v0.1.0' '0.1.0' $Log $Readme $Readme
    if ($actual -cne $notes) { throw 'The valid release did not produce exactly its Added notes.' }
}

foreach ($ending in @("`n", "`r`n")) {
    $log = $changelog.Replace("`n", $ending)
    $install = $readme.Replace("`n", $ending)
    Assert-Accepted $log $install
    $unrelated = "## [Unreleased]`n`n### Changed`n`n- Draft a separate improvement for 0.1.1."
    Assert-Accepted $log.Replace('## [Unreleased]', $unrelated.Replace("`n", $ending)).Replace('2024-02-29', $today) $install
    Assert-Accepted $log ("~~~md`n## Install`nwrong example`n~~~`n$readme`n## History`ndotnet add package Other".Replace("`n", $ending))

    foreach ($tag in @('v0.1.1', 'v00.1.0', 'v0.1.0-rc.1')) {
        Assert-Rejected { Assert-ReleaseContract $tag '0.1.0' $log $install $install } 'match the package version' $tag
    }

    $changelogCases = @(
        @{ Name = 'missing release'; Header = '## [Unreleased]'; Body = ''; Reason = 'exactly one changelog' }
        @{ Name = 'wrong version'; Header = $heading.Replace('0.1.0', '0.1.1'); Body = $notes; Reason = 'exactly one changelog' }
        @{ Name = 'duplicate release'; Header = $heading; Body = "$notes`n`n$heading`n`n$notes"; Reason = 'exactly one' }
        @{ Name = 'unfinalized duplicate'; Header = $heading; Body = "$notes`n`n## [0.1.0] - Planned"; Reason = 'exactly one' }
        @{ Name = 'nested release'; Header = "## [Unreleased]`n`n### 0.1.0 (Planned)"; Body = $notes; Reason = 'exactly one' }
        @{ Name = 'nested stale copy'; Header = "## [Unreleased]`n`n### [0.1.0] (Draft)`n`n$heading"; Body = $notes; Reason = 'exactly one' }
        @{ Name = 'Unreleased bullet for target'; Header = "## [Unreleased]`n`n- 0.1.0 is planned.`n`n$heading"; Body = $notes; Reason = 'out of Unreleased' }
        @{ Name = 'Unreleased version bullet'; Header = "## [Unreleased]`n`n- [0.1.0]`n`n$heading"; Body = $notes; Reason = 'out of Unreleased' }
        @{ Name = 'planned heading'; Header = '## [0.1.0] - Planned'; Body = $notes; Reason = 'Finalize the changelog' }
        @{ Name = 'em dash'; Header = $heading.Replace(' - ', ' — '); Body = $notes; Reason = 'Finalize the changelog' }
        @{ Name = 'bad date shape'; Header = $heading.Replace('02-29', '2-29'); Body = $notes; Reason = 'Finalize the changelog' }
        @{ Name = 'bad leap day'; Header = $heading.Replace('2024', '2023'); Body = $notes; Reason = 'valid date' }
        @{ Name = 'year zero'; Header = $heading.Replace('2024', '0000'); Body = $notes; Reason = 'valid date' }
        @{ Name = 'future date'; Header = $heading.Replace('2024-02-29', $tomorrow); Body = $notes; Reason = 'valid date' }
        @{ Name = 'no category'; Header = $heading; Body = '- Preserve both margins.'; Reason = 'one Added section' }
        @{ Name = 'wrong category'; Header = $heading; Body = $notes.Replace('Added', 'Changed'); Reason = 'one Added section' }
        @{ Name = 'mixed categories'; Header = $heading; Body = "$notes`n`n### Security`n`n- Preserve more."; Reason = 'one Added section' }
        @{ Name = 'nested category'; Header = $heading; Body = "$notes`n`n#### Removed"; Reason = 'one Added section' }
        @{ Name = 'repeated category'; Header = $heading; Body = "$notes`n`n$notes"; Reason = 'one Added section' }
        @{ Name = 'bullet before category'; Header = $heading; Body = "- Preserve both margins.`n`n### Added"; Reason = 'one Added section' }
        @{ Name = 'empty category'; Header = $heading; Body = '### Added'; Reason = 'at least one item' }
        @{ Name = 'empty bullet'; Header = $heading; Body = "### Added`n`n- "; Reason = 'at least one item' }
        @{ Name = 'punctuation placeholder'; Header = $heading; Body = "### Added`n`n- ..."; Reason = 'at least one item' }
        @{ Name = 'hidden bullet'; Header = $heading; Body = "### Added`n`n<!-- - Preserve totals. -->"; Reason = 'at least one item' }
        @{ Name = 'fenced bullet'; Header = $heading; Body = "### Added`n`n$fence`n- Preserve totals.`n$fence"; Reason = 'at least one item' }
    )
    foreach ($case in $changelogCases) {
        $badLog = "# Changelog`n`n$($case.Header)`n`n$($case.Body)".Replace("`n", $ending)
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $badLog $install $install } $case.Reason $case.Name
    }
    foreach ($copy in @('TBD', 'Draft entry', 'Placeholder', 'Unreleased', 'Package not yet published',
        'Coming soon', 'None', 'N/A', 'Insert release notes here')) {
        $badLog = $log.Replace('- Preserve supplied row and column totals.', "- $copy.")
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $badLog $install $install } 'draft and placeholder wording' $copy
    }
    foreach ($phrase in @('now', 'no longer', 'previously', 'formerly', 'used to', 'fixed', 'fixes',
        'corrected', 'resolved', 'addressed', 'this removes', 'this fixes', 'changed from')) {
        $badLog = $log.Replace('Preserve', "$phrase preserve")
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $badLog $install $install } 'earlier development changes' $phrase
    }

    $wrongVersion = $command.Replace('0.1.0', '0.1.9')
    $wrongId = $command.Replace('KeelMatrix.MarginRound', 'KeelMatrix.Other')
    $readmeCases = @(
        @{ Name = 'wrong version'; Text = $readme.Replace($command, $wrongVersion) }
        @{ Name = 'wrong package ID'; Text = $readme.Replace($command, $wrongId) }
        @{ Name = 'missing version'; Text = $readme.Replace(' --version 0.1.0', '') }
        @{ Name = 'missing Install'; Text = $readme.Replace('## Install', '## History') }
        @{ Name = 'missing command'; Text = '## Install' }
        @{ Name = 'command only in History'; Text = "## Install`n`n## History`n$command" }
        @{ Name = 'wrong command with correct History'; Text = "$($readme.Replace($command, $wrongVersion))`n`n## History`n$command" }
        @{ Name = 'conflicting versions'; Text = $readme.Replace($command, "$command`n$wrongVersion") }
        @{ Name = 'conflicting packages'; Text = $readme.Replace($command, "$wrongId`n$command") }
        @{ Name = 'conflicting noun-first form'; Text = $readme.Replace($command, "$command`ndotnet package add KeelMatrix.MarginRound") }
        @{ Name = 'duplicate Install'; Text = "$readme`n`nInstall`n-------`n$wrongVersion" }
        @{ Name = 'fenced heading only'; Text = "~~~~md`n$readme`n~~~~" }
        @{ Name = 'hidden command'; Text = "## Install`n<!--`n$command`n-->" }
        @{ Name = 'new H1 ends Install'; Text = "## Install`n`n# History`n$command" }
    )
    foreach ($case in $readmeCases) {
        $bad = $case.Text.Replace("`n", $ending)
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $log $bad $install } 'repository README' $case.Name
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $log $install $bad } 'packed README' $case.Name
    }
    foreach ($marker in @('This project is currently under active development', '![Status: Unreleased]', '## Installation (Coming Soon)')) {
        $bad = $marker + $ending + $install
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $log $bad $install } 'repository README' $marker
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' '0.1.0' $log $install $bad } 'packed README' $marker
    }
}
Write-Host 'Release contract fixtures passed for the changelog and both README surfaces with LF and CRLF.'
