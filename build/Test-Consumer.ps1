param(
    [Parameter(Mandatory)] [string] $PackageDirectory,
    [Parameter(Mandatory)] [string] $PackageId,
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $Revision,
    [Parameter(Mandatory)] [string] $Scratch,
    [Parameter(Mandatory)] [string] $Sdk,
    [string[]] $Frameworks = @('net10.0', 'net11.0')
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ReleaseContract.ps1')
$archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $PackageDirectory "$PackageId.$Version.nupkg"))
try {
    $reader = [IO.StreamReader]::new($archive.GetEntry('README.md').Open())
    try { $packedReadme = $reader.ReadToEnd() } finally { $reader.Dispose() }
} finally { $archive.Dispose() }

$rootReadme = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot '../README.md')
$examples = Get-MatchingReadmeExamples $rootReadme $packedReadme $PackageId $Version
$expectedOutput = @(
    "Success`n0.01"
    "JointlyInfeasible`nTrue"
    'cells'
)

# Exercise the selected asset/runtime and tie goldens in a separate program.
$assetCheck = @'
using System;
using KeelMatrix.MarginRound;

var expectedFramework = args[0];
var assembly = typeof(MarginRounder).Assembly;
var target = (System.Runtime.Versioning.TargetFrameworkAttribute)Attribute.GetCustomAttribute(
    assembly, typeof(System.Runtime.Versioning.TargetFrameworkAttribute))!;
if (target.FrameworkName != expectedFramework || Environment.Version.Major.ToString() != args[1])
    throw new InvalidOperationException($"Unexpected asset/runtime: {target.FrameworkName}, {Environment.Version}.");
var fileVersion = (System.Reflection.AssemblyFileVersionAttribute)Attribute.GetCustomAttribute(
    assembly, typeof(System.Reflection.AssemblyFileVersionAttribute))!;
var informational = (System.Reflection.AssemblyInformationalVersionAttribute)Attribute.GetCustomAttribute(
    assembly, typeof(System.Reflection.AssemblyInformationalVersionAttribute))!;
if (assembly.GetName().Version?.ToString() != args[2] || fileVersion.Version != args[2] ||
    informational.InformationalVersion != args[3])
    throw new InvalidOperationException("Unexpected assembly version or source revision.");

var tied = MarginRounder.Round(new decimal[,] { { -0.5m, -0.5m }, { -0.5m, -0.5m } },
    new decimal[] { -1m, -1m }, new decimal[] { -1m, -1m }, 0).Table!;
if (tied[0, 0] != 0 || tied[0, 1] != -1 || tied[1, 0] != -1 || tied[1, 1] != 0 ||
    tied.TotalAbsoluteError != 2 || tied.TiePolicy != "ordered-ssp-v1")
    throw new InvalidOperationException("Unexpected negative tie result.");

var rerouted = MarginRounder.Round(new decimal[,] { { 0.5m, 0.5m, 0m }, { 0.5m, 0m, 0.5m } },
    new decimal[] { 1m, 1m }, new decimal[] { 1m, 1m, 0m }, 0).Table!;
if (rerouted[0, 0] != 0 || rerouted[0, 1] != 1 || rerouted[0, 2] != 0 ||
    rerouted[1, 0] != 1 || rerouted[1, 1] != 0 || rerouted[1, 2] != 0)
    throw new InvalidOperationException("Unexpected rerouted tie result.");

// Reversing the columns changes which original cells round up.
var ordered = MarginRounder.Round(new decimal[,] { { 0.005m, 0.015m }, { 0.025m, 0.035m } },
    new decimal[] { 0.02m, 0.06m }, new decimal[] { 0.03m, 0.05m }, 2).Table!;
var reordered = MarginRounder.Round(new decimal[,] { { 0.015m, 0.005m }, { 0.035m, 0.025m } },
    new decimal[] { 0.02m, 0.06m }, new decimal[] { 0.05m, 0.03m }, 2).Table!;
if (ordered[0, 0] != 0.01m || ordered[0, 1] != 0.01m || ordered[1, 0] != 0.02m || ordered[1, 1] != 0.04m ||
    reordered[0, 0] != 0.02m || reordered[0, 1] != 0m || reordered[1, 0] != 0.03m || reordered[1, 1] != 0.03m ||
    ordered.TotalAbsoluteError != 0.02m || reordered.TotalAbsoluteError != 0.02m ||
    ordered.TiePolicy != "ordered-ssp-v1" || reordered.TiePolicy != ordered.TiePolicy)
    throw new InvalidOperationException("Unexpected result after reordering tied columns.");
'@

New-Item -Path $Scratch -ItemType Directory | Out-Null
Copy-Item -LiteralPath $Sdk -Destination $Scratch
$escapedSource = [Security.SecurityElement]::Escape($PackageDirectory)

foreach ($framework in $Frameworks) {
    foreach ($asset in @('net8.0', 'netstandard2.0')) {
        $directory = Join-Path $Scratch "$framework-$asset"
        New-Item -Path $directory -ItemType Directory | Out-Null
        Push-Location $directory
        try {
            $programFile = Join-Path $directory 'Program.cs'
            Set-Content -LiteralPath NuGet.config -Value @"
<configuration>
  <packageSources>
    <clear />
    <add key="local" value="$escapedSource" />
  </packageSources>
</configuration>
"@
            $reference = '<PackageReference Include="{0}" Version="[{1}]" />' -f $PackageId, $Version
            if ($asset -ceq 'netstandard2.0') {
                $packagePathProperty = 'Pkg' + $PackageId.Replace('.', '_')
                $reference = @"
<PackageReference Include="$PackageId" Version="[$Version]" GeneratePathProperty="true" ExcludeAssets="compile;runtime" />
<Reference Include="`$($packagePathProperty)/lib/netstandard2.0/KeelMatrix.MarginRound.dll" Private="true" />
"@
            }
            Set-Content -LiteralPath Consumer.csproj -Value @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>$framework</TargetFramework>
    <RollForward>LatestPatch</RollForward>
    <OutputType>Exe</OutputType>
    <ImplicitUsings>disable</ImplicitUsings>
    <Nullable>enable</Nullable>
    <TreatWarningsAsErrors>true</TreatWarningsAsErrors>
  </PropertyGroup>
  <ItemGroup>
    $reference
  </ItemGroup>
</Project>
"@
            dotnet restore --configfile NuGet.config --packages (Join-Path $directory 'cache') --no-http-cache
            if ($LASTEXITCODE) { throw "Consumer restore failed for $framework/$asset." }

            $assets = Get-Content -LiteralPath obj/project.assets.json -Raw | ConvertFrom-Json -AsHashtable
            $locked = $assets.targets[$framework]
            if ($locked.Count -ne 1 -or -not $locked.Contains("$PackageId/$Version")) {
                throw "Unexpected restored package graph for $framework/$asset."
            }
            if ($asset -ceq 'net8.0' -and -not $locked["$PackageId/$Version"].runtime.Contains("lib/$asset/KeelMatrix.MarginRound.dll")) {
                throw "NuGet did not select the $asset assembly."
            }

            # Compile each extracted snippet as the only source in the consumer project.
            for ($index = 0; $index -lt $examples.Count; $index++) {
                [IO.File]::WriteAllText($programFile, $examples[$index])
                $actual = @(dotnet run --project Consumer.csproj -c Release --no-restore)
                $exampleLabel = "README example $($index + 1) for $framework/$asset"
                if ($LASTEXITCODE) {
                    throw "$exampleLabel failed to compile or run. Output: $($actual -join ', ')"
                }
                if (($actual -join "`n") -cne $expectedOutput[$index]) {
                    throw "$exampleLabel produced unexpected output: $($actual -join ', ')"
                }
                Write-Host "$($exampleLabel): $($actual -join ', ')"
            }

            [IO.File]::WriteAllText($programFile, $assetCheck)
            $expectedFramework = if ($asset -ceq 'net8.0') { '.NETCoreApp,Version=v8.0' } else { '.NETStandard,Version=v2.0' }
            $runtimeMajor = ([version]($framework.Substring(3))).Major
            dotnet run --project Consumer.csproj -c Release --no-restore -- $expectedFramework $runtimeMajor "$Version.0" "$Version+$Revision"
            if ($LASTEXITCODE) { throw "Consumer assembly, runtime or tie check failed for $framework/$asset." }
            Write-Host "Verified assembly, runtime and ties for $framework/$asset from local NuGet."
        } finally { Pop-Location }
    }
}
