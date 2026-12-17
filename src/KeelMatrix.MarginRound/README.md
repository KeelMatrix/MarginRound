# KeelMatrix.MarginRound

Round decimal tables while preserving caller-specified row and column totals.

## Install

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

Pass the input table and its target totals in the same units. Set `digits: 2` to round to cents.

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

Use the table only on `Success`. Call `table.ToArray()` if you need to edit the result.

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

In this example, there is no fractional cell that can move the rounding unit from row 0 to column 1. Use the [status and witness guide](https://github.com/KeelMatrix/MarginRound#diagnose-infeasible-targets) to locate the constraint to revisit.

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

This cell has 13 fractional places. Check the parameter named in the exception against the [input limits](https://github.com/KeelMatrix/MarginRound#handle-rejected-input).

## Determinism and integration

Equal-cost solutions follow the `ordered-ssp-v1` tie policy. See the [tie compatibility rules](https://github.com/KeelMatrix/MarginRound#determinism-and-integration) when comparing results across versions.

Keep the input arrays stable until the call returns.

MarginRound processes values in memory without telemetry. See the [privacy policy](https://github.com/KeelMatrix/MarginRound/blob/main/PRIVACY.md) and [private vulnerability reporting instructions](https://github.com/KeelMatrix/MarginRound/blob/main/SECURITY.md#reporting-a-vulnerability).
