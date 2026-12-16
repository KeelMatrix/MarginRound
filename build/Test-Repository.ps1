param(
    [Parameter(Mandatory)] [string] $Project,
    [Parameter(Mandatory)] [string] $Scratch
)

$ErrorActionPreference = 'Stop'
$propertyNames = 'IsPackable,PackageId,TargetFrameworks,Version,PackageVersion,AssemblyVersion,FileVersion,Authors,Copyright,Description,PackageLicenseExpression,RepositoryUrl,PackageProjectUrl,RepositoryType,PublishRepositoryUrl,PackageReadmeFile,PackageIcon,PackageTags,IncludeSymbols,SymbolPackageFormat,DebugType,GenerateDocumentationFile'
$evaluation = dotnet msbuild $Project -nologo "-getProperty:$propertyNames" -getItem:None
if ($LASTEXITCODE) { throw 'Could not evaluate package metadata.' }
$evaluation = $evaluation | ConvertFrom-Json
$p = $evaluation.Properties
$expected = @{
    IsPackable = 'true'
    PackageId = 'KeelMatrix.MarginRound'
    TargetFrameworks = 'net8.0;netstandard2.0'
    Authors = 'KeelMatrix'
    Copyright = 'Copyright (c) 2026 KeelMatrix'
    Description = 'Round decimal tables while preserving caller-specified row and column totals.'
    PackageLicenseExpression = 'MIT'
    RepositoryUrl = 'https://github.com/KeelMatrix/MarginRound'
    PackageProjectUrl = 'https://github.com/KeelMatrix/MarginRound'
    RepositoryType = 'git'
    PublishRepositoryUrl = 'true'
    PackageReadmeFile = 'README.md'
    PackageIcon = 'icon.png'
    PackageTags = 'rounding;matrix;decimal;allocation;row-totals;column-totals;dotnet;keelmatrix-public-product;keelmatrix-primary'
    IncludeSymbols = 'true'
    SymbolPackageFormat = 'snupkg'
    DebugType = 'portable'
    GenerateDocumentationFile = 'true'
}
foreach ($key in $expected.Keys) {
    if ($p.$key -cne $expected[$key]) { throw "Unexpected evaluated package property $key." }
}
if ($p.PackageVersion -cnotmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$' -or
    $p.PackageVersion -cne $p.Version -or $p.AssemblyVersion -cne "$($p.Version).0" -or
    $p.FileVersion -cne $p.AssemblyVersion) { throw 'Inconsistent package and assembly versions.' }

$config = Get-Content -LiteralPath keelmatrix.website.json -Raw | ConvertFrom-Json -AsHashtable
$package = $config.packages[$p.PackageId]
if ($config.schemaVersion -ne 1 -or $config.Count -ne 2 -or $config.packages.Count -ne 1 -or
    $package.Count -ne 2 -or $package.visibility -cne 'public-product' -or $package.role -cne 'primary') {
    throw 'The website manifest must classify only the shipping package as a primary public product.'
}

$icons = @($evaluation.Items.None | Where-Object { $_.Pack -eq 'true' -and $_.FullPath -like '*.png' })
$rootIcon = Join-Path (Get-Location) 'icon.png'
if ($icons.Count -ne 1 -or $icons[0].FullPath -cne $rootIcon -or $icons[0].PackagePath -cne '/') {
    throw 'Only the repository-root icon.png can be used as the package icon.'
}
$trackedIcons = @(git ls-files -- 'icon.png' ':(glob)**/icon.png')
if ($LASTEXITCODE -or @($trackedIcons | Where-Object { $_ -cne 'icon.png' }).Count) {
    throw 'A project-local icon copy is unexpected.'
}
Write-Host "Evaluated package icon: $($icons[0].Identity) -> $rootIcon -> icon.png; tracked: $($trackedIcons.Count)."

$projects = @(git ls-files -- '*.csproj')
if ($LASTEXITCODE) { throw 'Could not inspect the tracked project graph.' }
foreach ($other in $projects | Where-Object { $_ -cne $Project }) {
    $packable = dotnet msbuild $other -nologo -getProperty:IsPackable
    if ($LASTEXITCODE -or $packable -cne 'false') { throw "Unexpected packable project $other." }
}

function Assert-IdeFilesIgnored([string] $Repository) {
    $paths = '.vs/index', '.idea/workspace.xml', 'src/test.csproj.user', 'src/local.suo',
        'src/config.userprefs', 'TestResults/run.trx', 'src/host.log'
    $matches = @(git -C $Repository check-ignore --no-index -v -- @paths)
    if ($LASTEXITCODE -or @($matches | Where-Object { $_ -cmatch '^\.gitignore:' }).Count -ne $paths.Count) {
        throw 'The repository .gitignore must cover generated IDE and test files.'
    }
}

Assert-IdeFilesIgnored (Get-Location).Path
$fixture = Join-Path $Scratch 'ignore-contract'
New-Item -Path $fixture -ItemType Directory | Out-Null
git -C $fixture init -q
if ($LASTEXITCODE) { throw 'Could not prepare the ignore test repository.' }
(Get-Content -LiteralPath .gitignore | Where-Object { $_ -cne '.vs/' }) |
    Set-Content -LiteralPath (Join-Path $fixture '.gitignore')
try {
    Assert-IdeFilesIgnored $fixture
    throw 'The ignore control unexpectedly accepted a missing pattern.'
} catch {
    if ($_.Exception.Message -cne 'The repository .gitignore must cover generated IDE and test files.') { throw }
}
Write-Host 'IDE ignore validation rejected the missing .vs pattern.'
return $p
