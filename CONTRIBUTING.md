# Contributing

Use the SDK selected by `global.json`, plus the .NET 10 and .NET 11 runtimes. Restore with `dotnet restore --configfile NuGet.config`. Use a focused `dotnet test` filter while developing and run `pwsh -File build/Validate.ps1` for complete verification. To build and exercise an icon-free package solely for local development, add `-LocalPackageProbe`.

Keep API changes in the shipping project's PublicAPI baselines. Maintain detailed consumer guidance in the [root README](README.md). Keep the examples in sync with the [NuGet README](src/KeelMatrix.MarginRound/README.md), which has its own quick start and links to the detailed guidance. Package consumer tests compare and run the examples from both entry points.

Use synthetic amounts and targets for reproducible tests. Report ordinary bugs through [GitHub Issues](https://github.com/KeelMatrix/MarginRound/issues). Follow the [private vulnerability reporting instructions](SECURITY.md#reporting-a-vulnerability) for security reports.

Branch CI uses an icon-free probe only while the committed root icon is absent. The tagged release always requires the committed icon and validates its bytes in the actual package.

After finalizing the release documents, run this PowerShell block from the checkout root. It builds the real package in a fresh directory and checks the package and release documents using the same scripts as the tag workflow.

```powershell
& {
    $ErrorActionPreference = 'Stop'
    $project = 'src/KeelMatrix.MarginRound/KeelMatrix.MarginRound.csproj'
    $version = dotnet msbuild $project -nologo -getProperty:PackageVersion
    if ($LASTEXITCODE) { throw 'Could not evaluate the package version.' }
    $scratch = Join-Path ([IO.Path]::GetTempPath()) ("MarginRound release " + [guid]::NewGuid())
    ./build/Validate.ps1 -Scratch $scratch
    ./build/Test-Release.ps1 -Tag "v$version" -PackageDirectory (Join-Path $scratch 'packages')
}
```

Use a dated `## [VERSION] - YYYY-MM-DD` changelog entry with one `### Added` section for the first release. Write each note as an unordered list item with one paragraph. Remove references to the target release from `Unreleased` and review the notes for accuracy before tagging.

Give both READMEs one level-two `Install` heading, either ATX or Setext. Put a standalone `dotnet add package ID --version VERSION` or `dotnet package add ID --version VERSION` command in a top-level shell code fence in that section. If you also show the Visual Studio Package Manager Console command `Install-Package [-Id] ID -Version VERSION`, give it its own top-level PowerShell fence. Use the evaluated shipping project ID and version in every installation example. Finalized release documents use Markdown for headings and prose.
