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

Remove development and pending-publication status from both READMEs before tagging. The release check reads visible headings and prose, including linked, wrapped and emphasized text, and checks for the first-release warning and its individual sentences.

The check identifies each recognized status and reads its full subject. It recognizes the package ID, short name, “package” and “project,” as well as release or publication subjects. It flags pending, awaiting, planned, scheduled and future release or publication, negative publication, and full or contracted forms of “not available.” Standalone release notices such as “Not yet published” also fail.

The main noun identifies the subject, including after “release of” or “publication of.” Subject modifiers can start with `for`, `of`, `on`, `in`, `with`, `from`, `about`, `by` or `to`. In “The troubleshooting guide for MarginRound is not published yet,” the subject is the guide. In “Publication of the NuGet package for the Linux (x64) source build is pending,” the subject is the package. A technical subject can include a single or coordinated platform name with an annotation before or after the main noun, as in “The Linux (x64) source build” or “The source build for Windows and Linux (x64).”

Put a complete compatibility limit before the subject with a comma or colon, or directly after the status. For example, write “For Native AOT, the package is unavailable” or “The package is not available for Native AOT.” The check recognizes `on`, `for`, `with`, `when using` and `when targeting` before Windows, Linux, macOS, Android, iOS, .NET, supported or unsupported platforms, runtimes or frameworks, Native AOT, trimming and single-file publishing. A complete limit can sit in parentheses, including a form such as “(Native AOT only).”

Feed, installation and time phrases can accompany a limit, as in “The package is not available from NuGet for Native AOT.” The check reads every branch of a leading or trailing sequence joined by a comma, `and` or `or`, including a conjunction after a dash or colon. “For Native AOT and for trimming” gives two compatibility limits. A broad branch such as “and also on any platform,” an unclear interruption or a dangling join requires a rewrite. Every alternative joined by `or` needs its own limit. “For Native AOT or from NuGet” leaves the feed alternative package-wide, including in parentheses or before the subject.

Each claim needs its own limit. A status can share the previous subject when it follows a comma, `and`, `or` or `but` directly, even with an omitted verb. In “The package is unavailable for Native AOT but not available to install,” the second claim is package-wide. Use an explicit subject for a new claim after a dash, colon, interruption, sentence or paragraph break, or inside parentheses. If a recognized status has an unclear subject or scope, the check names the README and asks for a rewrite. Replace an unclear pronoun with the subject and attach any compatibility limit to its own status.

Simple timing phrases can go before or after the limit. After a .NET version used as a time, make the limit explicit with “when using Native AOT” or “(for Native AOT).” A timing event such as “until the build on Linux completes” describes the build's timing, including in parentheses.

The check recognizes complete instructions and statements about build activity or readiness. Give `use` and `see` an object. For example, “the source build ran on Linux,” “the source build still works on Linux,” and “the Linux build doesn't run on Windows” each have their own subject and predicate. An incomplete phrase such as “and the build requirements for Linux” requires a rewrite. In “The package is unavailable, for Native AOT, and the build completes tomorrow,” the conjunction starts the build statement and leaves the limit on the package. In “The package is unavailable — for Native AOT, use the source checkout,” the limit introduces the instruction and the package claim remains unqualified. Use an explicit `and` or `or` to continue a leading or trailing sequence of limits across a dash or colon.

For images, the check reads alt text and the destination, combining the decoded label and message for Shields `/badge/` and `/static/v1` badges, including badges inside links. Review the finalized READMEs on the commit to be tagged for factual accuracy and any remaining release-status wording.

Each README must have one top-level level-two `Install` heading, either ATX or Setext, and at least one standalone `dotnet add package ID --version VERSION` or `dotnet package add ID --version VERSION` command in that section. Use a shell or PowerShell label, or leave the fence unlabeled. If you also show the Visual Studio Package Manager Console command `Install-Package [-Id] ID -Version VERSION`, put it alone in a PowerShell fence. Keep package declarations such as `PackageReference`, `#:package` and `#r "nuget: ..."` out of prose, inline code and examples.

Keep exactly three `csharp` examples outside Install, in order for success, joint infeasibility and rejected input. Use the same rendered code in both READMEs and omit file-based and script directives. Each example must be a complete console program with its own imports. The clean consumer check compiles and runs each example as written, with implicit usings disabled, against the installed package and checks its expected output.

For C# and install examples, use closed, top-level Markdown fences with no fence arguments. A fence can follow prose directly. Open it with at least three backticks or tildes. Close it with the same delimiter and at least as many characters as the opener. Each delimiter line can have up to three leading spaces. Markdown removes the opener's indentation from the source lines where present. During development the consumer check also accepts the `Installation (Coming Soon)` heading and unreleased markers.
