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

function Get-ReadmeStatusParts([string] $Sentence, [string] $Parenthesis, [string] $PlatformList) {
    $start = 0
    $separator = ''
    $conjunction = ''
    $boundaries = "$Parenthesis|$PlatformList|" +
        '(?:(?<separator>[—–:,]|(?<=\s)-(?=\s))(?:\s*(?<conjunction>and|or|but|while)\b)?|' +
        '\b(?<conjunction>and|or|but|while|because|although|so(?! far\b))\b)'
    foreach ($boundary in [regex]::Matches($Sentence, $boundaries, 'IgnoreCase')) {
        if (-not ($boundary.Groups['separator'].Success -or $boundary.Groups['conjunction'].Success)) { continue }
        [pscustomobject]@{
            Text = $Sentence.Substring($start, $boundary.Index - $start)
            Separator = $separator
            Conjunction = $conjunction
        }
        $separator = $boundary.Groups['separator'].Value
        $conjunction = $boundary.Groups['conjunction'].Value
        $start = $boundary.Index + $boundary.Length
    }
    [pscustomobject]@{
        Text = $Sentence.Substring($start)
        Separator = $separator
        Conjunction = $conjunction
    }
}

function Test-UnfinishedReadmeStatus([string] $Text, [string] $PackageId) {
    $text = ($Text -replace '\s+', ' ' -replace '\u2019', "'").Trim()
    $marker = '\b(?:unreleased|pre[ -]?release|coming[ -]soon|under active development|work in progress|' +
        'in anticipation of the first public release)\b'
    if ($text -match $marker) { return $true }

    $package = '(?:package|project|' + [regex]::Escape($PackageId) + '|' +
        [regex]::Escape($PackageId.Split('.')[-1]) + ')'
    $artifact = "(?:(?:the|this|our|nuget)\s+)*$package"
    $publication = "(?:release|publication)(?:\s+of\s+$artifact)?"
    $subjectLead = '(?:(?:the|this|our|first|initial|public|nuget)\s+)*'
    $timeWord = '(?:still|currently|presently|yet|now)'
    $time = "(?:$timeWord\s+)*"
    $waiting = '(?:pending|await(?:s|ed|ing)?|waiting (?:for|on))'
    $approval = '(?:(?:final|initial|first|public|nuget)\s+)*(?:approval|publication|release)\b'
    $plans = '(?:set|scheduled|expected|planned)'
    $future = "(?:will|is\s+${time}$plans\s+to)\s+(?:only\s+)?"
    $unpublished = "(?:has\s+${time}(?:yet to be|not\s+${time}been)|hasn't\s+${time}been)\s+"
    $publicationAction = '(?:published|released|shipped)'
    $negation = "(?:(?:isn't|wasn't)\s+|(?:is|was)\s+${time}not\s+)$time"
    $statusLabel = "(?:status|nuget(?: package)?|(?:nuget\s+)?$publication(?: status)?)\s*:\s*"
    $bareNegative = "not\s+${time}(?:available|(?:been\s+)?$publicationAction)"
    $unfinished = "(?:$bareNegative|(?:is\s+$time)?(?:unavailable|unpublished)|$negation(?:available|$publicationAction)|" +
        "${unpublished}(?:made available|$publicationAction)|${future}(?:(?:be|become) available|be made available|be\s+$publicationAction|ship)|" +
        "(?:is\s+$time)?$waiting\s+$approval|is\s+${time}$plans\s+for\s+(?:publication|release))"
    $publicationOnly = "(?:(?:is\s+$time)?$waiting|is\s+${time}$plans(?:\s+to (?:begin|start))?|" +
        "(?:will\s+(?:follow|require|wait for)|requires)\s+$approval)"
    $finished = "(?:is\s+${time}available|(?:is|was|has\s+been)\s+${time}$publicationAction)"
    $status = [regex]::new("\b${time}(?:(?<unfinished>$unfinished)|$finished|(?<publication>$publicationOnly))\b", 'IgnoreCase')
    $standalone = "^${statusLabel}(?:${time}$unfinished\b|pending\b)"
    $dotnetVersion = '\.net \d+(?:\.\d+)*'
    $platformOrFeature = '(?:native aot|trimming|single-file publishing|windows|linux|macos|android|ios|' +
        "\.net(?: framework| standard)?(?: \d+(?:\.\d+)*)?|(?:un)?supported (?:platforms?|runtimes?|frameworks?))"
    $scopeIntro = '(?:on|for|with|when (?:using|targeting))'
    $scope = "$scopeIntro\s+$platformOrFeature(?: only)?"
    $parenthesis = '\((?>[^()]|\((?<depth>)|\)(?<-depth>))*(?(depth)(?!))\)'
    $word = "(?:\.net|[\w][\w.'-]*)"
    $platformAnnotation = "\s+$parenthesis"
    $platformName = "$platformOrFeature(?:$platformAnnotation)?"
    $platformList = "(?<![\w.])$platformName(?:\s+(?:and|or)\s+$platformName)+(?![\w.])"
    $pluralSubject = 'guides|docs|builds|jobs|samples|examples|checkouts'
    $distinct = "guide|documentation|doc|build|job|sample|example|checkout|$pluralSubject"
    $modifierIntro = '(?:for|of|on|in|with|from|about|by|to)'
    # Identify the head before consuming modifiers. A publication wrapper keeps the head of its object.
    $technicalName = "(?:$platformList|$platformName)(?![\w.])"
    $headLead = "(?:(?:$technicalName|(?!(?:$modifierIntro|and|or)\b)$word)\s+)*"
    $head = "$headLead(?:$package|(?<distinct>(?<plural>$pluralSubject)|$distinct))"
    $modifierWord = "(?:$technicalName|$parenthesis|(?!(?:and|or)\b)$word)"
    $namedModifier = "(?:$technicalName|$headLead(?:$package|$distinct)(?:$platformAnnotation)?)"
    $modifier = "(?:\s+$modifierIntro\s+(?:$namedModifier|$modifierWord(?:\s+$modifierWord)*))?"
    $publicationHead = '(?:release|publication)(?: status)?'
    $subject = "(?:(?:$subjectLead(?<publicationHead>release|publication)\s+of\s+)?$head(?:$platformAnnotation)?" +
        "(?:(?:'s)?\s+(?<publicationHead>$publicationHead))?$modifier|$subjectLead$publicationHead)"
    $subjectPattern = [regex]::new("^(?:(?<scope>$scope)\s+)?$subject$", 'IgnoreCase')
    $timePoint = '(?:today|tomorrow|next (?:week|month|year)|\d{4}-\d{2}-\d{2})'
    $simpleTime = "(?:$timeWord|later|soon|temporarily|at (?:present|the moment|this time)|" +
        "(?:(?:until|after|before|by|on|for)\s+)?$timePoint|" +
        "(?:until|after|before|by)\s+$dotnetVersion(?![\d.]|\s+(?:on|for|with)\b))"
    $neutral = "(?:$simpleTime|(?:on|from)\s+nuget(?:\.org)?|for installation|to install)"
    $stack = '(?:,\s*(?:and\s+)?|\s+and\s+|\s+)'
    $plainScoped = "(?:$neutral$stack)*$scope(?:$stack(?:$neutral|$scope))*"
    $scopeGroup = "\(\s*(?:$platformOrFeature(?: only)?|$plainScoped(?:\s+or\s+$plainScoped)*)\s*\)"
    # A completed timing event is a terminal qualifier. Its own platform cannot qualify the package.
    $timingEvent = "(?:until|after|before)\s+(?:[\w-]+\s+){1,4}" +
        "(?:(?:on|for)\s+$platformOrFeature\s+)?(?:completes?|finishes?|passes?|ships?|" +
        'is\s+(?:added|available|published|released))'
    $qualifier = "(?:(?<scope>$scope|$scopeGroup)|$neutral|\(\s*(?:$neutral|$timingEvent)\s*\))"
    $qualifiers = [regex]::new("^(?:$qualifier(?:\s+$qualifier)*(?:\s+$timingEvent)?|$timingEvent)?$", 'IgnoreCase')
    $dangling = "(?:$modifierIntro|until|after|before|when|using|targeting|that)"
    $completeTail = "(?!(?:.*\s)?$dangling$)\S.*"
    $instruction = "^(?:$scope\s*,?\s+)?(?:use|see)\s+(?!(?:$modifierIntro|$simpleTime)\b)$completeTail$"
    $qualifierStart = "^(?:\(\s*)?(?:$scopeIntro|from|until|after|before|by|any|all|every|both)\b"
    # Recognize explicit build activity and auxiliary predicates. A plural noun
    # such as "requirements" can have the same ending as a finite verb.
    $activity = '(?:run|work|pass|fail|complete|finish|succeed|start|stop|compile|build|ship|follow|depend(?=\s+on\s+\S))'
    $presentActivity = '(?:(?:run|work|fail|complete|succeed|start|stop|compile|build|ship|follow)s|' +
        '(?:pass|finish)es|depends(?=\s+on\s+\S))'
    $pastActivity = '(?:(?:work|pass|fail|finish|succeed|start|stopp|shipp|follow)ed|completed|compiled|built|' +
        'depended(?=\s+on\s+\S))'
    $adverb = "(?:$timeWord|only|already|always|never|also|just|[a-z]+ly)"
    $adverbs = "(?:$adverb\s+)*"
    $copula = "(?:am|is|are|was|were)(?:n't)?"
    $auxiliary = "(?:does|do|did|will|would|can|could|may|might|must|should)(?:n't)?|won't|can't"
    $progress = '(?:(?:runn|stopp|shipp|build|work|pass|fail|finish|succeed|start|complet|compil)ing)'
    $state = "(?:$progress|ready|successful|complete|finished|pending|in progress|(?:on|for|with)\s+$platformOrFeature)"
    $auxiliaryPredicate = "(?:(?:$auxiliary)\s+(?:not\s+)?$adverbs(?:$activity|be\s+$state)|" +
        "$copula\s+(?:not\s+)?$adverbs$state|(?:has|have|had)(?:n't)?\s+(?:not\s+)?$adverbs" +
        "(?:run|$pastActivity|been\s+$state))"
    $declaration = "(?:$subject|(?<plural>we|you))\s+$adverbs" +
        "(?:(?(plural)(?(publicationHead)$presentActivity|$activity)|$presentActivity)|ran|$pastActivity|$auxiliaryPredicate)" +
        "\b(?:\s+$completeTail)?"
    $separateClause = "^$declaration$"
    $parentheticalDeclaration = "^(?:$scope\s*,\s*)?$declaration$"

    foreach ($sentence in $text -split '[.!?](?=\s|$)|;') {
        $sentence = $sentence.Trim()
        if ($sentence -match $standalone) { return $true }
        if ($sentence -match '^(?<label>.+?)\s*:\s*pending$' -and $subjectPattern.Match($Matches.label).Groups['distinct'].Success) { continue }
        if (-not $status.IsMatch($sentence)) { continue }

        # Classify the complete pieces before assigning any of them to an assertion.
        $parts = [Collections.Generic.List[object]]::new()
        foreach ($part in Get-ReadmeStatusParts $sentence $parenthesis $platformList) {
            $clause = $part.Text
            $separateParenthesis = $false
            $parentheticals = [regex]::Matches($clause, $parenthesis)
            for ($annotation = $parentheticals.Count - 1; $annotation -ge 0; $annotation--) {
                $parenthetical = $parentheticals[$annotation]
                $inner = $parenthetical.Value.Substring(1, $parenthetical.Length - 2).Trim()
                if ($qualifiers.IsMatch($parenthetical.Value)) { continue }
                if ($status.IsMatch($inner)) {
                    if (Test-UnfinishedReadmeStatus $inner $PackageId) { return $true }
                } elseif ($inner -notmatch $instruction -and $inner -notmatch $parentheticalDeclaration) {
                    continue
                }
                $separateParenthesis = $true
                $clause = $clause.Remove($parenthetical.Index, $parenthetical.Length).Insert($parenthetical.Index, ' ')
            }
            $clause = ($clause -replace '\s+', ' ').Trim()
            $piece = $qualifiers.Match($clause)
            $claim = if (-not $piece.Success) { $status.Match($clause) }
            $explicit = if ($claim.Success) {
                $subjectPattern.Match($clause.Substring(0, $claim.Index).Trim())
            }
            $newClause = $explicit.Success -or $clause -match $instruction -or $clause -match $separateClause
            $parts.Add([pscustomobject]@{
                Text = $clause
                Separator = $part.Separator
                Conjunction = $part.Conjunction
                Qualifier = $piece
                Claim = $claim
                Subject = $explicit
                CanHaveLeadingQualifier = $newClause
                Separate = $newClause -or (-not $clause -and $separateParenthesis)
                ScopeJoin = $part.Conjunction -in @('and', 'or') -or
                    ($part.Separator -eq ',' -and -not $part.Conjunction)
                SharedPredicate = $part.Separator -in @('', ',') -and
                    ($part.Conjunction -in @('and', 'or', 'but') -or ($part.Separator -eq ',' -and -not $part.Conjunction))
            })
        }

        $active = $null
        $lead = $null
        for ($index = 0; $index -lt $parts.Count; $index++) {
            $part = $parts[$index]
            $clause = $part.Text
            $piece = $part.Qualifier
            $claim = $part.Claim
            $explicit = $part.Subject
            $next = if ($index + 1 -lt $parts.Count) { $parts[$index + 1] }
            # A new clause introduced by its own conjunction or parentheses
            # starts there. A preceding limit cannot cross that boundary.
            $frontsNext = $active -and $piece.Groups['scope'].Success -and
                $next.Separator -in ',', ':' -and -not $next.Conjunction -and $next.CanHaveLeadingQualifier
            if ($clause -and $piece.Success -and $part.ScopeJoin -and ($active -or $lead) -and -not $frontsNext) {
                $branch = if ($active) { $active } else { $lead }
                if ($part.Conjunction -eq 'or') {
                    $branch.Ambiguous = $branch.Ambiguous -or -not $branch.Scoped
                    $branch.HasAlternative = $true
                    $branch.Scoped = $false
                }
                $branch.Scoped = $branch.Scoped -or $piece.Groups['scope'].Success
                continue
            }

            $subjectKind = $null
            if ($claim.Success) {
                if ($explicit.Success) {
                    $subjectKind = if ($explicit.Groups['distinct'].Success) { 'distinct' } else { 'package' }
                } elseif ($claim.Index -eq 0 -and $part.SharedPredicate) {
                    $subjectKind = $active.Subject
                }
            }

            $separate = $frontsNext -or $part.Separate
            # Punctuation alone does not turn an unfinished qualifier into a separate clause.
            if ($active -and -not $claim.Success -and -not $separate) {
                $active.Ambiguous = $true
                continue
            }
            if ($active.Unfinished -and (-not $active.Scoped -or $active.Ambiguous)) {
                return $true
            }
            $active = $null
            if ($claim.Success) {
                $tail = $clause.Substring($claim.Index + $claim.Length).Trim()
                $suffix = $qualifiers.Match($tail)
                $unfinishedClaim = $claim.Groups['unfinished'].Success -or $claim.Groups['publication'].Success
                if (($unfinishedClaim -and -not $subjectKind) -or (-not $suffix.Success -and $status.IsMatch($tail))) {
                    return $true
                }
                $attachedLead = $explicit.Success -and $lead
                $ambiguousLead = $attachedLead -and
                    ($part.Separator -notin ',', ':' -or $part.Conjunction -or $lead.Ambiguous -or
                        ($lead.HasAlternative -and -not $lead.Scoped))
                $active = [pscustomobject]@{
                    Subject = $subjectKind
                    Unfinished = $unfinishedClaim -and $subjectKind -ne 'distinct'
                    Scoped = $explicit.Groups['scope'].Success -or $suffix.Groups['scope'].Success -or
                        ($attachedLead -and $lead.Scoped)
                    Ambiguous = -not $suffix.Success -or $ambiguousLead
                    HasAlternative = $false
                }
                $lead = $null
            } else {
                $lead = if ($separate -and -not $frontsNext) { $null }
                elseif ($lead) {
                    $lead.Ambiguous = $true
                    $lead
                } elseif ($piece.Success -or $clause -match $qualifierStart -or $next.ScopeJoin) {
                    [pscustomobject]@{
                        Scoped = $piece.Groups['scope'].Success
                        Ambiguous = -not ($piece.Success -and $clause)
                        HasAlternative = $false
                    }
                }
            }
        }
        if ($active -and $active.Unfinished -and (-not $active.Scoped -or $active.Ambiguous)) { return $true }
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
                        throw "Finalize the $Surface README before tagging. Remove pending release wording or rewrite the status statement with its explicit subject and any compatibility limit."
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
