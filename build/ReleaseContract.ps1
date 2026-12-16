function Assert-ReleaseContract(
    [string] $Tag, [string] $Version, [string] $Changelog,
    [string] $RootReadme, [string] $PackedReadme
) {
    if ($Tag -cnotmatch '^v(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$' -or $Tag.Substring(1) -cne $Version) {
        throw 'The release tag must be vMAJOR.MINOR.PATCH and match the package version.'
    }

    $sectionPattern = '(?ms)^## \[' + [regex]::Escape($Version) + '\][^\n]*(?:\n|\z).*?(?=^## |\z)'
    $sections = [regex]::Matches($Changelog, $sectionPattern)
    if ($sections.Count -ne 1) { throw 'Expected exactly one changelog section for the package version.' }
    $lines = $sections[0].Value.TrimEnd() -split '\r?\n', 2
    $headingPattern = '^## \[' + [regex]::Escape($Version) + '\] — (?<date>\d{4}-\d{2}-\d{2})$'
    if ($lines.Count -ne 2 -or $lines[0] -cnotmatch $headingPattern) {
        throw 'Finalize the changelog with a release date and entry before tagging.'
    }

    $date = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($Matches.date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::None, [ref] $date) -or $date.Date -gt [datetime]::UtcNow.Date) {
        throw 'The changelog release date must be a valid date on or before today.'
    }

    $notes = $lines[1].Trim()
    if ($notes -notmatch '(?m)^- \S') { throw 'The changelog release entry must include at least one item.' }
    if ($Version -ceq '0.1.0' -and
        $notes -match '\b(now|no longer|previously|formerly|used to|fixed|fixes|corrected|resolved|addressed|this removes|this fixes|changed from)\b') {
        throw 'The first release notes must describe the released product without referring to earlier development changes.'
    }

    $marker = 'under active development|Status[-: ]+Unreleased|Installation \(Coming Soon\)'
    $install = '(?m)^dotnet add package KeelMatrix\.MarginRound --version ' + [regex]::Escape($Version) + '[ \t]*\r?$'
    foreach ($readme in @($RootReadme, $PackedReadme)) {
        if ($readme -match $marker -or $readme -cnotmatch '(?m)^## Install[ \t]*\r?$') {
            throw 'Finalize the repository and packed README installation sections before tagging.'
        }
        if ($readme -cnotmatch $install) { throw 'The README install command must match the package version.' }
    }

    return $notes
}
