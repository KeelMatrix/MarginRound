function Get-MarkdownLines([string] $Markdown) {
    $lines = ($Markdown -replace '(?s)<!--.*?(?:-->|\z)', '') -split '\r?\n'
    $fence = ''
    for ($index = 0; $index -lt $lines.Count; $index++) {
        $line = $lines[$index]
        if ($fence) {
            [pscustomobject]@{ Text = $line; Level = 0; Title = ''; InFence = $true }
            if ($line -match ('^ {0,3}' + [regex]::Escape($fence[0]) + '{' + $fence.Length + ',}[ \t]*$')) {
                $fence = ''
            }
            continue
        }
        if ($line -match '^ {0,3}(?<fence>`{3,}|~{3,})') {
            $fence = $Matches.fence
            [pscustomobject]@{ Text = $line; Level = 0; Title = ''; InFence = $true }
            continue
        }
        $level = 0
        $title = ''
        if ($line -match '^ {0,3}(?<level>#{1,6})[ \t]+(?<title>.*?)\s*$') {
            $level = $Matches.level.Length
            $title = $Matches.title -replace '[ \t]+#+$', ''
        } elseif ($line -match '^ {0,3}\w' -and $index + 1 -lt $lines.Count -and
            $lines[$index + 1] -match '^ {0,3}(?<underline>=+|-+)[ \t]*$') {
            $level = if ($Matches.underline[0] -eq '=') { 1 } else { 2 }
            $title = $line.Trim()
            $index++
        }
        [pscustomobject]@{ Text = $line; Level = $level; Title = $title; InFence = $false }
    }
}

function Get-ReleaseNotes([string] $Version, [string] $Changelog) {
    $versionPattern = [regex]::Escape($Version)
    $targetVersion = '(?:\[' + $versionPattern + '\]|' + $versionPattern + ')(?=$|[ \t(:\[–—-])'
    $versionBullet = '^\s*[-*+][ \t]+' + $targetVersion
    $versionMention = '(?<![\w.])' + $versionPattern + '(?![\w.])'
    $unfinished = '\b(?:planned|unreleased|draft|tbd|todo|placeholder|coming soon|not yet published|not yet released|to be (?:announced|added|determined|published|released))\b'
    $lines = @(Get-MarkdownLines $Changelog)
    $target = $null
    $notes = [Collections.Generic.List[object]]::new()
    $inTarget = $false
    $inUnreleased = $false

    foreach ($line in $lines) {
        if ($line.Level -in 1, 2) {
            $inTarget = $false
            $inUnreleased = $line.Level -eq 2 -and $line.Title -match '^\[?Unreleased\]?$'
        }
        if ($line.Level -and $line.Title -cmatch "^$targetVersion") {
            if ($target -or $line.Level -ne 2) {
                throw 'Expected exactly one level-two changelog section for the package version.'
            }
            $target = $line.Text
            $inTarget = $true
        } elseif ($inTarget) {
            $notes.Add($line)
        } elseif ($inUnreleased -and -not $line.InFence) {
            $mentionsVersion = $line.Text -match $versionMention
            if ($line.Text -match $versionBullet -or ($mentionsVersion -and $line.Text -match $unfinished)) {
                throw 'Move the target release out of Unreleased before tagging.'
            }
        }
    }

    if (-not $target) { throw 'Expected exactly one changelog section for the package version.' }
    if ($target -cnotmatch ('^## \[' + $versionPattern + '\] - (?<date>[0-9]{4}-[0-9]{2}-[0-9]{2})$')) {
        throw 'Finalize the changelog with a release date and entry before tagging.'
    }
    $date = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($Matches.date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::None, [ref] $date) -or $date.Date -gt [datetime]::UtcNow.Date) {
        throw 'The changelog release date must be a valid date on or before today.'
    }

    $entries = @($notes | Where-Object { $_.Text.Trim() })
    $bullets = @($entries | Where-Object { -not $_.InFence -and $_.Text -match '^[-*+][ \t]+.*\p{L}' })
    if ($Version -ceq '0.1.0') {
        $categories = @($entries | Where-Object Level)
        if ($categories.Count -ne 1 -or $entries[0].Text -cne '### Added') {
            throw 'The first release must contain only one Added section.'
        }
    }
    if (-not $bullets.Count) { throw 'The changelog release entry must include at least one item.' }

    $text = ($notes.Text -join "`n").Trim()
    $placeholderBullet = '(?m)^[-*+][ \t]+(?:n/?a|none|(?:add|insert) (?:release )?notes here)[.!]?[ \t]*$'
    if ($text -match $unfinished -or $text -match $placeholderBullet) {
        throw 'Remove draft and placeholder wording from the target release entry.'
    }
    if ($Version -ceq '0.1.0' -and
        $text -match '\b(now|no longer|previously|formerly|used to|fixed|fixes|corrected|resolved|addressed|this removes|this fixes|changed from)\b') {
        throw 'The first release notes must describe the released product without referring to earlier development changes.'
    }
    return $text
}

function Assert-ReadmeInstall([string] $Readme, [string] $Surface, [string] $Version) {
    $marker = 'under active development|Status[-: ]+Unreleased|Installation \(Coming Soon\)'
    if ($Readme -match $marker) { throw "Finalize the $Surface README before tagging." }

    $installCount = 0
    $inInstall = $false
    $commands = @(foreach ($line in Get-MarkdownLines $Readme) {
        if ($line.Level -in 1, 2) {
            $inInstall = $line.Level -eq 2 -and $line.Title -ceq 'Install'
            if ($inInstall) { $installCount++ }
        }
        if ($inInstall -and $line.Text -match '\bdotnet[ \t]+(?:add[ \t]+(?:\S+[ \t]+)?package|package[ \t]+add)\b') {
            $line.Text.Trim()
        }
    })
    $expected = "dotnet add package KeelMatrix.MarginRound --version $Version"
    if ($installCount -ne 1 -or $commands.Count -eq 0 -or @($commands | Where-Object { $_ -cne $expected }).Count) {
        throw "The $Surface README must have one Install section with the matching install command: $expected"
    }
}

function Assert-ReleaseContract(
    [string] $Tag, [string] $Version, [string] $Changelog,
    [string] $RootReadme, [string] $PackedReadme
) {
    if ($Tag -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or $Tag.Substring(1) -cne $Version) {
        throw 'The release tag must be vMAJOR.MINOR.PATCH and match the package version.'
    }

    $notes = Get-ReleaseNotes $Version $Changelog
    Assert-ReadmeInstall $RootReadme 'repository' $Version
    Assert-ReadmeInstall $PackedReadme 'packed' $Version
    return $notes
}
