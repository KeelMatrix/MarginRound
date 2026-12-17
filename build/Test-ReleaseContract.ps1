$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ReleaseContract.ps1')

$fence = [string][char]96 * 3
$command = 'dotnet add package KeelMatrix.MarginRound --version 0.1.0'
$firstExample = "${fence}csharp`nConsole.WriteLine(1);`n$fence"
$readme = "## Install`n${fence}sh`n$command`n$fence`n`n## Usage`n`n$firstExample`n`n" +
    "$($firstExample.Replace('(1)', '(2)'))`n`n$($firstExample.Replace('(1)', '(3)'))"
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

    # Each adjacent declaration keeps its own scope. A candidate separator only
    # ends the package claim when the following subject has a complete predicate.
    $scoped = 'The package is unavailable for Native AOT'
    $sourceBuild = 'the source build ran on Linux'
    $incompleteBuild = 'the build requirements for Linux'
    $clauseCases = [ordered]@{
        "$scoped and $sourceBuild." = $true
        "$scoped and $incompleteBuild." = $false
        "$scoped, $sourceBuild." = $true
        "$scoped, $incompleteBuild." = $false
        "${scoped}: $sourceBuild." = $true
        "${scoped}: the build options for Linux." = $false
        "$scoped — $sourceBuild." = $true
        "$scoped — $incompleteBuild." = $false
        "$scoped ($sourceBuild)." = $true
        "$scoped ($incompleteBuild)." = $false
        "$scoped — the source build runs on Linux." = $true
        "$scoped, and the source build still works on Linux." = $true
        "$scoped (the source build still works on Linux)." = $true
        "$scoped — the source build still works on Linux." = $true
        "$scoped and the source builds work on Linux." = $true
        "$scoped and MarginRound works on Linux." = $true
        "$scoped and publication of the source builds follows tomorrow." = $true
        "$scoped and the source build depends on Linux." = $true
        "$scoped and the source build depends on." = $false
        "$scoped and the source build work for Linux." = $false
        "$scoped and the source build works on." = $false
        "$scoped — use the source checkout." = $true
        "$scoped — use." = $false
        "$scoped (see the build guide)." = $true
        "$scoped (see)." = $false
        "${scoped}: the Linux (x64) build doesn't run on Windows." = $true
        "$scoped, and the Linux (x64) build still does not run on Windows." = $true
        "$scoped (the Linux (x64) build does not run on Windows)." = $true
        "$scoped and the build still doesn't." = $false
        "$scoped and the build options are." = $false
        "$scoped — still works on Linux." = $false
        # Only explicit joins can carry a prefix across a colon or dash.
        'On any platform: for Native AOT, the package is unavailable.' = $false
        'For Native AOT: on any platform, the package is unavailable.' = $false
        'For Native AOT: for trimming, the package is unavailable.' = $false
        'For Native AOT: and, for trimming, the package is unavailable.' = $false
        'For Native AOT — on any platform, the package is unavailable.' = $false
        '(On any platform): for Native AOT, the package is unavailable.' = $false
        'For Native AOT: (on any platform), the package is unavailable.' = $false
        'For Native AOT: and for trimming, the package is unavailable.' = $true
        'For Native AOT — or for trimming, the package is unavailable.' = $true
        'From NuGet, for Native AOT until tomorrow: the package is unavailable.' = $true
        # The limit before a coordinated declaration belongs to the package. A
        # limit introducing a distinct declaration or instruction belongs there.
        'The package is unavailable, for Native AOT, and the build completes tomorrow.' = $true
        'The package is unavailable, for Native AOT, and the source build works on Linux.' = $true
        'The package is unavailable, for Native AOT: and the build completes tomorrow.' = $true
        'The package is unavailable, for Native AOT — and the build completes tomorrow.' = $true
        'The package is unavailable, (for Native AOT), (the build completes tomorrow).' = $true
        'The package is unavailable, and for trimming, the build completes tomorrow.' = $false
        'For trimming, the build completes tomorrow, and the package is unavailable.' = $false
        'The package is unavailable — for Native AOT, use the source checkout.' = $false
        'For Native AOT, use the source checkout — the package is unavailable.' = $false
    }
    foreach ($case in $clauseCases.GetEnumerator()) {
        $variant = "$($case.Key)$ending$ending$install"
        if ($case.Value) {
            foreach ($notesFromReadmes in @(
                (Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $variant $install),
                (Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $variant)
            )) {
                if ($notesFromReadmes -cne $notes) { throw "Expected Added notes for '$($case.Key)'." }
            }
        } else {
            $rewrite = 'README before tagging. Remove pending release wording or rewrite the status statement'
            Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $variant $install } "Finalize the repository $rewrite" $case.Key
            Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $variant } "Finalize the packed $rewrite" $case.Key
        }
    }
    $unrelated = "## Unreleased changes`n`n### v0.1.1 (Planned)`n`n- Draft a separate improvement for 0.1.1 and 0.1.10."
    Assert-Accepted $log.Replace('## [Unreleased]', $unrelated.Replace("`n", $ending)).Replace('2024-02-29', $today) $install
    $commentExample = "~~~csharp`n// ## Install`nusing System;`n~~~"
    Assert-Accepted $log (("<!-- ## Install -->`n`n" + $readme.Replace($firstExample, $commentExample)).Replace("`n", $ending))
    $setext = $readme.Replace("## Install`n", "**Install**`n-------`n")
    $packageManager = "~~~powershell`nInstall-Package -Id KeelMatrix.MarginRound -Version 0.1.0`n~~~"
    Assert-Accepted $log ("$setext`n`n## Visual Studio`n`n$packageManager".Replace("`n", $ending))
    Assert-Accepted $log $install.Replace('dotnet add package', 'dotnet package add')
    Assert-Accepted $log $install.Replace($fence + 'sh', $fence)
    $wrappedNotes = $notes.Replace('row and column', "row and`n  **column**")
    $wrappedLog = $log.Replace($notes.Replace("`n", $ending), $wrappedNotes.Replace("`n", $ending))
    $actual = Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $wrappedLog $install $install
    if ($actual -cne $wrappedNotes) { throw 'The valid soft wrap did not preserve the source notes.' }

    $href = 'https://example.com/bounds'
    $definition = "[bounds]: $href"
    $linkedNotes = "$notes`n- Read the [input`n  bounds]($href)."
    $linkedLog = $changelog.Replace($notes, "$linkedNotes`n`n$definition").Replace("`n", $ending)
    $actual = Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $linkedLog $install $install
    $expectedHref = 'href="' + $href + '"'
    if ($actual -cne $linkedNotes -or -not (ConvertFrom-Markdown -InputObject $actual).Html.Contains($expectedHref)) {
        throw 'The inline link must keep its destination in the extracted notes.'
    }
    foreach ($link in @('[input bounds][bounds]', "[input`n  bounds][bounds]", '[bounds][]', '[bounds]')) {
        $referenceLog = "$changelog`n- Read the $link."
        foreach ($source in @("$referenceLog`n`n$definition", $referenceLog.Replace('## [Unreleased]', "## [Unreleased]`n`n$definition"))) {
            $referenceLogWithEnding = $source.Replace("`n", $ending)
            Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $referenceLogWithEnding $install $install } 'self-contained' $link
        }
    }
    foreach ($link in @('[input bounds](README.md#bounds)', '[input bounds](#bounds)', "![input bounds]($href)")) {
        $nonPortable = "$changelog`n- Read the $link.".Replace("`n", $ending)
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $nonPortable $install $install } 'self-contained' $link
    }
    $linkedHeading = ($changelog.Replace('### Added', '### [Added][bounds]') + "`n`n$definition").Replace("`n", $ending)
    Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $linkedHeading $install $install } 'one Added section' 'reference link in the Added heading'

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
        "The package will`n  be published after approval", 'The package is not published', 'The package has not been released',
        'Publication awaits approval', "Publication **awaits**`n  approval",
        'This version still needs approval before it can be published', "This version still needs **approval**`n  before it can be published",
        'The package will ship after approval', "The package will`n  **ship** next week",
        'No release date has been set', "No`n  **date** has been set", 'This version must still be approved')) {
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
    $stable = '![stable](https://img.shields.io/badge/release-stable-green)'
    $compatibility = 'The package is available on NuGet.org and the build is awaiting approval. ' +
        'The package is not yet available on unsupported platforms. ' +
        'The package is not currently available for Native AOT. ' +
        'The package is currently not available from NuGet for Native AOT. ' +
        "The package still isn't available to install on unsupported platforms. " +
        'Publication of the package succeeded. The next build is pending. ' +
        'If tie behavior changes in a future release, the changelog will describe the compatibility impact.'
    $stableQuery = '[![Current status](https://img.shields.io/static/v1?message=Stable&label=Release&color=green)](https://example.com)'
    $buildBadge = '![Build](https://img.shields.io/static/v1?label=Build&message=Pending&color=yellow)'
    Assert-Accepted $log ("$stable $stableQuery $buildBadge`n`n$compatibility`n`n$readme".Replace("`n", $ending))
    foreach ($copy in @(
        'On unsupported platforms, the package is not available from NuGet yet.',
        'For Native AOT until .NET 11, the package is unavailable.',
        'For Native AOT until runtime support is added, the package is unavailable.',
        'Until next week for Native AOT, the package is unavailable.',
        "(When using **Native AOT**), the package isn't available until next week.",
        'The build passed — on Linux, the package is unavailable until tomorrow.',
        'The build passed, and on Linux, the package is unavailable until tomorrow.',
        'Publication of the package is scheduled to begin on Linux next week.',
        'The package is not yet published on unsupported platforms.',
        'The package is not available for Native AOT until the build on Linux completes.',
        'The package is unavailable for Native AOT (until the Linux build finishes).',
        'The package is unavailable on Linux — use the source checkout.',
        'The package is unavailable on Linux (use the source checkout).',
        'The package is unavailable (for Native AOT): use the source checkout.',
        'The package is unavailable on Linux, and on Windows the package is unavailable until tomorrow.',
        'The package is not available until .NET 11 when using Native AOT.',
        "The package is not available until .NET 11`nwhen using **Native AOT**.",
        'The package is not available for Native AOT until .NET 11.',
        'The package is not available until .NET 11 (for Native AOT).',
        'The package is not available until .NET 11 (Native AOT only).',
        'The package is not available until next week on unsupported platforms.',
        'The package is not available from NuGet, for Native AOT until runtime support is added.',
        'The package is not available from NuGet and for installation on unsupported platforms.',
        'For Native AOT: the package is not available from NuGet yet.',
        'For Native AOT, after next week, the package is unavailable.',
        'For Native AOT or for trimming, the package is unavailable.',
        'The package is not available for Native AOT or for trimming.',
        'The package is not available (for Native AOT or for trimming).',
        'The package is unavailable for Native AOT and is not available on unsupported platforms.',
        "The package is unavailable for **Native AOT**,`nbut not available on Linux.",
        'The package is unavailable for Native AOT. The package is not available on Windows.',
        'The package is unavailable for Native AOT but the package is not available for trimming.',
        'The source build for Linux is not yet published.',
        'The source build for Linux has not yet been released.',
        'The source build for .NET 8 is not published yet.',
        'The source build for .NET 11 has not yet been released.',
        'The `.NET 8` source build has not yet been released.',
        'The .NET 11 source build of the package has not yet been released.',
        'The source build for `.NET 11` of the package has not yet been released.',
        'The source build for Linux (x64) is not published yet.',
        'The source build for Windows and Linux has not yet been released.',
        'The Windows and Linux (x64) source build is not published yet.',
        'Publication of the source build for Windows and Linux (x64) is pending.',
        'The source build for .NET 11 of KeelMatrix.MarginRound was published yesterday.',
        'The source build with the NuGet package is not published yet.',
        'Publication of the troubleshooting guide about the NuGet package is pending.',
        'The troubleshooting guide is not published yet.',
        'The troubleshooting guide is unpublished.',
        'The source build for Linux was published yesterday. The next Linux build is scheduled for next week.',
        'The package is unavailable for Native AOT and the source build for Linux is not yet published.',
        'The package is unavailable for Native AOT or the source build for Linux is not yet published.',
        'For Native AOT, the package is unavailable (use the source checkout).',
        'Publication is scheduled on Linux and is planned on Windows.',
        'The package is unavailable for Native AOT: the troubleshooting guide is not yet published.',
        'The package is unavailable for Native AOT — the source build of the package has not yet been released.',
        'The package is unavailable for Native AOT - the source build for .NET 11 has not yet been released.',
        'The package is available — on Linux, the package is unavailable.',
        'The package is unavailable for Native AOT - on Linux, the package is unavailable.',
        'The package is unavailable for Native AOT: on Linux, the package is unavailable.',
        'The package is unavailable for Native AOT — on Linux, use the source checkout.',
        'The package is unavailable for Native AOT (the source build for Linux (x64) has not yet been released).',
        'The package is unavailable for Native AOT, and publication of the guide for KeelMatrix.MarginRound is pending.',
        'The package is unavailable for Native AOT — the package is unavailable on Windows.',
        'The package is unavailable for Native AOT: use the source checkout.',
        'The package is unavailable for Native AOT — and for trimming.',
        'The package is unavailable for Native AOT: or for trimming.',
        'The package is unavailable for Native AOT - and the source build is not published yet.',
        'The package is unavailable for Native AOT: and use the source checkout.',
        'The package is unavailable for Native AOT, and the source build works on Linux.',
        'The package is unavailable for Native AOT and the build completes tomorrow.',
        'The package is unavailable for Native AOT - a separate build completes tomorrow.',
        'The package is unavailable for Native AOT: the build completes tomorrow.',
        'The package is unavailable for Native AOT (the build completes tomorrow).',
        'The package is unavailable for Native AOT — (the build completes tomorrow).',
        'The package is unavailable for Native AOT: and (use the source checkout).',
        'The package is unavailable for Native AOT — the Linux (x64) build works on Windows.',
        'The package is unavailable for Native AOT, and the build for Linux works on Windows.',
        'The package is unavailable for Native AOT, and the build for Linux fails.',
        'The package is unavailable for Native AOT: the build for the package completed yesterday.',
        'The package is unavailable for Native AOT: the build for the package fails.',
        'The package is unavailable for Native AOT (the build will finish tomorrow).',
        'The Linux (x64) source build for MarginRound has not yet been released.',
        'The Linux (x64) source build for MarginRound is not published yet.',
        'The source build (x64) for Linux is not published yet.',
        'The `.NET 11` (arm64) source build of the package is not published yet.',
        'The source build for .NET 11 (arm64) is not published yet.',
        'Publication of the Linux (x64) source build for the NuGet package is pending.',
        'Publication of the Windows and .NET 11 (arm64) guide for MarginRound is pending.',
        'The package is unavailable for Native AOT (the Linux (x64) source build is not published yet).',
        'The package is unavailable for Native AOT and for trimming.',
        'The package is unavailable for Native AOT, for trimming.',
        'The package is unavailable (for Native AOT and for trimming).',
        'For Native AOT and for trimming: the package is unavailable.',
        'For Native AOT, for trimming, the package is unavailable.',
        'For Native AOT: the package is unavailable, and for trimming, the package is not available from NuGet.',
        'The package is unavailable for Native AOT, and on NuGet, and after next week.',
        'The troubleshooting guide for KeelMatrix.MarginRound is not published yet.',
        'The troubleshooting guide for MarginRound is not published yet.',
        'The source build of the package has not yet been released.',
        'A separate Linux source build of the package is not yet published.',
        'The troubleshooting guide publication is pending.',
        'Publication of the troubleshooting guide for the package is pending.',
        'The source build of the package was published yesterday.',
        'The troubleshooting guide for the package was not published yesterday.',
        'The package is available, and the source build of the package is not yet published.',
        'The package is available (the troubleshooting guide for KeelMatrix.MarginRound is not published yet).',
        'The source build of the package is not yet published, but the package is unavailable on Linux.'
    )) {
        $variant = "$copy`n`n$readme".Replace("`n", $ending)
        try {
            Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $variant $install | Out-Null
            Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $variant | Out-Null
        } catch {
            throw "Expected acceptance for '$copy'. $_"
        }
    }
    $conditionalExample = "~~~csharp`n#if NET8_0`nusing KeelMatrix.MarginRound;`n#endif`n~~~"
    Assert-Accepted $log ($readme.Replace($firstExample, $conditionalExample).Replace("`n", $ending))
    $importedSource = "  using System; // Required for Console`n`tusing KeelMatrix.MarginRound;`nConsole.WriteLine(1);"
    $importedReadme = $readme.Replace($firstExample, "~~~csharp`n$importedSource`n~~~")
    $alternateReadme = $importedReadme.Replace('~~~', $fence + [char]96).Replace("`n", $ending)
    $sources = @(Get-MatchingReadmeExamples $alternateReadme $importedReadme 'KeelMatrix.MarginRound' '0.1.0')
    if ($sources[0] -cne $importedSource) { throw 'README extraction changed the C# import indentation or comment.' }
    $spacedImports = $importedSource.Replace("`tusing ", "  using ") + "`n// Keep`ttabs inside source lines."
    $spacedReadme = $readme.Replace($firstExample, "~~~csharp`n$spacedImports`n~~~")
    $indentedImports = '   ' + "~~~~csharp`n$spacedImports".Replace("`n", "`n   ") + "`n~~~~"
    $alternateReadme = $readme.Replace($firstExample, "Run this example.`n`n$indentedImports").Replace("`n", $ending)
    $sources = @(Get-MatchingReadmeExamples $spacedReadme $alternateReadme 'KeelMatrix.MarginRound' '0.1.0')
    if ($sources[0] -cne $spacedImports) { throw 'An indented fence changed the C# import indentation or comment.' }

    foreach ($replacement in @(
        $firstExample.Replace($fence, '~~~'),
        $firstExample.Replace($fence, $fence + [char]96),
        ('   ' + $firstExample.Replace("`n", "`n   ")),
        "Run this example.`n`n   ~~~~csharp`n   Console.WriteLine(1);`n   ~~~~",
        "Run this example.`n   ~~~~csharp`nConsole.WriteLine(1);`n~~~~",
        "Run this example.`n~~~csharp`nConsole.WriteLine(1);`n   ~~~~",
        "Run this example.`n ~~~csharp`n Console.WriteLine(1);`n  ~~~",
        "Run this example.`n`n  ${fence}csharp`n  Console.WriteLine(1);`n$fence"
    )) {
        $variant = $readme.Replace($firstExample, $replacement).Replace("`n", $ending)
        Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $variant | Out-Null
        Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $variant $install | Out-Null
        foreach ($examples in @(
            ,@(Get-MatchingReadmeExamples $variant $readme 'KeelMatrix.MarginRound' '0.1.0')
            ,@(Get-MatchingReadmeExamples $readme $variant 'KeelMatrix.MarginRound' '0.1.0')
        )) {
            if ($examples.Count -ne 3 -or ($examples -join '|') -cne 'Console.WriteLine(1);|Console.WriteLine(2);|Console.WriteLine(3);') {
                throw 'README extraction must preserve the three examples and their order across fence formats and line endings.'
            }
        }
    }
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
        @{ Name = 'install fence with arguments'; Text = $readme.Replace($fence + 'sh', $fence + 'sh extra') }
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
        @{ Name = 'file-based package declaration'; Text = "$readme`n`n~~~csharp`n#:package KeelMatrix.MarginRound@0.1.9`n~~~" }
        @{ Name = 'matching file-based declaration'; Text = "$readme`n`n~~~csharp`n  #:package KeelMatrix.MarginRound@0.1.0`n~~~" }
        @{ Name = 'file-based declaration without version'; Text = "$readme`n`n~~~cs`n#:package KeelMatrix.MarginRound`n~~~" }
        @{ Name = 'file-based declaration in inline code'; Text = "$readme`n`nUse ``#:package KeelMatrix.MarginRound@0.1.9``." }
        @{ Name = 'NuGet script reference'; Text = "$readme`n`n~~~csharp`n#r `"nuget: KeelMatrix.MarginRound, 0.1.9`"`n~~~" }
        @{ Name = 'package declaration in an indented block'; Text = "$readme`n`n    #:package KeelMatrix.MarginRound@0.1.9" }
        @{ Name = 'project reference in a C# fence'; Text = "$readme`n`n~~~csharp`n<PackageReference Include='KeelMatrix.MarginRound' Version='0.1.9' />`n~~~" }
        @{ Name = 'unsupported command fence'; Text = "$readme`n`n~~~ruby`nexample`n~~~" }
        @{ Name = 'unsupported second shell command'; Text = "$readme`n`n~~~sh`nother-tool install KeelMatrix.MarginRound 0.1.9`n~~~" }
        @{ Name = 'unclosed usage fence'; Text = "$readme`n`n## Usage`n`n~~~csharp`nusing System;" }
        @{ Name = 'nested usage fence'; Text = "$readme`n`n> ~~~csharp`n> using System;`n> ~~~" }
        @{ Name = 'list-nested usage fence'; Text = "$readme`n`n- Run:`n`n  ~~~~csharp`n  using System;`n  ~~~~" }
        @{ Name = 'too-short usage closer'; Text = "$readme`n`n   ~~~~csharp`n   using System;`n   ~~~" }
        @{ Name = 'different usage closer'; Text = "$readme`n`n   ~~~~csharp`n   using System;`n   $fence" }
        @{ Name = 'missing example'; Text = $readme.Replace($firstExample, '') }
        @{ Name = 'extra example'; Text = "$readme`n`n$firstExample" }
        @{ Name = 'empty example'; Text = $readme.Replace('Console.WriteLine(1);', '') }
        @{ Name = 'example with fence arguments'; Text = $readme.Replace($firstExample, $firstExample.Replace('csharp', 'csharp title')) }
        @{ Name = 'indented code without a Markdown fence'; Text = $readme.Replace($firstExample, '    Console.WriteLine(1);') }
        @{ Name = 'wrapped command in alternate fence'; Text = "$readme`n`n~~~sh`ndotnet \`nadd package KeelMatrix.Other --version 0.1.9`n~~~" }
        @{ Name = 'installer inside a shell script'; Text = "## Install`n`n~~~sh`nif false; then`n$command`nfi`n~~~" }
        @{ Name = 'new H1 ends Install'; Text = "## Install`n`n# History`n$command" }
    )
    foreach ($case in $readmeCases) {
        $bad = $case.Text.Replace("`n", $ending)
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $bad $install } 'repository README' $case.Name
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $bad } 'packed README' $case.Name
    }
    $differentCode = $install.Replace('Console.WriteLine(1);', 'Console.WriteLine(4);')
    Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $differentCode $install } 'example 1 differs' 'different repository code'
    Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $differentCode } 'example 1 differs' 'different packed code'
    Assert-Rejected { Get-MatchingReadmeExamples $install $differentCode 'KeelMatrix.MarginRound' '0.1.0' } 'example 1 differs' 'different consumer code'

    foreach ($version in @('', '0.1.0', '0.1.9')) {
        $reference = '#r "nuget: KeelMatrix.MarginRound'
        $directive = '#:package KeelMatrix.MarginRound'
        if ($version) {
            $reference += ", $version"
            $directive += "@$version"
        }
        $reference += '"'
        foreach ($declaration in @($reference, $directive)) {
            foreach ($invalid in @(
                "`n`n$declaration",
                "`n`nTry $declaration in a notebook.",
                "`n`nTry ``$declaration`` in a notebook.",
                "`n`n${fence}csharp`n$declaration`n$fence"
            )) {
                $bad = $install + $invalid.Replace("`n", $ending)
                $diagnostic = if ($invalid.Contains("${fence}csharp")) { 'omit package declarations' } else { 'install commands in supported fences' }
                Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $bad $install } "repository README*$diagnostic" $declaration
                Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $bad } "packed README*$diagnostic" $declaration
            }
        }
    }
    $warning = "> [!IMPORTANT]`n> This project is currently under active development and has not yet`n" +
        "> been released. The NuGet package is not available at this time.`n" +
        '> Installation instructions are provided in anticipation of the first public release.'
    $development = "$warning`n`n![Status: Unreleased](https://img.shields.io/badge/Status-Unreleased-yellow)`n`n" +
        $readme.Replace('## Install', '## Installation (Coming Soon)')
    Get-MatchingReadmeExamples $development.Replace("`n", $ending) $install 'KeelMatrix.MarginRound' '0.1.0' | Out-Null
    foreach ($marker in @(
        $warning,
        'This project is currently under active development.',
        'The NuGet package is not available at this time.',
        "> [!IMPORTANT]`n> Installation instructions are provided **in anticipation**`n> of the first public release.",
        'Installation instructions are provided in anticipation of the first public release.',
        "> [!IMPORTANT]`n> This project is currently under active development and has not yet been released.",
        "> [!IMPORTANT]`n> This project is currently under`n> **active development** and has not yet`n> been released.",
        '![Status: Unreleased](https://img.shields.io/badge/Status-Unreleased-yellow)',
        '![Current status](https://img.shields.io/badge/release-unreleased-yellow)',
        '![Unreleased](https://example.com/status-yellow.svg)',
        '[![Current build](https://img.shields.io/badge/release-%75nreleased-yellow)](https://example.com)',
        "![Status]`n`n[Status]: https://img.shields.io/badge/Release-Coming%20Soon-yellow",
        '> The package is **not yet available**.',
        "> [!IMPORTANT]`n> This package is **awaiting** publication.",
        "The package will be`n**published** after approval.",
        'The package will be available on NuGet next week.',
        'This package is awaiting final approval before publication.',
        'The package is pending publication.',
        'The initial publication is currently pending final approval.',
        'Publication **awaits** approval.',
        'Publication is scheduled for next week.',
        "The first release is **scheduled**`nfor next week.",
        "Publication of the package is **scheduled for**`nnext week.",
        'Initial publication of the NuGet package is currently planned.',
        'The NuGet package has yet to be published.',
        "> [!IMPORTANT]`n> The NuGet package has **yet to be**`n> published.",
        "MarginRound hasn't yet been released.",
        "The NuGet package isn’t available yet.",
        "The NuGet package isn’t **currently** available on NuGet.",
        "> [!IMPORTANT]`n> The NuGet package isn’t **currently**`n> available from NuGet.",
        "The NuGet package isn’t **currently** available from NuGet.org.",
        "The package still isn't available on NuGet.",
        'MarginRound is currently not available on NuGet.',
        'The NuGet package is **currently not** available for installation.',
        'The NuGet package is not currently available for installation.',
        "The package isn't available on NuGet yet.",
        'The package is not yet available on NuGet.',
        "The package isn't available to install yet.",
        "The package isn't yet available on NuGet.",
        'KeelMatrix.MarginRound is unavailable.',
        'The package is not available (yet).',
        'The package is not available (from NuGet.org).',
        'The package is not available from NuGet or for installation.',
        "The package is **not available** from [NuGet.org](https://www.nuget.org/)`nand for installation.",
        'The package is not available, so use the source checkout.',
        'The package is not available, so use the source checkout for Native AOT.',
        'The package is not available, use the source checkout for Native AOT.',
        'The package is not available and the sample for Native AOT is ready.',
        'The package is not available. For Native AOT, use the source checkout.',
        'The package is unavailable, and for Native AOT use the source checkout.',
        'The package is unavailable (for Native AOT, use the source checkout).',
        'The package is unavailable, for Native AOT use the source checkout.',
        "The package is not available from [NuGet.org](https://www.nuget.org/), and`non **unsupported platforms** use the source checkout.",
        'The package is not available on NuGet — use the source checkout for Native AOT.',
        'The package is not available on NuGet: use the source checkout for Native AOT.',
        'The package is not available yet — the source example runs on Linux.',
        'The package is unavailable; for Native AOT use the source checkout.',
        'The package is unavailable, for Native AOT, use the source checkout.',
        'The package is unavailable, for Native AOT: use the source checkout.',
        'The package is unavailable, for Native AOT after next week use the source checkout.',
        'The package is unavailable (for Native AOT after updating use the source checkout).',
        'The package is not available on NuGet until we publish a build for Linux.',
        'The package is not available on NuGet until the build on Linux completes.',
        'Publication of the package is scheduled to begin after the test build for Linux passes.',
        'The package is unavailable until .NET 11 ships on Linux.',
        'The package is unavailable until .NET 11 on Linux.',
        'The package is unavailable until .NET 11 on Linux finishes testing.',
        'The package is unavailable until the build finishes (for Native AOT).',
        'For Native AOT, use the source checkout, and the package is unavailable.',
        'For Native AOT, the package is unavailable, and the package is unavailable from NuGet.',
        'The package is not available until tomorrow (the source example runs on Linux).',
        'The package is not available until tomorrow.',
        "The NuGet package isn’t currently available on NuGet (yet).",
        'The package is currently unavailable at the moment.',
        'The package is not available from NuGet, at present.',
        'The package is scheduled for publication next week.',
        'The package is currently planned for release next week.',
        'Publication of the package is scheduled to begin next week.',
        'The package is not available from NuGet.org yet, but Native AOT support is planned.',
        'The package is unavailable at this time.',
        'The package is unavailable for Native AOT and is not available from NuGet.',
        'The package is not available for Native AOT and is not available from NuGet yet.',
        'The package is unavailable for Native AOT but not available for installation.',
        'The package is unavailable for Native AOT, and is not available from NuGet.',
        'The package is unavailable for Native AOT, not available to install yet.',
        'The package is unavailable for Native AOT or is not available from NuGet.',
        'The package is unavailable for Native AOT and the package is not available from NuGet.',
        'The package is not available from NuGet and is unavailable for Native AOT.',
        'The package is not available from NuGet and the package is unavailable for Native AOT.',
        'The package is unavailable for Native AOT. The package is not available from NuGet.',
        "The package is unavailable for **Native AOT** and is not`navailable from [NuGet.org](https://www.nuget.org/) yet.",
        'The package is available on NuGet but is not available to install yet.',
        'The package is not available for Native AOT or from NuGet on any platform.',
        'The package is not available for Native AOT or from NuGet.',
        'The package is not available from NuGet or for Native AOT.',
        'The package is not available for Native AOT or for installation.',
        'The package is not available to install or for Native AOT.',
        'The package is not available for Native AOT or until next week.',
        'The package is not available until next week or for Native AOT.',
        'The package is not available for Native AOT or on a new kind of runtime.',
        'The package is not available (for Native AOT or from NuGet).',
        'The package is not available (from NuGet or for Native AOT).',
        'For Native AOT or from NuGet, the package is not available.',
        'From NuGet or for Native AOT: the package is not available.',
        'For Native AOT or from NuGet on any platform, the package is unavailable on Linux.',
        'The package is not available for Native AOT or.',
        'The package is unavailable for Native AOT: not available from NuGet yet.',
        'The package is unavailable for Native AOT — not yet published.',
        'The package is unavailable for Native AOT—but not available from NuGet yet.',
        "The package is unavailable for **Native AOT** and, in fact,`nis not available from [NuGet](https://www.nuget.org/) yet.",
        'The package is unavailable for Native AOT but it is not available from NuGet yet.',
        'The package is available: it has not yet been released.',
        'The package is unavailable for Native AOT (not available to install).',
        'The package is unavailable from NuGet — the package is unavailable for Native AOT.',
        'The package is unavailable for Native AOT: the package is unavailable on any platform.',
        'The package is unavailable for Native AOT and on any platform.',
        'The package is unavailable for Native AOT and also on any platform.',
        'The package is unavailable for Native AOT and yet on any platform.',
        "The package is unavailable for Native AOT,`n **also** on any platform.",
        'The package is unavailable for Native AOT, and, for trimming, and on any platform.',
        'The package is unavailable for Native AOT and.',
        'The package is unavailable for Native AOT, and , for trimming.',
        'The package is unavailable for Native AOT, and some other possibility.',
        'The package is unavailable for Native AOT: on any platform.',
        'The package is unavailable for Native AOT - on any platform.',
        'The package is unavailable for Native AOT: soon.',
        'The package is unavailable for Native AOT — from NuGet.',
        'The package is unavailable for Native AOT — and also on any platform.',
        'The package is unavailable for Native AOT - and also on any platform.',
        'The package is unavailable for Native AOT: and also on any platform.',
        'The package is unavailable for Native AOT — and yet on any platform.',
        'The package is unavailable for Native AOT — also on any platform.',
        'The package is unavailable for Native AOT: (also on any platform).',
        'The package is unavailable for Native AOT — and.',
        'The package is unavailable for Native AOT: or.',
        'The package is unavailable for Native AOT — or from NuGet.',
        'The package is unavailable for Native AOT: and, until tomorrow.',
        'The package is unavailable on any platform — and for Native AOT.',
        'On any platform and also for Native AOT: the package is unavailable.',
        'On any platform — for Native AOT: the package is unavailable.',
        'The package is unavailable for Native AOT — and, (the build completes tomorrow).',
        'The Linux (x64) NuGet package for the source build is not published yet.',
        'The NuGet package for the Linux (x64) source build is not published yet.',
        'Publication of the .NET 11 (arm64) NuGet package for the guide is pending.',
        'The Linux (x64) source build is not published yet — the package is unavailable.',
        'The package is unavailable on NuGet (the Linux (x64) source build is not published yet).',
        'The package is unavailable, and the source build works on Linux.',
        'The build works on Linux, and the package is unavailable.',
        'The package is unavailable, for Native AOT, the build completes tomorrow.',
        'The package is unavailable for Native AOT: a separate build.',
        'The package is unavailable for Native AOT, and the build for Linux.',
        'The package is unavailable for Native AOT and the build on any platform.',
        'The package is unavailable for Native AOT, and the build for the NuGet package.',
        'The package is unavailable for Native AOT — and the Linux (x64) build tomorrow.',
        'The package is unavailable for Native AOT: an example of this bug.',
        'The package is unavailable for Native AOT: the guide for desktop apps.',
        'The package is unavailable for Native AOT and the build for larger projects.',
        'The package is unavailable for Native AOT and the source build is.',
        'The package is unavailable for Native AOT (the build this week).',
        'The package is unavailable for Native AOT (and also on any platform).',
        'The package is unavailable — on Linux, use the source checkout.',
        'The package is unavailable (for Native AOT and also on any platform).',
        'The package is unavailable for Native AOT, on any platform.',
        'The package is unavailable for Native AOT and ( on any platform ).',
        'The package is unavailable for Native AOT or, for now.',
        'The package is unavailable for Native AOT, for trimming, on any platform.',
        'The package is unavailable on any platform and for Native AOT.',
        'The package is unavailable (for Native AOT and on any platform).',
        'The package is unavailable (until the build on Linux finishes).',
        'For Native AOT, on any platform: the package is unavailable.',
        'On any platform, for Native AOT, the package is unavailable.',
        'On any platform and for Native AOT: the package is unavailable.',
        'For Native AOT and on any platform: the package is unavailable.',
        'On any platform or for Native AOT: the package is unavailable.',
        'For Native AOT or on any platform: the package is unavailable.',
        'For Native AOT or from NuGet, the package is unavailable on Linux.',
        'For Native AOT, and , for trimming, the package is unavailable.',
        'On all platforms, **also** for Native AOT: the package is unavailable.',
        'The NuGet package for the Linux source build is not published yet.',
        'The MarginRound package for the getting-started guide is not available from NuGet yet.',
        'The publication of the NuGet package for the Linux source build is pending.',
        'The NuGet package with the Linux source build is not published yet.',
        'The publication of the NuGet package from the Linux source build is pending.',
        'Release of the package for Windows and Linux (x64) is pending.',
        'The package for the guide is unavailable - the source build for .NET 11 has not yet been released.',
        'The source build for .NET 11 has not yet been released - the package for the guide is unavailable.',
        'The publication of the package is pending.',
        'The troubleshooting guide for MarginRound is not published yet, and the package is unavailable.',
        'The package is unavailable (the source build of the package has not yet been released).',
        'The package is unavailable for Native AOT (the package is unavailable on NuGet).',
        'Publication is scheduled on Linux and is planned for next week.',
        'The package is not yet published.',
        'The package has not yet been released.',
        'The package is not published yet.',
        'Not yet published.',
        'Release: Not yet published.',
        'Unpublished.',
        '![Current status](https://img.shields.io/badge/NuGet_release-Unpublished-yellow)',
        'KeelMatrix.MarginRound will be released after approval.',
        'Publication will follow approval.',
        '![Publication awaits approval](https://example.com/status-yellow.svg)',
        '![Current status](https://img.shields.io/badge/Publication-%61waiting%20approval-yellow)',
        '![Current status](https://img.shields.io/static/v1?label=Release&message=publication%20awaits%20approval)',
        '![Current status](https://img.shields.io/badge/Release-Pending-yellow)',
        '![Current status](https://img.shields.io/badge/Publication%20is%20scheduled%20for%20next%20week-yellow)',
        '![Current status](https://img.shields.io/badge/Build-Pending-yellow?label=Release)',
        '[![Current status](https://img.shields.io/badge/Release%20status-%50ending-yellow)](https://example.com)',
        '![Current status](https://img.shields.io/static/v1?label=Release&message=Pending&color=yellow)',
        '[![Current status](https://img.shields.io/static/v1?color=yellow&message=%50ending&%6cabel=Release+status)](https://example.com)',
        '![Current status](https://img.shields.io/static/v1?label=Publication&message=Awaiting+approval)',
        '![Current status](https://img.shields.io/static/v1?message=Coming%20Soon)',
        '![Release: Pending](https://example.com/status-yellow.svg)',
        '![Status: Not yet available](https://example.com/status-yellow.svg)',
        '## Unreleased',
        '## Installation (Coming Soon)', "**Installation (Coming Soon)**`n-------------------"
    )) {
        $bad = $marker.Replace("`n", $ending) + $ending + $ending + $install
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $bad $install } 'Finalize the repository README' $marker
        Assert-Rejected { Assert-ReleaseContract 'v0.1.0' 'KeelMatrix.MarginRound' '0.1.0' $log $install $bad } 'Finalize the packed README' $marker
    }
}

$otherReadme = $readme.Replace('KeelMatrix.MarginRound', 'Example.Library').Replace('0.1.0', '1.2.3')
$otherLog = $changelog.Replace('0.1.0', '1.2.3')
$null = Assert-ReleaseContract 'v1.2.3' 'Example.Library' '1.2.3' $otherLog $otherReadme $otherReadme
Write-Host 'Release contract fixtures passed for the changelog and both README surfaces with LF and CRLF.'
