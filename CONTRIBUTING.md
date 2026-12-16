# Contributing

Use the SDK selected by `global.json`, plus the .NET 10 and .NET 11 runtimes. Restore with `dotnet restore --configfile NuGet.config`. Use a focused `dotnet test` filter while developing and run `pwsh -File build/Validate.ps1` for complete verification. To build and exercise an icon-free package solely for local development, add `-LocalPackageProbe`.

Keep API changes in the shipping project's PublicAPI baselines and update the examples in both READMEs when behavior changes. Use synthetic amounts and targets for reproducible tests. Report vulnerabilities privately using [SECURITY.md](SECURITY.md).

Branch CI uses an icon-free probe only while the committed root icon is absent. The tagged release always requires the committed icon and validates its bytes in the actual package.
