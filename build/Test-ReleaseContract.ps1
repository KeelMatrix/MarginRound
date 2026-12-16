$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ReleaseContract.ps1')

$fence = [string][char]96 * 3
$command = 'dotnet add package KeelMatrix.MarginRound --version 0.1.0'
$readme = "## Install`n${fence}sh`n$command`n$fence"
$heading = '## [0.1.0] - 2024-02-29'
$capability = 'Rounds tables with fixed row and column totals.'
$notes = "### Added`n`n- $capability"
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
    $actual = Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $Log $Readme $Readme
    if ($actual -cne $notes) { throw 'The valid release did not produce exactly its Added notes.' }
}

foreach ($ending in @("`n", "`r`n")) {
    $log = $changelog.Replace("`n", $ending)
    $install = $readme.Replace("`n", $ending)
    Assert-Accepted $log $install
    $unrelated = "## Unreleased changes`n`n### v0.1.1 (Planned)`n`n- Draft a separate improvement for 0.1.1 and 0.1.10."
    Assert-Accepted $log.Replace('## [Unreleased]', $unrelated.Replace("`n", $ending)).Replace('2024-02-29', $today) $install
    Assert-Accepted $log ("~~~md`n## Install`nheading example`n~~~`n<!-- ## Install -->`n`n$readme`n`n## History`nOlder versions are listed in the changelog.".Replace("`n", $ending))
    $setext = $readme.Replace("## Install`n", "**Install**`n-------`n")
    $packageManager = "~~~powershell`nInstall-Package -Id KeelMatrix.MarginRound -Version 0.1.0`n~~~"
    Assert-Accepted $log ("$setext`n`n## Visual Studio`n`n$packageManager".Replace("`n", $ending))
    Assert-Accepted $log $install.Replace('dotnet add package', 'dotnet package add')
    Assert-Accepted $log $install.Replace($fence + 'sh', $fence)
    $wrappedNotes = $notes.Replace('row and column', "row and`n  **column**")
    $wrappedLog = $log.Replace($notes.Replace("`n", $ending), $wrappedNotes.Replace("`n", $ending))
    $actual = Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $wrappedLog $install $install
    if ($actual -cne $wrappedNotes) { throw 'The valid soft wrap did not preserve the source notes.' }

    foreach ($tag in @('v0.1.1', 'v00.1.0', 'v0.1.0-rc.1')) {
        Assert-Rejected { Assert-ReleaseContract $tag 'KeelMatrix.MarginRound' '0.1.0' $log $install $install } 'match the package version' $tag
    }

    $changelogCases = @(
        @{ Name = 'missing release'; Header = '## [Unreleased]'; Body = ''; Reason = 'exactly one changelog' }
        @{ Name = 'wrong version'; Header = $heading.Replace('0.1.0', '0.1.1'); Body = $notes; Reason = 'exactly one changelog' }
        @{ Name = 'duplicate release'; Header = $heading; Body = "$notes`n`n$heading`n`n$notes"; Reason = 'target version must occur only' }
        @{ Name = 'unfinalized duplicate'; Header = $heading; Body = "$notes`n`n## [0.1.0] - Planned"; Reason = 'target version must occur only' }
        @{ Name = 'planned heading'; Header = '## [0.1.0] - Planned'; Body = $notes; Reason = 'Finalize the changelog' }
        @{ Name = 'missing date'; Header = '## [0.1.0]'; Body = $notes; Reason = 'Finalize the changelog' }
        @{ Name = 'alternate target heading'; Header = '## [v0.1.0] - 2024-02-29'; Body = $notes; Reason = 'Finalize the changelog' }
        @{ Name = 'Setext target heading'; Header = "[0.1.0] - 2024-02-29`n-------------------"; Body = $notes; Reason = 'Finalize the changelog' }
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
        @{ Name = 'empty category'; Header = $heading; Body = '### Added'; Reason = 'at least one substantive item' }
        @{ Name = 'empty bullet'; Header = $heading; Body = "### Added`n`n- "; Reason = 'changelog' }
        @{ Name = 'punctuation placeholder'; Header = $heading; Body = "### Added`n`n- ..."; Reason = 'substantive items' }
        @{ Name = 'hidden bullet'; Header = $heading; Body = "### Added`n`n<!-- - Preserve totals. -->"; Reason = 'substantive item' }
        @{ Name = 'fenced bullet'; Header = $heading; Body = "### Added`n`n$fence`n- Preserve totals.`n$fence"; Reason = 'unordered list' }
        @{ Name = 'ordered list'; Header = $heading; Body = "### Added`n`n1. Preserve totals."; Reason = 'unordered list' }
        @{ Name = 'loose prose after valid notes'; Header = $heading; Body = "$notes`n`nRelease is pending publication."; Reason = 'unordered list' }
    )
    foreach ($case in $changelogCases) {
        $badLog = "# Changelog`n`n$($case.Header)`n`n$($case.Body)".Replace("`n", $ending)
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $badLog $install $install } $case.Reason $case.Name
    }
    foreach ($copy in @('TBD', 'Draft entry', 'Placeholder', 'Unreleased', 'Package not yet published',
        'Coming soon', 'None', 'N/A', 'Insert release notes here', 'Release pending publication',
        "The package is not yet`n  published", "Release is pending`n  **publication**",
        'Publication is currently pending final approval', 'Publication remains pending final approval',
        "Publication is **currently**`n  _pending final approval_", "The package is **awaiting**`n  final approval",
        "The package will`n  be published after approval", 'The package is not published', 'The package has not been released')) {
        $badLog = $log.Replace($capability, "$copy.".Replace("`n", $ending))
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $badLog $install $install } 'draft and placeholder wording' $copy
    }
    $transitions = @(
        @{ Marker = 'now'; Copy = 'The solver now accepts negative cells.' }
        @{ Marker = 'no longer'; Copy = 'The solver no longer rejects negative cells.' }
        @{ Marker = 'previously'; Copy = 'The solver previously rejected negative cells.' }
        @{ Marker = 'formerly'; Copy = 'The solver formerly rejected negative cells.' }
        @{ Marker = 'used to'; Copy = 'The solver used to reject negative cells.' }
        @{ Marker = 'fixed'; Copy = 'Fixed a bug that lost column totals.' }
        @{ Marker = 'fixed'; Copy = 'Rounds tables with fixed row totals and fixed a bug for negative cells.' }
        @{ Marker = 'fixes'; Copy = 'The solver fixes a bug that lost column totals.' }
        @{ Marker = 'corrected'; Copy = 'Corrected the sign on negative cells.' }
        @{ Marker = 'resolved'; Copy = 'Resolved the column total defect.' }
        @{ Marker = 'addressed'; Copy = 'Addressed a defect in the tie policy.' }
        @{ Marker = 'this removes'; Copy = 'This removes the earlier limit on negative cells.' }
        @{ Marker = 'this fixes'; Copy = 'This fixes the sign on negative cells.' }
        @{ Marker = 'changed from'; Copy = 'The tie policy changed from column order to row order.' }
    )
    foreach ($case in $transitions) {
        $words = $case.Marker -split ' ', 2
        $wrapped = if ($words.Count -eq 2) { "**$($words[0])**${ending}  _$($words[1])_" } else { "**$($case.Marker)**${ending}  " }
        $pattern = [regex]::new([regex]::Escape($case.Marker), 'IgnoreCase')
        foreach ($copy in @($case.Copy, $pattern.Replace($case.Copy, ('**' + $case.Marker + '**')), $pattern.Replace($case.Copy, $wrapped))) {
            $badLog = $log.Replace($capability, $copy)
            Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $badLog $install $install } 'pre-release remediation history' $copy
        }
    }
    foreach ($reference in @('0.1.0', '[0.1.0]', 'v0.1.0', '**0.1.0**', '`v0.1.0`', '[v**0.1.0**]', 'v0.1.0-rc.1')) {
        foreach ($section in @('## [Unreleased]', '## Unreleased changes', '## Roadmap')) {
            foreach ($copy in @("### $reference (Planned)", "> ### $reference", "- $reference",
                "- Release $reference will be`n  published after approval.", "$reference is pending`npublication.")) {
                $badLog = $log.Replace('## [Unreleased]', "$section`n`n$copy".Replace("`n", $ending))
                Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $badLog $install $install } 'target version must occur only' $copy
            }
        }
        $badLog = $log + "$ending- Release: $reference"
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $badLog $install $install } 'target version must occur only' $reference
    }
    $badLog = $log.Replace('## [Unreleased]', '# Unreleased changes')
    Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $badLog $install $install } 'target version must occur only' 'release heading within a level-one Unreleased section'

    $wrongVersion = $command.Replace('0.1.0', '0.1.9')
    $wrongId = $command.Replace('KeelMatrix.MarginRound', 'KeelMatrix.Other')
    $setextHistory = "## Install`n`n**History**`n-----------`n`n~~~sh`n$command`n~~~"
    $readmeCases = @(
        @{ Name = 'wrong version'; Text = $readme.Replace($command, $wrongVersion) }
        @{ Name = 'wrong package ID'; Text = $readme.Replace($command, $wrongId) }
        @{ Name = 'missing version'; Text = $readme.Replace(' --version 0.1.0', '') }
        @{ Name = 'missing Install'; Text = $readme.Replace('## Install', '## History') }
        @{ Name = 'missing command'; Text = '## Install' }
        @{ Name = 'command only in History'; Text = "## Install`n`n## History`n$command" }
        @{ Name = 'command under formatted Setext History'; Text = $setextHistory }
        @{ Name = 'command under multiline Setext section'; Text = $setextHistory.Replace('**History**', "Product`n**History**") }
        @{ Name = 'wrong command with correct History'; Text = "$($readme.Replace($command, $wrongVersion))`n`n## History`n$command" }
        @{ Name = 'conflicting versions'; Text = $readme.Replace($command, "$command`n$wrongVersion") }
        @{ Name = 'matching CLI outside Install'; Text = "$readme`n`n## History`n`n~~~sh`n$command`n~~~" }
        @{ Name = 'conflicting packages'; Text = $readme.Replace($command, "$wrongId`n$command") }
        @{ Name = 'conflicting noun-first form'; Text = $readme.Replace($command, "$command`ndotnet package add KeelMatrix.MarginRound") }
        @{ Name = 'duplicate Install'; Text = "$readme`n`nInstall`n-------`n$wrongVersion" }
        @{ Name = 'fenced heading only'; Text = "~~~~md`n$readme`n~~~~" }
        @{ Name = 'hidden command'; Text = "## Install`n<!--`n$command`n-->" }
        @{ Name = 'hidden heading'; Text = $readme.Replace('## Install', '<!-- ## Install -->') }
        @{ Name = 'HTML heading'; Text = $readme.Replace('## Install', '<h2>Install</h2>') }
        @{ Name = 'quoted Install heading'; Text = $readme.Replace('## Install', '> ## Install') }
        @{ Name = 'nested Install fence'; Text = "## Install`n`n> ~~~sh`n> $command`n> ~~~" }
        @{ Name = 'unclosed Install fence'; Text = "## Install`n`n~~~sh`n$command" }
        @{ Name = 'inline command only'; Text = '## Install' + "`n`n" + '`' + $command + '`' }
        @{ Name = 'wrapped alternate command'; Text = "$readme`n`n## Alternate`n`nTry dotnet package`nadd Other --version 0.1.9." }
        @{ Name = 'only Package Manager'; Text = "## Install`n`n$packageManager" }
        @{ Name = 'conflicting Package Manager version'; Text = "$readme`n`n$($packageManager.Replace('0.1.0', '0.1.9'))" }
        @{ Name = 'conflicting Package Manager ID in sibling'; Text = "$readme`n`n## Visual Studio`n`n$($packageManager.Replace('KeelMatrix.MarginRound', 'KeelMatrix.Other'))" }
        @{ Name = 'Package Manager in Bash'; Text = "$readme`n`n$($packageManager.Replace('powershell', 'bash'))" }
        @{ Name = 'Package Manager in unlabeled fence'; Text = "$readme`n`n$($packageManager.Replace('powershell', ''))" }
        @{ Name = 'dotnet in C# fence'; Text = $readme.Replace($fence + 'sh', $fence + 'csharp') }
        @{ Name = 'unpinned Package Manager'; Text = "$readme`n`n$($packageManager.Replace(' -Version 0.1.0', ''))" }
        @{ Name = 'alternate dotnet version'; Text = "$readme`n`n## Alternate Install`n`n~~~sh`n$wrongVersion`n~~~" }
        @{ Name = 'unsupported NuGet install'; Text = "$readme`n`n~~~sh`nnuget install KeelMatrix.MarginRound -Version 0.1.9`n~~~" }
        @{ Name = 'quoted dotnet'; Text = "$readme`n`n~~~powershell`n& 'dotnet' package add KeelMatrix.MarginRound --version 0.1.9`n~~~" }
        @{ Name = 'quoted CLI at Windows path'; Text = "$readme`n`n~~~pwsh`n& 'C:\Program Files\dotnet\dotnet.exe' add app.csproj package KeelMatrix.MarginRound --version 0.1.9`n~~~" }
        @{ Name = 'CLI at Unix path'; Text = "$readme`n`n~~~sh`n/usr/bin/dotnet add package KeelMatrix.MarginRound --version 0.1.9`n~~~" }
        @{ Name = 'unsupported path with correct version'; Text = $readme.Replace($command, "./dotnet package add KeelMatrix.MarginRound --version 0.1.0") }
        @{ Name = 'only a quoted executable'; Text = $readme.Replace($command, "& 'dotnet' add package KeelMatrix.MarginRound --version 0.1.0").Replace('```sh', '```pwsh') }
        @{ Name = 'conflicting project reference'; Text = "$readme`n`n~~~xml`n<PackageReference Include='KeelMatrix.MarginRound' Version='0.1.9' />`n~~~" }
        @{ Name = 'conflicting central pin'; Text = "$readme`n`n~~~xml`n<PackageVersion Include='KeelMatrix.MarginRound' Version='0.1.9' />`n~~~" }
        @{ Name = 'matching but unsupported central pin'; Text = "$readme`n`n~~~xml`n<PackageVersion Update='KeelMatrix.MarginRound' Version='0.1.0' />`n~~~" }
        @{ Name = 'project reference without a runnable command'; Text = "## Install`n`n~~~xml`n<PackageReference Include='KeelMatrix.MarginRound' Version='0.1.0' />`n~~~" }
        @{ Name = 'central pin in prose'; Text = "$readme`n`nUse ``<PackageVersion Update='KeelMatrix.MarginRound' Version='0.1.9' />``." }
        @{ Name = 'wrapped command in alternate fence'; Text = "$readme`n`n~~~sh`ndotnet \`nadd package KeelMatrix.Other --version 0.1.9`n~~~" }
        @{ Name = 'installer inside a shell script'; Text = "## Install`n`n~~~sh`nif false; then`n$command`nfi`n~~~" }
        @{ Name = 'new H1 ends Install'; Text = "## Install`n`n# History`n$command" }
    )
    foreach ($case in $readmeCases) {
        $bad = $case.Text.Replace("`n", $ending)
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $bad $install } 'repository README' $case.Name
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $bad } 'packed README' $case.Name
    }
    foreach ($marker in @(
        "> [!IMPORTANT]`n> This project is currently under active development and has not yet been released.",
        "> [!IMPORTANT]`n> This project is currently under`n> **active development** and has not yet`n> been released.",
        '![Status: Unreleased](https://img.shields.io/badge/Status-Unreleased-yellow)',
        '## Installation (Coming Soon)', "**Installation (Coming Soon)**`n-------------------"
    )) {
        $bad = $marker.Replace("`n", $ending) + $ending + $ending + $install
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $bad $install } 'repository README' $marker
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $bad } 'packed README' $marker
    }
}

$otherReadme = $readme.Replace('KeelMatrix.MarginRound', 'Example.Library').Replace('0.1.0', '1.2.3')
$otherLog = $changelog.Replace('0.1.0', '1.2.3')
$null = Assert-ReleaseContract 'v1.2.3' 'Example.Library' '1.2.3' $otherLog $otherReadme $otherReadme
Write-Host 'Release contract fixtures passed for the changelog and both README surfaces with LF and CRLF.'
