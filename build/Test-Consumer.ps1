param(
    [Parameter(Mandatory)] [string] $PackageDirectory,
    [Parameter(Mandatory)] [string] $Version,
    [Parameter(Mandatory)] [string] $Revision,
    [Parameter(Mandatory)] [string] $Scratch,
    [Parameter(Mandatory)] [string] $Sdk,
    [string[]] $Frameworks = @('net10.0', 'net11.0')
)

$ErrorActionPreference = 'Stop'
$id = 'KeelMatrix.MarginRound'
$archive = [IO.Compression.ZipFile]::OpenRead((Join-Path $PackageDirectory "$id.$Version.nupkg"))
try {
    $reader = [IO.StreamReader]::new($archive.GetEntry('README.md').Open())
    try { $packedReadme = $reader.ReadToEnd() } finally { $reader.Dispose() }
} finally { $archive.Dispose() }

# Each standalone C# example has its own scope so it can reuse variable names.
$nl = [string][char]10
$fence = [string][char]96 * 3
$pattern = '(?ms)^' + $fence + 'csharp\r?\n(.*?)^' + $fence + '\s*$'
$examples = [regex]::Matches($packedReadme, $pattern)
$rootExamples = [regex]::Matches((Get-Content -Raw -LiteralPath README.md), $pattern)
if ($examples.Count -ne 3 -or $rootExamples.Count -ne 3) { throw 'Expected the three README C# examples.' }

$program = @'
using System;
using System.Globalization;
using KeelMatrix.MarginRound;
'@ + $nl
for ($index = 0; $index -lt $examples.Count; $index++) {
    $example = $examples[$index].Groups[1].Value
    if (($example -replace '\r\n', $nl) -cne ($rootExamples[$index].Groups[1].Value -replace '\r\n', $nl)) {
        throw "README example $($index + 1) differs between the repository and package."
    }
    $statements = $example -replace '(?m)^using [\w.]+;\r?\n', ''
    $program += "{$nl$statements}$nl"
}

# Exercise the selected asset/runtime and additional tie goldens in the same process.
$program += @'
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
$expectedOutput = 'Success|0.01|JointlyInfeasible|True|cells'

foreach ($framework in $Frameworks) {
    foreach ($asset in @('net8.0', 'netstandard2.0')) {
        $directory = Join-Path $Scratch "$framework-$asset"
        New-Item -Path $directory -ItemType Directory | Out-Null
        Push-Location $directory
        try {
            [IO.File]::WriteAllText((Join-Path $directory 'Program.cs'), $program)
            Set-Content -LiteralPath NuGet.config -Value @"
<configuration>
  <packageSources>
    <clear />
    <add key="local" value="$escapedSource" />
  </packageSources>
</configuration>
"@
            $reference = '<PackageReference Include="{0}" Version="[{1}]" />' -f $id, $Version
            if ($asset -ceq 'netstandard2.0') {
                $reference = @'
<PackageReference Include="KeelMatrix.MarginRound" Version="[{VERSION}]" GeneratePathProperty="true" ExcludeAssets="compile;runtime" />
<Reference Include="$(PkgKeelMatrix_MarginRound)/lib/netstandard2.0/KeelMatrix.MarginRound.dll" Private="true" />
'@ -replace '\{VERSION\}', $Version
            }
            Set-Content -LiteralPath Consumer.csproj -Value @"
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>$framework</TargetFramework>
    <RollForward>LatestPatch</RollForward>
    <OutputType>Exe</OutputType>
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
            if ($locked.Count -ne 1 -or -not $locked.Contains("$id/$Version")) {
                throw "Unexpected restored package graph for $framework/$asset."
            }
            if ($asset -ceq 'net8.0' -and -not $locked["$id/$Version"].runtime.Contains("lib/$asset/$id.dll")) {
                throw "NuGet did not select the $asset assembly."
            }

            $expectedFramework = if ($asset -ceq 'net8.0') { '.NETCoreApp,Version=v8.0' } else { '.NETStandard,Version=v2.0' }
            $runtimeMajor = ([version]($framework.Substring(3))).Major
            $actual = @(dotnet run --project Consumer.csproj -c Release --no-restore -- $expectedFramework $runtimeMajor "$Version.0" "$Version+$Revision")
            if ($LASTEXITCODE -or ($actual -join '|') -cne $expectedOutput) {
                throw "Consumer failed for $framework/$asset. Output: $($actual -join ', ')"
            }
            Write-Host "$framework with $asset from local NuGet: $($actual -join ', ')"
        } finally { Pop-Location }
    }
}
