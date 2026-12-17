# Contributing

Use the SDK selected by `global.json`, plus the .NET 10 and .NET 11 runtimes. Restore with `dotnet restore --configfile NuGet.config`. Use a focused `dotnet test` filter while developing and run `pwsh -File build/Validate.ps1` for complete verification. To build and exercise an icon-free package solely for local development, add `-LocalPackageProbe`.

Keep API changes in the shipping project's PublicAPI baselines. Maintain detailed consumer guidance in the [root README](README.md). Keep the examples in sync with the [NuGet README](src/KeelMatrix.MarginRound/README.md), which has its own quick start and links to the detailed guidance. Release validation and clean consumer tests use the same README parser.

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

The release check uses the shipping project's evaluated package ID and version. The `vMAJOR.MINOR.PATCH` tag, nuspec, changelog and both consumer READMEs must agree with those values.

For the first release, put the target version only in its top-level `## [VERSION] - YYYY-MM-DD` heading. Give the entry one `### Added` section and write each note as a single paragraph in an unordered list. Describe the capabilities of the package. The check reserves release logistics words such as “approval”, “availability”, “date”, “publication”, “release” and “ship” for use outside the Added notes. It also flags common draft and transition wording such as “awaiting”, “no longer”, “fixed a bug” and “changed from”, including in emphasized and wrapped text. Review every note for accuracy and relevance before tagging.

The tag workflow copies the Added section into the GitHub Release notes. Use self-contained links such as `[Input bounds](https://example.com/bounds)`. Use absolute HTTPS destinations so links work in the changelog and in the release notes. Use inline links in place of reference-style links, and keep images out of the Added notes.

Each README has one visible `## Package availability and compatibility` section. Use that exact top-level heading and one pipe table with plain `Package`, `Status` and `Scope` columns, a three-dash delimiter for each column, and a leading and trailing pipe on every line. Put the exact package ID and one complete status and scope on every row. Row order and spaces around cell values can vary. The section ends at the next top-level heading of level one or two or the end of the README. Keep it to the table and put build notes and instructions in their own sections.

[The shared release check](build/ReleaseContract.ps1) counts visible tables with the `Package`, `Status` and `Scope` headers anywhere in each README. Reordered headers or extra columns still count. The sole declaration belongs in the reserved section and must use the exact header order and complete set of package claims. The check uses the evaluated package ID and shipping asset targets. It also requires the published-versions scope for NuGet.org, the qualified runtime and platform combinations, and one row each for Native AOT and trimming outside the support matrix. The root development badge and warning remain until first-release finalization.

Before requesting authorization to tag, have an independent reviewer read both complete READMEs on the exact finalized commit, including the README extracted from the built package. Record the commit and archive member reviewed. Check for contradictory, misleading, broad or misplaced availability and compatibility claims. Confirm that the runtime support explanation limits execution support to the listed combinations even when NuGet can select an asset on other hosts. Confirm any build notes and instructions have clear scopes. Repeat this review when the finalized candidate changes. Structural validation covers the declaration table, release markers, install commands and examples.

Remove development markers from both READMEs before tagging. The release check reads visible headings and prose, including linked, wrapped and emphasized text. It checks the first-release warning and its fragments, standalone status notices, and explicit pending-publication notices. For images, it reads the alt text and destination and combines the decoded label and message for Shields `/badge/` and `/static/v1` badges, including badges inside links.

Each README must have one top-level level-two `Install` heading, either ATX or Setext, and at least one standalone `dotnet add package ID --version VERSION` or `dotnet package add ID --version VERSION` command in that section. Use a shell or PowerShell label, or leave the fence unlabeled. If you also show the Visual Studio Package Manager Console command `Install-Package [-Id] ID -Version VERSION`, put it alone in a PowerShell fence. Keep package declarations such as `PackageReference`, `#:package` and `#r "nuget: ..."` out of prose, inline code and examples.

Keep exactly three `csharp` examples outside Install, in order for success, joint infeasibility and rejected input. Use the same rendered code in both READMEs and omit file-based and script directives. Each example must be a complete console program with its own imports. The clean consumer check compiles and runs each example as written, with implicit usings disabled, against the installed package and checks its expected output.

For C# and install examples, use closed, top-level Markdown fences with no fence arguments. A fence can follow prose directly. Open it with at least three backticks or tildes. Close it with the same delimiter and at least as many characters as the opener. Each delimiter line can have up to three leading spaces. Markdown removes the opener's indentation from the source lines where present. During development the consumer check also accepts the `Installation (Coming Soon)` heading and unreleased markers.
