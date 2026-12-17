param(
    [Parameter(Mandatory)] [string] $Tag,
    [Parameter(Mandatory)] [string] $PackageDirectory,
    [string] $NotesFile
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ReleaseContract.ps1')

$project = Join-Path $PSScriptRoot '../src/KeelMatrix.MarginRound/KeelMatrix.MarginRound.csproj'
$evaluation = dotnet msbuild $project -nologo -getProperty:PackageId,PackageVersion,TargetFrameworks
if ($LASTEXITCODE) { throw 'Could not evaluate the release package identity.' }
$properties = ($evaluation | ConvertFrom-Json).Properties
$packageId = $properties.PackageId
$version = $properties.PackageVersion
$root = Split-Path $PSScriptRoot
$archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $PackageDirectory "$packageId.$version.nupkg"))
try {
    $reader = [IO.StreamReader]::new($archive.GetEntry("$packageId.nuspec").Open())
    try { [xml] $nuspec = $reader.ReadToEnd() } finally { $reader.Dispose() }

    $metadata = $nuspec.package.metadata
    if ($metadata.id -cne $packageId -or $metadata.version -cne $version -or
        $metadata.readme -cne 'README.md' -or $null -eq $archive.GetEntry($metadata.readme)) {
        throw 'The package must have the matching nuspec ID, version and README.'
    }
    $reader = [IO.StreamReader]::new($archive.GetEntry($metadata.readme).Open())
    try { $packedReadme = $reader.ReadToEnd() } finally { $reader.Dispose() }

    $changelog = Get-Content -LiteralPath "$root/CHANGELOG.md" -Raw
    $rootReadme = Get-Content -LiteralPath "$root/README.md" -Raw
    $notes = Assert-ReleaseContract $Tag $packageId $version $changelog $rootReadme $packedReadme $properties.TargetFrameworks
    if ($metadata.icon -cne 'icon.png' -or $null -eq $archive.GetEntry('icon.png')) {
        throw 'A release requires the real package and a matching nuspec icon.'
    }
    if ($NotesFile) { Set-Content -LiteralPath $NotesFile -Value $notes }

    Write-Host "Release documentation and package agree with $Tag."
} finally { $archive.Dispose() }
