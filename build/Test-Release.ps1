param(
    [Parameter(Mandatory)] [string] $Tag,
    [Parameter(Mandatory)] [string] $PackageDirectory,
    [string] $NotesFile
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ReleaseContract.ps1')

$project = Join-Path $PSScriptRoot '../src/KeelMatrix.MarginRound/KeelMatrix.MarginRound.csproj'
$version = dotnet msbuild $project -nologo -getProperty:PackageVersion
if ($LASTEXITCODE) { throw 'Could not evaluate the release package version.' }
$root = Split-Path $PSScriptRoot
$archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $PackageDirectory "KeelMatrix.MarginRound.$version.nupkg"))
try {
    $reader = [IO.StreamReader]::new($archive.GetEntry('README.md').Open())
    try { $packedReadme = $reader.ReadToEnd() } finally { $reader.Dispose() }
    $reader = [IO.StreamReader]::new($archive.GetEntry('KeelMatrix.MarginRound.nuspec').Open())
    try { [xml] $nuspec = $reader.ReadToEnd() } finally { $reader.Dispose() }

    if ($nuspec.package.metadata.version -cne $version -or $nuspec.package.metadata.icon -cne 'icon.png' -or
        $null -eq $archive.GetEntry('icon.png')) {
        throw 'A release requires the real package and a matching nuspec version and icon.'
    }

    $changelog = Get-Content -LiteralPath "$root/CHANGELOG.md" -Raw
    $rootReadme = Get-Content -LiteralPath "$root/README.md" -Raw
    $notes = Assert-ReleaseContract $Tag $version $changelog $rootReadme $packedReadme
    if ($NotesFile) { Set-Content -LiteralPath $NotesFile -Value $notes }

    Write-Host "Release documentation and package agree with $Tag."
} finally { $archive.Dispose() }
