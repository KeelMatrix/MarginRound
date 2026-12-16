param(
    [Parameter(Mandatory)] [string] $PackageDirectory,
    [Parameter(Mandatory)] [pscustomobject] $Properties,
    [Parameter(Mandatory)] [string] $Revision,
    [switch] $LocalPackageProbe
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Reflection.Metadata

function Read-Entry($archive, [string] $name) {
    $entry = $archive.GetEntry($name)
    if ($null -eq $entry) { throw "Missing archive entry $name." }
    $reader = [IO.StreamReader]::new($entry.Open())
    try { $reader.ReadToEnd() } finally { $reader.Dispose() }
}

function Assert-SourceLink($entry, [string] $commit) {
    $source = $entry.Open()
    $stream = [IO.MemoryStream]::new()
    try {
        try { $source.CopyTo($stream) } finally { $source.Dispose() }
        $stream.Position = 0
        $provider = [System.Reflection.Metadata.MetadataReaderProvider]::FromPortablePdbStream(
            $stream, [System.Reflection.Metadata.MetadataStreamOptions]::PrefetchMetadata, 0)
        try {
            $metadata = $provider.GetMetadataReader([System.Reflection.Metadata.MetadataReaderOptions]::Default, $null)
            $sourceLinkGuid = [guid]'cc110556-a091-4d38-9fec-25ab9a351a6a'
            $records = @($metadata.CustomDebugInformation | ForEach-Object {
                $record = $metadata.GetCustomDebugInformation($_)
                if ($metadata.GetGuid($record.Kind) -eq $sourceLinkGuid) { $record }
            })
            if ($records.Count -ne 1) { throw "Expected one SourceLink record in $($entry.FullName)." }
            $document = [Text.Encoding]::UTF8.GetString($metadata.GetBlobBytes($records[0].Value)) |
                ConvertFrom-Json -AsHashtable
            $mapping = @($document.documents.Values)
            $expected = "https://raw.githubusercontent.com/KeelMatrix/MarginRound/$commit/*"
            if ($mapping.Count -ne 1 -or $mapping[0] -cne $expected) {
                throw "Unexpected SourceLink mapping in $($entry.FullName): $mapping"
            }
            Write-Host "Portable symbols and SourceLink: $($entry.FullName) @ $commit"
        } finally { $provider.Dispose() }
    } finally { $stream.Dispose() }
}

function Assert-PackedIcon($archive, $metadata) {
    if ($metadata.icon -cne 'icon.png') { throw 'Incorrect nuspec icon path.' }
    $icon = $archive.GetEntry('icon.png')
    if ($icon.Length -gt 200000 -or $icon.Length -lt 24) { throw 'Invalid icon size.' }
    $stream = $icon.Open()
    try {
        [byte[]] $header = [byte[]]::new(24)
        $stream.ReadExactly($header)
        if ([Convert]::ToHexString($header) -cne '89504E470D0A1A0A0000000D494844520000020000000200') {
            throw 'Expected a 512×512 PNG icon.'
        }
    } finally { $stream.Dispose() }

    $stream = $icon.Open()
    try { $hash = Get-FileHash -InputStream $stream -Algorithm SHA256 } finally { $stream.Dispose() }
    $disk = Get-FileHash -LiteralPath 'icon.png' -Algorithm SHA256
    $trackedIcon = @(git ls-tree --name-only HEAD -- icon.png)
    if ($LASTEXITCODE -or $trackedIcon.Count -ne 1 -or $trackedIcon[0] -cne 'icon.png') {
        throw 'The repository-root icon must be committed.'
    }
    $iconStatus = @(git status --porcelain=v1 -- icon.png)
    if ($LASTEXITCODE -or $iconStatus.Count -ne 0 -or $hash.Hash -cne $disk.Hash) {
        throw 'The archive icon must match the committed repository-root file.'
    }
    Write-Host "icon.png: 512×512, $($icon.Length) bytes, SHA-256 $($hash.Hash)"
}

$id = $Properties.PackageId
$base = "$id.$($Properties.PackageVersion)"
$files = @(Get-ChildItem -LiteralPath $PackageDirectory -File)
if ($files.Count -ne 2 -or "$base.nupkg" -cnotin $files.Name -or "$base.snupkg" -cnotin $files.Name) {
    throw "Expected only $base.nupkg and $base.snupkg."
}

$common = "$id.nuspec", '_rels/.rels', '[Content_Types].xml', 'package/services/metadata/core-properties/nuget.psmdcp'
$assets = 'net8.0', 'netstandard2.0'
foreach ($file in $files) {
    $archive = [IO.Compression.ZipFile]::OpenRead($file.FullName)
    try {
        $symbols = $file.Extension -ceq '.snupkg'
        $entries = @($common)
        foreach ($asset in $assets) {
            if ($symbols) { $entries += "lib/$asset/$id.pdb" }
            else { $entries += "lib/$asset/$id.dll", "lib/$asset/$id.xml" }
        }
        if (-not $symbols) {
            $entries += 'README.md', 'LICENSE'
            if (-not $LocalPackageProbe) { $entries += 'icon.png' }
        }
        $differences = Compare-Object $entries @($archive.Entries.FullName) -CaseSensitive
        if ($differences) { throw "Package entries differ: $($differences | Out-String)" }

        [xml] $manifest = Read-Entry $archive "$id.nuspec"
        $actual = $manifest.package.metadata
        $identity = @{
            id = $id
            version = $Properties.PackageVersion
            projectUrl = $Properties.PackageProjectUrl
            description = $Properties.Description
            copyright = $Properties.Copyright
            tags = ($Properties.PackageTags -split ';') -join ' '
        }
        foreach ($key in $identity.Keys) {
            if ($actual.$key -cne $identity[$key]) { throw "Unexpected $key in $($file.Name)." }
        }
        if ($actual.repository.type -cne 'git' -or $actual.repository.url -cne $Properties.RepositoryUrl -or
            $actual.repository.commit -cne $Revision) { throw "Incorrect repository provenance in $($file.Name)." }

        $groups = @($actual.dependencies.group)
        if ($groups.Count -ne 2 -or 'net8.0' -cnotin $groups.targetFramework -or
            '.NETStandard2.0' -cnotin $groups.targetFramework -or
            $null -ne $actual.dependencies.dependency -or @($groups | Where-Object dependency).Count) {
            throw "Expected two dependency groups without package dependencies in $($file.Name)."
        }

        if ($symbols) {
            if ($actual.packageTypes.packageType.name -cne 'SymbolsPackage') { throw 'Unexpected symbol package type.' }
            foreach ($asset in $assets) { Assert-SourceLink ($archive.GetEntry("lib/$asset/$id.pdb")) $Revision }
        } else {
            if ($actual.authors -cne $Properties.Authors -or $actual.license.'#text' -cne 'MIT' -or
                $actual.license.type -cne 'expression' -or $actual.readme -cne 'README.md') {
                throw 'Incorrect author, license or README metadata.'
            }
            foreach ($asset in $assets) {
                [xml] $docs = Read-Entry $archive "lib/$asset/$id.xml"
                if ($docs.doc.assembly.name -cne $id -or
                    @($docs.doc.members.member | Where-Object name -Like 'M:KeelMatrix.MarginRound.MarginRounder.Round(*').Count -ne 1) {
                    throw "Missing public XML documentation for $asset."
                }
            }
            if ((Read-Entry $archive 'LICENSE') -cne (Get-Content -LiteralPath LICENSE -Raw)) {
                throw 'The packed license differs from the repository license.'
            }
            if ((Read-Entry $archive 'README.md') -cne (Get-Content -LiteralPath "src/$id/README.md" -Raw)) {
                throw 'The packed README differs from the source package README.'
            }
            if ($LocalPackageProbe -and $null -ne $actual.icon) { throw 'The local probe unexpectedly declared an icon.' }
            if (-not $LocalPackageProbe) { Assert-PackedIcon $archive $actual }
        }

        Write-Host "$($file.Name): $($archive.Entries.Count) entries, no package dependencies."
    } finally { $archive.Dispose() }
}
