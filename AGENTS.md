# Working in this repository

- Start library changes in `tests/KeelMatrix.MarginRound.Tests` and the matching files in `src/KeelMatrix.MarginRound`.
- Keep the public API baseline, XML docs, README examples and package metadata consistent with behavior.
- Run a focused test first. Use `pwsh -File build/Validate.ps1` for build, tests, package inspection and clean consumer validation before a release.
- Keep the library independent of test and comparison dependencies. Avoid unrelated changes and report the checks you ran.
