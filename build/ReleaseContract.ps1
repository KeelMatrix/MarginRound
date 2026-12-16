function Get-MarkdownText($Inline, [string] $Document) {
    # Walk inline nodes so emphasis, links and line wrapping do not split visible text.
    for ($node = $Inline.FirstChild; $null -ne $node; $node = $node.NextSibling) {
        if ($node -is [Markdig.Syntax.Inlines.HtmlInline]) {
            if ($node.Tag -notmatch '\A<!--[\s\S]*-->\z') { throw "$Document uses unsupported inline HTML." }
        } elseif ($node -is [Markdig.Syntax.Inlines.LinkInline] -and $node.IsImage -and
            $node.Url -match 'Status[-_ ]+Unreleased') {
            'Status: Unreleased'
        } elseif ($node -is [Markdig.Syntax.Inlines.ContainerInline]) {
            Get-MarkdownText $node $Document
        } elseif ($node -is [Markdig.Syntax.Inlines.LineBreakInline]) {
            ' '
        } elseif ($node -is [Markdig.Syntax.Inlines.HtmlEntityInline]) {
            $node.Transcoded.ToString()
        } elseif ($node -is [Markdig.Syntax.Inlines.LiteralInline] -or $node -is [Markdig.Syntax.Inlines.CodeInline]) {
            $node.Content.ToString()
        }
    }
}

function Get-VisibleText($Block, [string] $Document) {
    return ((Get-MarkdownText $Block.Inline $Document) -join '' -replace '\s+', ' ').Trim()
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
                $inUnreleasedTitle = (Get-VisibleText $block $document) -match '^\[?Unreleased\b'
            }
        }

        foreach ($leaf in Get-MarkdownLeaves $block $document) {
            $text = if ($leaf -is [Markdig.Syntax.CodeBlock]) { $leaf.Lines.ToString() } else { Get-VisibleText $leaf $document }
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
        $entries[0].Level -ne 3 -or (Get-VisibleText $entries[0] $document) -cne 'Added') {
        throw 'The first release changelog must contain one Added section.'
    }
    $lists = @($entries | Select-Object -Skip 1)
    if ($lists.Count -eq 0) { throw 'The changelog Added section must include at least one substantive item.' }

    $unfinished = '\b(?:planned|unreleased|draft|tbd|todo|placeholder|coming soon|' +
        '(?:not(?: yet| currently)?(?: been)?|will (?:not )?be|yet to be|to be) (?:published|released|available)|' +
        '(?:pending|awaiting) (?:final )?(?:publication|release|approval)|' +
        '(?:publication|release|approval) (?:(?:is|remains) )?(?:still |currently )?(?:pending|awaiting)|' +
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
            $text = Get-VisibleText $item[0] $document
            if ($text -notmatch '\p{L}') {
                throw 'The changelog Added section must include substantive items.'
            }
            if ($text -match $unfinished -or $text -match $placeholder) {
                throw 'Remove draft and placeholder wording from the changelog release entry.'
            }
            if (($text -replace $fixedConstraint, ' ') -match $transition) {
                throw 'Remove pre-release remediation history from the changelog Added notes.'
            }
        }
    }

    $start = $entries[0].Span.Start
    $end = $entries[$entries.Count - 1].Span.End
    return ($Changelog.Substring($start, $end - $start + 1) -replace '\r\n', "`n").Trim()
}

function Assert-ReadmeInstall([string] $Readme, [string] $Surface, [string] $PackageId, [string] $Version) {
    $document = "The $Surface README"
    $markdown = (ConvertFrom-Markdown -InputObject $Readme).Tokens
    $marker = 'under active development|the NuGet package is not available at this time|' +
        'Status[-: ]+Unreleased|Installation \(Coming Soon\)'
    $cli = 'dotnet[ \t]+(?:add[ \t]+package|package[ \t]+add)'
    # Identify installer families even when a command uses an executable path or shell quoting.
    $installer = '(?<![\w.-])(?:dotnet(?:\.exe)?\s+(?:add\b.*?\bpackage|package\s+add|tool\s+install)\b|' +
        '(?:nuget(?:\.exe)?\s+install|Install-Package)\b)|<\s*Package(?:Reference|Version)\b'
    $identity = [regex]::Escape($PackageId)
    $releaseVersion = [regex]::Escape($Version)
    $cliCommand = "^$cli[ \t]+$identity[ \t]+--version[ \t]+$releaseVersion$"
    $pmCommand = "^Install-Package[ \t]+(?:-Id[ \t]+)?$identity[ \t]+-Version[ \t]+$releaseVersion$"
    $installCount = 0
    $hasCli = $false
    $inInstall = $false

    foreach ($block in $markdown) {
        if ($block -is [Markdig.Syntax.HeadingBlock] -and $block.Level -le 2) {
            $inInstall = $block.Level -eq 2 -and (Get-VisibleText $block $document) -ceq 'Install'
            if ($inInstall) { $installCount++ }
        }

        foreach ($leaf in Get-MarkdownLeaves $block $document) {
            $text = Get-VisibleText $leaf $document
            if ($text -match $marker) { throw "Finalize the $Surface README before tagging." }
            if ($leaf -is [Markdig.Syntax.CodeBlock]) {
                $text = $leaf.Lines.ToString()
                if ($text -match $marker) { throw "Finalize the $Surface README before tagging." }
            }
            $recognitionText = $text -replace '[\\`^][ \t]*\r?\n', ' ' -replace '["''`]', '' -replace '\s+', ' '
            if ($recognitionText -notmatch $installer) { continue }

            if ($leaf -isnot [Markdig.Syntax.FencedCodeBlock] -or $leaf.ClosingFencedCharCount -eq 0 -or
                $leaf.Parent -isnot [Markdig.Syntax.MarkdownDocument]) {
                throw "$document must put install commands in closed top-level shell fences."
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
}

function Assert-ReleaseContract(
    [string] $Tag, [string] $PackageId, [string] $Version, [string] $Changelog,
    [string] $RootReadme, [string] $PackedReadme
) {
    if ($Tag -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or $Tag.Substring(1) -cne $Version) {
        throw 'The release tag must be vMAJOR.MINOR.PATCH and match the package version.'
    }

    $notes = Get-ReleaseNotes $Version $Changelog
    Assert-ReadmeInstall $RootReadme 'repository' $PackageId $Version
    Assert-ReadmeInstall $PackedReadme 'packed' $PackageId $Version
    return $notes
}
