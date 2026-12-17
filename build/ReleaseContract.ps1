Add-Type -AssemblyName Markdig.Signed

# Preserve PowerShell's Markdown extensions except definition lists, which can
# take precedence over an indented tilde fence following a paragraph.
$readmeMarkdownBuilder = [Markdig.MarkdownExtensions]::UseAdvancedExtensions([Markdig.MarkdownPipelineBuilder]::new())
[void] $readmeMarkdownBuilder.Extensions.RemoveAll({
    param($extension)
    $extension -is [Markdig.Extensions.DefinitionLists.DefinitionListExtension]
})
$readmeMarkdownPipeline = $readmeMarkdownBuilder.Build()

function Get-MarkdownInlines($Inline) {
    for ($node = $Inline.FirstChild; $null -ne $node; $node = $node.NextSibling) {
        ,$node
        if ($node -is [Markdig.Syntax.Inlines.ContainerInline]) { Get-MarkdownInlines $node }
    }
}

function Get-VisibleText($Inline, [string] $Document) {
    # Walk inline nodes so emphasis, links and line wrapping do not split visible text.
    $parts = foreach ($node in Get-MarkdownInlines $Inline) {
        if ($node -is [Markdig.Syntax.Inlines.HtmlInline]) {
            if ($node.Tag -notmatch '\A<!--[\s\S]*-->\z') { throw "$Document uses unsupported inline HTML." }
        } elseif ($node -is [Markdig.Syntax.Inlines.LineBreakInline]) {
            ' '
        } elseif ($node -is [Markdig.Syntax.Inlines.HtmlEntityInline]) {
            $node.Transcoded.ToString()
        } elseif ($node -is [Markdig.Syntax.Inlines.AutolinkInline]) {
            $node.Url
        } elseif ($node -is [Markdig.Syntax.Inlines.LiteralInline] -or $node -is [Markdig.Syntax.Inlines.CodeInline]) {
            $node.Content.ToString()
        }
    }
    return ($parts -join '' -replace '\s+', ' ').Trim()
}

function Get-MarkdownLeaves($Block, [string] $Document) {
    if ($Block -is [Markdig.Syntax.ContainerBlock]) {
        foreach ($child in $Block) { Get-MarkdownLeaves $child $Document }
    } elseif ($Block -is [Markdig.Syntax.HtmlBlock]) {
        if ($Block.Lines.ToString() -notmatch '\A<!--(?:(?!-->)[\s\S])*-->\s*\z') {
            throw "$Document uses unsupported HTML blocks."
        }
    } elseif ($Block -is [Markdig.Syntax.LeafBlock]) {
        $Block
    }
}

function Get-ReleaseNotes([string] $Version, [string] $Changelog) {
    $document = 'The changelog'
    $markdown = (ConvertFrom-Markdown -InputObject $Changelog).Tokens
    $escapedVersion = [regex]::Escape($Version)
    $versionReference = "(?<![\w.])v?$escapedVersion(?!\w|\.\d)"
    $targetHeading = $null
    $entries = [Collections.Generic.List[object]]::new()
    $inTarget = $false
    $inUnreleasedTitle = $false

    foreach ($block in $markdown) {
        if ($block -is [Markdig.Syntax.HeadingBlock] -and $block.Level -le 2) {
            $inTarget = $false
            if ($block.Level -eq 1) {
                $inUnreleasedTitle = (Get-VisibleText $block.Inline $document) -match '^\[?Unreleased\b'
            }
        }

        foreach ($leaf in Get-MarkdownLeaves $block $document) {
            $text = if ($leaf -is [Markdig.Syntax.CodeBlock]) { $leaf.Lines.ToString() } else { Get-VisibleText $leaf.Inline $document }
            if ($text -notmatch $versionReference) { continue }

            if ($targetHeading -or $leaf -ne $block -or $leaf -isnot [Markdig.Syntax.HeadingBlock] -or
                $leaf.Level -ne 2 -or $inUnreleasedTitle) {
                throw 'The changelog target version must occur only in its one top-level release heading.'
            }
            $targetHeading = $leaf
            $inTarget = $true
        }
        if ($inTarget -and $block -ne $targetHeading -and $block -isnot [Markdig.Syntax.HtmlBlock] -and
            $block -isnot [Markdig.Syntax.LinkReferenceDefinitionGroup]) {
            $entries.Add($block)
        }
    }

    if (-not $targetHeading) { throw 'Expected exactly one changelog section for the package version.' }
    $span = $targetHeading.Span
    $sourceHeading = $Changelog.Substring($span.Start, $span.Length)
    if ($sourceHeading -cnotmatch "^## \[$escapedVersion\] - (?<date>[0-9]{4}-[0-9]{2}-[0-9]{2})$") {
        throw 'Finalize the changelog with a release date and entry before tagging.'
    }
    $date = [datetime]::MinValue
    if (-not [datetime]::TryParseExact($Matches.date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::None, [ref] $date) -or $date.Date -gt [datetime]::UtcNow.Date) {
        throw 'The changelog release date must be a valid date on or before today.'
    }

    if ($entries.Count -eq 0 -or $entries[0] -isnot [Markdig.Syntax.HeadingBlock] -or
        $Changelog.Substring($entries[0].Span.Start, $entries[0].Span.Length) -cne '### Added') {
        throw 'The first release changelog must contain one Added section.'
    }
    $lists = @($entries | Select-Object -Skip 1)
    if ($lists.Count -eq 0) { throw 'The changelog Added section must include at least one substantive item.' }

    # Added notes describe capabilities. Release logistics belong in the heading or the release process.
    $releaseLogistics = '\b(?:approv(?:als?|e[ds]?|ing)|availab(?:le|ility)|dates?|publications?|' +
        '(?:un)?publish(?:ed|ers?|es|ing)?|(?:un|pre-?)?releas(?:e[ds]?|ing)|ship(?:s|ped|ping|ments?)?)\b'
    $unfinished = '\b(?:planned|draft|tbd|todo|placeholder|coming soon|pending|await(?:s|ed|ing)?|' +
        'to be (?:announced|added|determined))\b'
    $placeholder = '^(?:n/?a|none|(?:add|insert) (?:release )?notes here)[.!]?$'
    # “With fixed row and column totals” describes the input constraint.
    $fixedConstraint = '\bwith fixed (?:row and column |row |column )?totals\b'
    $transition = '\b(?:now|no longer|previously|formerly|used to|fixed|fixes|corrected|resolved|addressed|' +
        'this removes|this fixes|changed from)\b'
    foreach ($list in $lists) {
        if ($list -isnot [Markdig.Syntax.ListBlock] -or $list.IsOrdered) {
            throw 'The first release changelog must contain one Added section with an unordered list of notes.'
        }
        foreach ($item in $list) {
            if ($item.Count -ne 1 -or $item[0] -isnot [Markdig.Syntax.ParagraphBlock]) {
                throw 'Each changelog Added item must be one paragraph.'
            }
            $text = Get-VisibleText $item[0].Inline $document
            if ($text -notmatch '\p{L}') {
                throw 'The changelog Added section must include substantive items.'
            }
            if ($text -match $releaseLogistics -or $text -match $unfinished -or $text -match $placeholder) {
                throw 'Remove release logistics, draft and placeholder wording from the changelog release entry.'
            }
            if (($text -replace $fixedConstraint, ' ') -match $transition) {
                throw 'Remove pre-release remediation history from the changelog Added notes.'
            }
            foreach ($node in Get-MarkdownInlines $item[0].Inline) {
                if ($node -is [Markdig.Syntax.Inlines.LinkInline] -or $node -is [Markdig.Syntax.Inlines.AutolinkInline]) {
                    if ($node.Reference -or $node.IsImage -or $node.Url -notmatch '^https://' -or
                        -not [uri]::IsWellFormedUriString($node.Url, [UriKind]::Absolute)) {
                        throw 'The changelog Added notes must use self-contained HTTPS links. Use an inline link instead of a reference.'
                    }
                }
            }
        }
    }

    $start = $entries[0].Span.Start
    $end = $entries[$entries.Count - 1].Span.End
    return ($Changelog.Substring($start, $end - $start + 1) -replace '\r\n', "`n").Trim()
}

function Test-ReadmeDevelopmentMarker([string] $Text, [string] $PackageId, [switch] $Badge) {
    $text = ($Text -replace '\s+', ' ' -replace '\u2019', "'").Trim()
    # Development headings, badges and fragments of the first-release warning.
    if ($text -match '\b(?:unreleased|pre[ -]?release|coming[ -]soon|under active development|work in progress|in anticipation of the first public release)\b' -or
        $text -match '^(?:been released|(?:and )?has not yet(?: been released)?)[.!]?$' -or
        $text -match '\bthe (?:NuGet )?package is (?:not available|unavailable) at this time\b') {
        return $true
    }

    $pending = '(?:pending|await(?:s|ing)?|(?:is )?(?:currently )?(?:scheduled|planned)|will follow approval|unpublished|(?:is )?not (?:yet )?(?:published|released|available))'
    $label = '(?:status|(?:nuget )?(?:release|publication)(?: status)?|nuget(?: package)?)'
    if ($Badge) {
        return $text -match "^(?:$label\s*:\s*)?(?:$label\s+)?$pending\b"
    }

    # Standalone notices and explicit publication notices. Scope and ownership
    # of compatibility statements are determined by the declaration table.
    $package = '(?:NuGet )?package|' + [regex]::Escape($PackageId) + '|' + [regex]::Escape($PackageId.Split('.')[-1])
    $packageNotice = "(?:(?:the|this) )?(?:$package)"
    $publication = "(?:(?:the|first|initial|public|nuget) )*(?:release|publication)(?: of $packageNotice)?"
    $time = '(?:(?:currently|yet|still) )*'
    $packagePending = "(?:is $time(?:awaiting (?:final )?(?:approval|publication)|pending publication|not yet available|" +
        "not (?:yet )?(?:published|released))|has $time(?:yet to be|not ${time}been) (?:published|released)|" +
        "hasn't ${time}been (?:published|released)|will be (?:published|released|available on NuGet))"
    return $text -match "^(?:(?:$label)\s*:\s*)?$pending[.!]?$" -or
        $text -match "^$publication(?:\s*:\s*|\s+)(?:is )?$time$pending\b" -or
        $text -match "^$packageNotice\s+$packagePending\b"
}

function Assert-ReadmePackageClaims($Markdown, [string] $Readme, [string] $Document, [string] $PackageId, [string] $TargetFrameworks) {
    $diagnostic = "$Document package availability and compatibility"
    $title = $null
    $declarationTables = [Collections.Generic.HashSet[object]]::new()
    foreach ($leaf in Get-MarkdownLeaves $Markdown $Document) {
        if ($leaf -is [Markdig.Syntax.CodeBlock]) { continue }
        $text = Get-VisibleText $leaf.Inline $Document
        if ($text -match '^\W*package\s+availability\s+(?:and|&)\s+compatibility\b') {
            if ($title -or $leaf -isnot [Markdig.Syntax.HeadingBlock] -or
                -not [object]::ReferenceEquals($leaf.Parent, $Markdown) -or $leaf.Level -ne 2 -or
                $Readme.Substring($leaf.Span.Start, $leaf.Span.Length) -cne '## Package availability and compatibility') {
                throw "$diagnostic must use the single top-level '## Package availability and compatibility' heading."
            }
            $title = $leaf
        }

        $row = $leaf.Parent.Parent
        if ($row -is [Markdig.Extensions.Tables.TableRow] -and $row.IsHeader -and
            [object]::ReferenceEquals($row[0], $leaf.Parent)) {
            $headers = foreach ($cell in $row) { Get-VisibleText $cell[0].Inline $Document }
            if ('Package' -in $headers -and 'Status' -in $headers -and 'Scope' -in $headers) {
                [void] $declarationTables.Add($row.Parent)
            }
        }
    }

    if (-not $title) {
        throw "$diagnostic section is missing. Add one top-level '## Package availability and compatibility' heading."
    }
    $start = $title.Span.End + 1
    $end = $Readme.Length
    $blocks = @(
        for ($index = $Markdown.IndexOf($title) + 1; $index -lt $Markdown.Count; $index++) {
            $block = $Markdown[$index]
            if ($block -is [Markdig.Syntax.HeadingBlock] -and $block.Level -le 2) {
                $end = $block.Span.Start
                break
            }
            if ($block -isnot [Markdig.Syntax.LinkReferenceDefinitionGroup]) { ,$block }
        }
    )
    if ($blocks.Count -ne 1 -or $declarationTables.Count -ne 1 -or -not $declarationTables.Contains($blocks[0])) {
        throw "$diagnostic section must contain exactly one Package, Status and Scope table, with no other material."
    }

    $expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    [void] $expected.Add('Available|Published versions on NuGet.org')
    foreach ($target in $TargetFrameworks.Split(';')) {
        [void] $expected.Add("Targets|$target")
    }
    # The consumer and CI matrix qualifies both runtimes on each listed platform.
    foreach ($platform in @('Windows x64', 'Linux glibc x64', 'macOS arm64')) {
        [void] $expected.Add("Supported|.NET 10 and .NET 11 on $platform")
    }
    [void] $expected.Add('Outside the support matrix|Native AOT')
    [void] $expected.Add('Outside the support matrix|Trimming')

    # Check the source lines as well as the rendered structure. A Markdown table
    # can silently drop extra cells or accept a short row and pad it with blanks.
    $lines = $Readme.Substring($start, $end - $start).Trim("`r", "`n", ' ', "`t") -split '\r?\n'
    if ($lines.Count -lt 3 -or $lines[0] -cnotmatch '^\|[ \t]*Package[ \t]*\|[ \t]*Status[ \t]*\|[ \t]*Scope[ \t]*\|[ \t]*$' -or
        $lines[1] -notmatch '^\|(?:[ \t]*---[ \t]*\|){3}[ \t]*$') {
        throw "$diagnostic table needs the plain Package, Status and Scope header and a three-column delimiter."
    }
    foreach ($line in ($lines | Select-Object -Skip 2)) {
        if ($line -notmatch '^\|([^|]+)\|([^|]+)\|([^|]+)\|[ \t]*$' -or $Matches[1].Trim() -cne $PackageId) {
            throw "$diagnostic table needs one complete row per claim for $PackageId."
        }
        $claim = "$($Matches[2].Trim())|$($Matches[3].Trim())"
        if (-not $expected.Remove($claim)) {
            throw "$diagnostic table contains an unsupported or repeated status and scope."
        }
    }
    if ($expected.Count -ne 0) {
        throw "$diagnostic table is missing a required package claim."
    }
}

function Get-ReadmeImageStatus([string] $Destination) {
    $url = $null
    if ([uri]::TryCreate($Destination, [UriKind]::Absolute, [ref] $url) -and $url.Host -eq 'img.shields.io') {
        $query = [System.Web.HttpUtility]::ParseQueryString($url.Query)
        $label = $query['label']
        $message = $null
        if ($url.AbsolutePath -ceq '/static/v1') {
            $message = $query['message']
        } elseif ($url.AbsolutePath.StartsWith('/badge/', [StringComparison]::Ordinal)) {
            # Decode the path first, then treat doubled dashes as literal dashes within fields.
            $content = [uri]::UnescapeDataString($url.AbsolutePath.Substring('/badge/'.Length))
            $fields = [regex]::Match($content, '\A(?<field>(?:--|[^-])*)(?:-(?<field>(?:--|[^-])*)){1,2}\z').Groups['field'].Captures
            if ($fields.Count -ge 2) {
                $escapes = @{ '__' = '_'; '_' = ' '; '--' = '-' }
                $display = @($fields.Value -replace '__|_|--', { $escapes[$_.Value] })
                $message = $display[$display.Count - 2]
                if ($null -eq $label -and $display.Count -eq 3) { $label = $display[0] }
            }
        }
        if ($label -or $message) {
            if ($label) { return "${label}: $message" }
            return $message
        }
    }
    return [uri]::UnescapeDataString($Destination) -replace '[-_+]+', ' '
}

function Get-ReadmeExamples(
    [string] $Readme, [string] $Surface, [string] $PackageId, [string] $Version,
    [switch] $Finalized, [string] $TargetFrameworks
) {
    $document = "The $Surface README"
    $markdown = [Markdig.Markdown]::Parse($Readme, $readmeMarkdownPipeline)
    if ($Finalized) { Assert-ReadmePackageClaims $markdown $Readme $document $PackageId $TargetFrameworks }
    $cli = 'dotnet[ \t]+(?:add[ \t]+package|package[ \t]+add)'
    # Apply the same recognition to visible Markdown and to C# source.
    $installer = '(?<![\w.-])(?:dotnet(?:\.exe)?\s+(?:add\b.*?\bpackage|package\s+add|tool\s+install)\b|' +
        '(?:nuget(?:\.exe)?\s+install|Install-Package)\b)|<\s*Package(?:Reference|Version)\b|#\s*:\s*package\b|#\s*r\s*nuget\s*:'
    $identity = [regex]::Escape($PackageId)
    $releaseVersion = [regex]::Escape($Version)
    $cliCommand = "^$cli[ \t]+$identity[ \t]+--version[ \t]+$releaseVersion$"
    $pmCommand = "^Install-Package[ \t]+(?:-Id[ \t]+)?$identity[ \t]+-Version[ \t]+$releaseVersion$"
    $installCount = 0
    $hasCli = $false
    $inInstall = $false
    $examples = [Collections.Generic.List[string]]::new()

    foreach ($block in $markdown) {
        if ($block -is [Markdig.Syntax.HeadingBlock] -and $block.Level -le 2) {
            $heading = Get-VisibleText $block.Inline $document
            $inInstall = $block.Level -eq 2 -and ($heading -ceq 'Install' -or
                (-not $Finalized -and $heading -ceq 'Installation (Coming Soon)'))
            if ($inInstall) { $installCount++ }
        }

        foreach ($leaf in Get-MarkdownLeaves $block $document) {
            $text = if ($leaf -is [Markdig.Syntax.CodeBlock]) { $leaf.Lines.ToString() } else { Get-VisibleText $leaf.Inline $document }
            $recognitionText = $text -replace '[\\`^][ \t]*\r?\n', ' ' -replace '["''`\u2018\u2019\u201C\u201D]', '' -replace '\s+', ' '
            if ($leaf -isnot [Markdig.Syntax.CodeBlock]) {
                if ($Finalized) {
                    if (Test-ReadmeDevelopmentMarker $text $PackageId) {
                        throw "Finalize the $Surface README before tagging. Remove development markers and pending-publication notices."
                    }
                    foreach ($node in Get-MarkdownInlines $leaf.Inline) {
                        if ($node -is [Markdig.Syntax.Inlines.LinkInline] -and $node.IsImage) {
                            $status = Get-ReadmeImageStatus $node.Url
                            if ((Test-ReadmeDevelopmentMarker $status $PackageId -Badge) -or
                                (Test-ReadmeDevelopmentMarker (Get-VisibleText $node $document) $PackageId -Badge)) {
                                throw "Finalize the $Surface README before tagging."
                            }
                        }
                    }
                }
                if ($recognitionText -match $installer) { throw "$document must put install commands in supported fences." }
                continue
            }

            if ($leaf -isnot [Markdig.Syntax.FencedCodeBlock] -or $leaf.ClosingFencedCharCount -eq 0 -or
                $leaf.Parent -isnot [Markdig.Syntax.MarkdownDocument] -or $leaf.Arguments) {
                throw "$document must put examples in closed top-level fences with no fence arguments."
            }
            if ($leaf.Info -ceq 'csharp' -and -not $inInstall) {
                if ($recognitionText -match $installer -or $text -match '(?m)^[ \t]*#[ \t]*(?::|r\b|load\b)') {
                    throw "$document C# usage examples must omit package declarations and script directives."
                }
                if ([string]::IsNullOrWhiteSpace($text)) { throw "$document contains an empty C# example." }
                $examples.Add(($text -replace '\r\n', "`n"))
                continue
            }
            $command = $text.Trim()
            $powerShell = $leaf.Info -in 'powershell', 'pwsh', 'ps1'
            if ($command -cmatch $cliCommand) {
                if ($leaf.Info -and -not $powerShell -and $leaf.Info -notin 'sh', 'bash', 'shell') {
                    throw "$document must put dotnet install commands in shell fences."
                }
                if (-not $inInstall) { throw "$document must put dotnet install commands in its Install section." }
                $hasCli = $true
            } elseif ($command -match $pmCommand) {
                if (-not $powerShell) { throw "$document must put Package Manager Console commands in PowerShell fences." }
            } else {
                throw "$document has a conflicting or unsupported install example. Expected $PackageId $Version."
            }
        }
    }

    if ($installCount -ne 1 -or -not $hasCli) {
        throw "$document must have one Install section with a versioned dotnet command for $PackageId $Version."
    }
    if ($examples.Count -ne 3) { throw "$document must contain exactly three C# examples outside Install." }
    return $examples
}

function Get-MatchingReadmeExamples(
    [string] $RootReadme, [string] $PackedReadme, [string] $PackageId, [string] $Version,
    [switch] $Finalized, [string] $TargetFrameworks
) {
    $rootExamples = @(Get-ReadmeExamples $RootReadme 'repository' $PackageId $Version -Finalized:$Finalized -TargetFrameworks $TargetFrameworks)
    $packedExamples = @(Get-ReadmeExamples $PackedReadme 'packed' $PackageId $Version -Finalized:$Finalized -TargetFrameworks $TargetFrameworks)
    for ($index = 0; $index -lt $packedExamples.Count; $index++) {
        if ($packedExamples[$index] -cne $rootExamples[$index]) {
            throw "C# example $($index + 1) differs between the repository README and packed README."
        }
    }
    return $packedExamples
}

function Assert-ReleaseContract(
    [string] $Tag, [string] $PackageId, [string] $Version, [string] $Changelog,
    [string] $RootReadme, [string] $PackedReadme, [string] $TargetFrameworks
) {
    if ($Tag -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or $Tag.Substring(1) -cne $Version) {
        throw 'The release tag must be vMAJOR.MINOR.PATCH and match the package version.'
    }

    $notes = Get-ReleaseNotes $Version $Changelog
    Get-MatchingReadmeExamples $RootReadme $PackedReadme $PackageId $Version -Finalized -TargetFrameworks $TargetFrameworks | Out-Null
    return $notes
}
