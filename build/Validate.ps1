param(
    [switch] $LocalPackageProbe,
    [switch] $AllowMissingIcon,
    [string] $Scratch,
    [ValidateSet('net10.0', 'net11.0')] [string[]] $Frameworks = @('net10.0', 'net11.0')
)

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)
$project = 'src/KeelMatrix.MarginRound/KeelMatrix.MarginRound.csproj'
$solution = 'KeelMatrix.MarginRound.slnx'

function Invoke-Dotnet([string[]] $Command) {
    $watch = [Diagnostics.Stopwatch]::StartNew()
    Write-Host "dotnet $($Command -join ' ')"
    & dotnet @Command
    if ($LASTEXITCODE) { throw "dotnet $($Command[0]) failed with exit code $LASTEXITCODE." }
    Write-Host ('Completed in {0:F2} s.' -f $watch.Elapsed.TotalSeconds)
}

if (-not $Scratch) {
    $parent = [IO.Path]::GetTempPath()
    $Scratch = Join-Path $parent ("marginround-" + [guid]::NewGuid().ToString('N'))
}
$Scratch = [IO.Path]::GetFullPath($Scratch)
if (Test-Path -LiteralPath $Scratch) { throw 'Use a fresh validation directory.' }
New-Item -Path $Scratch -ItemType Directory | Out-Null
if ($LocalPackageProbe -and $env:GITHUB_ACTIONS -eq 'true') {
    throw 'Use the committed icon state for CI validation.'
}
$trackedIcon = @(git ls-tree --name-only HEAD -- icon.png)
if ($LASTEXITCODE) { throw 'Could not inspect the committed icon path.' }
$probe = $LocalPackageProbe -or
    ($AllowMissingIcon -and $trackedIcon.Count -eq 0 -and -not (Test-Path -LiteralPath icon.png))

$sdk = (Resolve-Path global.json).Path
$revision = git rev-parse HEAD
if ($LASTEXITCODE) { throw 'Could not identify the repository commit.' }
Write-Host "Validating $revision in $Scratch"
Invoke-Dotnet @('--version')
Invoke-Dotnet @('--list-runtimes')
$properties = & "$PSScriptRoot/Test-Repository.ps1" -Project $project -Scratch $Scratch
& "$PSScriptRoot/Test-ReleaseContract.ps1"
Invoke-Dotnet @('restore', $solution, '--configfile', 'NuGet.config', '--packages', (Join-Path $Scratch 'restore'),
    '--no-http-cache', '-p:NuGetAuditMode=all', '-warnaserror:NU1900,NU1901,NU1902,NU1903,NU1904,NU1905')
Invoke-Dotnet @('format', $solution, '--no-restore', '--verify-no-changes')
Invoke-Dotnet @('build', $solution, '-c', 'Release', '--no-restore', '--no-incremental', '-p:ContinuousIntegrationBuild=true')
foreach ($framework in $Frameworks) {
    Invoke-Dotnet @('test', $solution, '-c', 'Release', '-f', $framework, '--no-build', '--no-restore',
        '--logger', 'console;verbosity=detailed')
}

$packageDirectory = Join-Path $Scratch 'packages'
$pack = @('pack', $project, '-c', 'Release', '--no-build', '--no-restore', '-o', $packageDirectory)
if ($probe) {
    Write-Host 'Creating an icon-free package probe for development checks.'
    $pack += '-p:PackageValidationProbe=true'
}
Invoke-Dotnet $pack
& "$PSScriptRoot/Test-Package.ps1" -PackageDirectory $packageDirectory -Properties $properties -Revision $revision -LocalPackageProbe:$probe
& "$PSScriptRoot/Test-Consumer.ps1" -PackageDirectory $packageDirectory -PackageId $properties.PackageId -Version $properties.PackageVersion `
    -Revision $revision -Scratch (Join-Path $Scratch 'consumer') -Sdk $sdk -Frameworks $Frameworks
Write-Host "Validated artifacts in $packageDirectory."
