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

function Test-UnfinishedReadmeStatus([string] $Text, [string] $PackageId) {
    $text = ($Text -replace '\s+', ' ' -replace '\u2019', "'").Trim()
    $marker = '\b(?:unreleased|unpublished|pre[ -]?release|coming[ -]soon|under active development|work in progress|' +
        'in anticipation of the first public release)\b'
    if ($text -match $marker) { return $true }

    $package = '\b(?:package|project|' + [regex]::Escape($PackageId) + '|' +
        [regex]::Escape($PackageId.Split('.')[-1]) + ')\b'
    $publication = "\b(?:release|publication)\b(?:\s+of\s+(?:(?:the|this|our|nuget)\s+)*$package)?"
    $subject = "(?:$publication|$package)"
    $timeWord = '(?:still|currently|presently|yet|now)'
    $time = "(?:$timeWord\s+)*"
    $waiting = '(?:pending|await(?:s|ed|ing)?|waiting (?:for|on))'
    $approval = '(?:(?:final|initial|first|public|nuget)\s+)*(?:approval|publication|release)\b'
    $plans = '(?:set|scheduled|expected|planned)'
    $future = "(?:will|is\s+${time}$plans\s+to)\s+(?:only\s+)?"
    $unpublished = "(?:has\s+${time}(?:yet to be|not\s+${time}been)|hasn't\s+${time}been)\s+"
    $publicationAction = '(?:published|released|shipped)'
    $negation = "(?:isn't\s+|is\s+${time}not\s+)$time"
    $statusLabel = "(?:status|nuget(?: package)?|$publication(?: status)?)\s*:\s*"
    $unavailable = "(?:${negation}available|is\s+${time}unavailable)"
    $availability = "(?:$unavailable|${future}(?:(?:be|become) available|be made available)|${unpublished}made available)"
    $plannedRelease = "(?:$package\s+${time}is\s+${time}$plans\s+for\s+(?:publication|release)\b|" +
        "$publication\s+${time}is\s+${time}$plans\b(?:\s+to (?:begin|start)\b)?)"
    $unfinishedStatus = @(
        "^(?:$statusLabel)?$waiting\s+$approval"
        "^${statusLabel}pending\b"
        "$publication(?:\s+status)?[\s:=/-]+${time}(?:is\s+$time)?$waiting\b"
        "$package\s+${time}(?:is\s+$time)?$waiting\s+$approval"
        "$subject\s+${time}${future}(?:be\s+$publicationAction|ship)\b"
        "$subject\s+${time}(?:$unpublished|$negation)$publicationAction\b"
        '\bnot (?:yet )?(?:been )?(?:published|released)\b'
        $plannedRelease
        "$publication\s+${time}(?:will\s+(?:follow|require|wait for)|requires)\s+$approval"
        "(?:$subject\s+${time}$availability|^(?:$statusLabel)?not yet available)\b"
    ) -join '|'

    $dotnetVersion = '\.net \d+(?:\.\d+)*'
    $platformOrFeature = '(?:native aot|trimming|single-file publishing|windows|linux|macos|android|ios|' +
        "\.net(?: framework| standard)?(?: \d+(?:\.\d+)*)?|(?:un)?supported (?:platforms?|runtimes?|frameworks?))"
    $scope = "(?:on|for|with|when (?:using|targeting))\s+$platformOrFeature(?: only)?"
    $timePoint = '(?:today|tomorrow|next (?:week|month|year)|\d{4}-\d{2}-\d{2})'
    $simpleTime = "(?:$timeWord|later|soon|temporarily|at (?:present|the moment|this time)|" +
        "(?:(?:until|after|before|by|on|for)\s+)?$timePoint|" +
        "(?:until|after|before|by)\s+$dotnetVersion(?![\d.]|\s+(?:on|for|with)\b))"
    $neutral = "(?:$simpleTime|(?:on|from)\s+nuget(?:\.org)?|for installation|to install)"
    $separator = '(?:,\s*|\s+)(?:(?:and|or)\s+)?'
    $plainQualifiers = "(?:$neutral$separator)*$scope(?:$separator(?:$neutral|$scope))*"
    $scopeGroup = "(?:$scope|\(\s*(?:$platformOrFeature(?: only)?|$plainQualifiers)\s*\))"
    $neutralGroup = "(?:$neutral|\(\s*$neutral\s*\))"
    $qualifiers = "(?:$neutralGroup$separator)*$scopeGroup(?:$separator(?:$neutralGroup|$scopeGroup))*"
    $subjectLead = '(?:(?:the|this|our|first|initial|public|nuget)\s+)*'

    # A short declarative timing clause can follow a limit. It cannot supply the limit.
    $timingEvent = "(?:until|after|before)\s+(?:[\w-]+\s+){1,4}" +
        "(?:(?:on|for)\s+$platformOrFeature\s+)?(?:completes?|finishes?|passes?|ships?|" +
        'is\s+(?:added|available|published|released))'
    $leadingLimit = "^$qualifiers(?:\s+$timingEvent,|,?)\s+$subjectLead$"
    $trailingLimit = "^\s*,?\s*$qualifiers(?:\s+$timingEvent)?\s*$"
    # Only contiguous qualifiers can establish scope before a separate assertion or instruction.
    $contiguousQualifiers = "(?:$neutralGroup\s+)*$scopeGroup(?:\s+(?:$neutralGroup|$scopeGroup))*"
    $followingClause = '\s*[,—–:]|\s+(?:\(|(?:and|or|while|but|because|although|so(?! far\b))\b)'
    $limitBeforeBoundary = "^\s+$contiguousQualifiers(?:\s+$timingEvent)?(?=$followingClause)"
    $previousClause = '\s*[—–:]\s*|,?\s+(?:but|because|although|so(?! far\b))\s+|,\s+(?:and|or|while)\s+'
    foreach ($sentence in $text -split '[.!?](?=\s|$)|;') {
        $sentence = $sentence.Trim()
        foreach ($status in [regex]::Matches($sentence, $unfinishedStatus, 'IgnoreCase')) {
            $lead = ($sentence.Substring(0, $status.Index) -split $previousClause)[-1]
            if ($lead -match $leadingLimit) { continue }

            $tail = $sentence.Substring($status.Index + $status.Length)
            if ($tail -match $trailingLimit -or $tail -match $limitBeforeBoundary) { continue }
            return $true
        }
    }
    return $false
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
    [switch] $Finalized
) {
    $document = "The $Surface README"
    $markdown = [Markdig.Markdown]::Parse($Readme, $readmeMarkdownPipeline)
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
                    if (Test-UnfinishedReadmeStatus $text $PackageId) {
                        throw "Finalize the $Surface README before tagging. Remove pending release wording or attach the compatibility limit to the status statement."
                    }
                    foreach ($node in Get-MarkdownInlines $leaf.Inline) {
                        if ($node -is [Markdig.Syntax.Inlines.LinkInline] -and $node.IsImage) {
                            $status = Get-ReadmeImageStatus $node.Url
                            if ((Test-UnfinishedReadmeStatus $status $PackageId) -or
                                (Test-UnfinishedReadmeStatus (Get-VisibleText $node $document) $PackageId)) {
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
    [switch] $Finalized
) {
    $rootExamples = @(Get-ReadmeExamples $RootReadme 'repository' $PackageId $Version -Finalized:$Finalized)
    $packedExamples = @(Get-ReadmeExamples $PackedReadme 'packed' $PackageId $Version -Finalized:$Finalized)
    for ($index = 0; $index -lt $packedExamples.Count; $index++) {
        if ($packedExamples[$index] -cne $rootExamples[$index]) {
            throw "C# example $($index + 1) differs between the repository README and packed README."
        }
    }
    return $packedExamples
}

function Assert-ReleaseContract(
    [string] $Tag, [string] $PackageId, [string] $Version, [string] $Changelog,
    [string] $RootReadme, [string] $PackedReadme
) {
    if ($Tag -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or $Tag.Substring(1) -cne $Version) {
        throw 'The release tag must be vMAJOR.MINOR.PATCH and match the package version.'
    }

    $notes = Get-ReleaseNotes $Version $Changelog
    Get-MatchingReadmeExamples $RootReadme $PackedReadme $PackageId $Version -Finalized | Out-Null
    return $notes
}
