# KeelMatrix.MarginRound

Round decimal tables while preserving caller-specified row and column totals.

![Status: Unreleased](https://img.shields.io/badge/Status-Unreleased-yellow)

> [!IMPORTANT]
> This project is currently under active development and has not yet
> been released. The NuGet package is not available at this time.
> Installation instructions are provided in anticipation of the first
> public release.

## Installation (Coming Soon)

```sh
dotnet add package KeelMatrix.MarginRound --version 0.1.0
```

## Package availability and compatibility

| Package | Status | Scope |
| --- | --- | --- |
| KeelMatrix.MarginRound | Available | Published versions on NuGet.org |
| KeelMatrix.MarginRound | Targets | net8.0 |
| KeelMatrix.MarginRound | Targets | netstandard2.0 |
| KeelMatrix.MarginRound | Supported | .NET 10 and .NET 11 on Windows x64 |
| KeelMatrix.MarginRound | Supported | .NET 10 and .NET 11 on Linux glibc x64 |
| KeelMatrix.MarginRound | Supported | .NET 10 and .NET 11 on macOS arm64 |
| KeelMatrix.MarginRound | Outside the support matrix | Native AOT |
| KeelMatrix.MarginRound | Outside the support matrix | Trimming |

## Runtime support

MarginRound supports execution only on the runtime and platform combinations marked Supported above. NuGet can select the `net8.0` or `netstandard2.0` asset for projects that run outside those combinations, including on unlisted .NET versions or Linux musl.

## Round a table to cents

Give the library a rectangular table and one exact target per row and column. Each cell moves to its floor or ceiling at the requested precision. Among the tables that satisfy both margins, MarginRound minimizes the sum of the absolute differences from the original values.

```csharp
using System;
using System.Globalization;
using KeelMatrix.MarginRound;

var result = MarginRounder.Round(
    new decimal[,] { { 0.005m, 0.005m }, { 0.005m, 0.005m } },
    new decimal[] { 0.01m, 0.01m }, new decimal[] { 0.01m, 0.01m }, digits: 2);

Console.WriteLine(result.Status); // Success
var table = result.Table!;
Console.WriteLine(table[0, 0].ToString("0.00", CultureInfo.InvariantCulture)); // 0.01
```

The resulting table is `{{0.01m, 0m}, {0m, 0.01m}}`. Its `TotalAbsoluteError` is `0.02m`. Results are immutable. Call `table.ToArray()` for a mutable copy.

## Diagnose infeasible targets

```csharp
using System;
using KeelMatrix.MarginRound;

var result = MarginRounder.Round(
    new decimal[,] { { 0.5m, 0m }, { 0m, 0.5m } },
    new decimal[] { 1m, 0m }, new decimal[] { 0m, 1m }, digits: 0);

Console.WriteLine(result.Status); // JointlyInfeasible
Console.WriteLine(result.Table is null); // True
```

| Status | What to check |
| --- | --- |
| `UnequalGrandTotals` | Compare the sums of the two target vectors. Witness lists are empty. |
| `MarginOutOfBounds` | Check the witnessed rows and columns against their individual floor and ceiling sums. Both lists include every offending index. |
| `JointlyInfeasible` | Check whether the rows and columns with fractional cells can satisfy the targets together. Witnesses are the rows and columns reachable from the source in the solver's final residual network. In the example, row 0 and column 0 are witnessed. |

Witnesses are zero-based and sorted in ascending order. Success has empty witnesses. Infeasible results have no table.

## Handle rejected input

```csharp
using System;
using KeelMatrix.MarginRound;

try
{
    MarginRounder.Round(
        new decimal[,] { { 0.1234567890123m } },
        new decimal[] { 0m }, new decimal[] { 0m }, digits: 2);
}
catch (ArgumentOutOfRangeException error)
{
    Console.WriteLine(error.ParamName); // cells
}
```

Use 1–64 rows and 1–64 columns, with matching target lengths and `digits` from 0 through 6. Cell magnitudes may be at most 1,000,000,000, with up to 12 fractional places after ignoring trailing zeros. Target magnitudes may be at most 64,000,000,000, and targets must already be exact at the requested precision. Invalid inputs throw argument exceptions. Negative values use mathematical floor and ceiling. Decimal scale and the sign bit of zero can change while preserving the numerical value.

## Determinism and integration

Equal-cost solutions follow the `ordered-ssp-v1` tie policy. It uses fixed input traversal order, so reordering rows or columns can change which optimum is selected. Keep all input arrays stable until the synchronous call returns. Concurrent calls are supported on stable inputs. A canceled call throws `OperationCanceledException` with the supplied token.

If tie behavior changes in a future release, `RoundedTable.TiePolicy` will return a new identifier. The changelog will explain the compatibility impact. Compare identifiers when checking tied results against results from an earlier version.

MarginRound uses managed framework APIs and runs in memory without telemetry, logging, network access or persistence. Supply your own totals and a consistent unit for the whole table. The library applies no currency, accounting, tax or allocation policy.

See the [privacy policy](PRIVACY.md), [private vulnerability reporting instructions](SECURITY.md#reporting-a-vulnerability), [changelog](CHANGELOG.md), and [contributor guide](CONTRIBUTING.md).
