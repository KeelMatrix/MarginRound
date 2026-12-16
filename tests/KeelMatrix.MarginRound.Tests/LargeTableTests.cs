using System.Diagnostics;
using Google.OrTools.Graph;
using Xunit.Abstractions;

namespace KeelMatrix.MarginRound.Tests;

public sealed class LargeTableTests(ITestOutputHelper output)
{
    private const int Size = 64;

    [Theory]
    [InlineData(1)]
    [InlineData(-1)]
    public void MaximumSignedAggregatesStayExact(int sign)
    {
        var cells = new decimal[Size, Size];
        for (int row = 0; row < Size; row++)
        {
            for (int column = 0; column < Size; column++)
                cells[row, column] = sign * 1_000_000_000m;
        }

        decimal[] targets = Enumerable.Repeat(sign * 64_000_000_000m, Size).ToArray();
        var table = Assert.IsType<RoundedTable>(MarginRounder.Round(cells, targets, targets, 6).Table);
        Assert.Equal(0m, ExhaustiveTests.CheckTable(table, cells, targets, targets, 0.000001m));

        // The opposite signed extreme exercises residual subtraction before local rejection.
        decimal[] opposite = targets.Select(value => -value).ToArray();
        var result = MarginRounder.Round(cells, opposite, opposite, 6);
        Assert.Equal(RoundingStatus.MarginOutOfBounds, result.Status);
        Assert.Equal(Enumerable.Range(0, Size), result.RowWitness);
        Assert.Equal(Enumerable.Range(0, Size), result.ColumnWitness);
    }

    [Theory]
    [InlineData(0, false)]
    [InlineData(6, true)]
    public void MaximumShapeAgreesWithOrTools(int digits, bool sparse)
    {
        const long objectiveScale = 1_000_000_000_000;
        decimal quantum = digits == 0 ? 1m : 0.000001m;
        var random = new Random(1771);
        var cells = new decimal[Size, Size];
        var rowTargets = new decimal[Size];
        var columnTargets = new decimal[Size];
        var supplies = new int[Size * 2];
        decimal floorError = 0;
        using var oracle = new MinCostFlow();

        for (int row = 0; row < Size; row++)
        {
            for (int column = 0; column < Size; column++)
            {
                int whole = random.Next(-800_000_000, 800_000_000);
                decimal input = (whole + random.Next(1, 999_999) / 1_000_000m) * quantum;
                if (sparse && (row + column) % 4 != 0)
                    input = whole * quantum;

                cells[row, column] = input;
                decimal lower = decimal.Floor(input / quantum) * quantum;
                decimal upper = decimal.Ceiling(input / quantum) * quantum;
                floorError += input - lower;
                rowTargets[row] += lower;
                columnTargets[column] += lower;
                if (lower == upper)
                    continue;

                // Supply rows and demand columns directly. Use the signed absolute-error delta.
                decimal scaledCost = (Math.Abs(upper - input) - Math.Abs(lower - input)) * objectiveScale;
                Assert.Equal(decimal.Truncate(scaledCost), scaledCost);
                oracle.AddArcWithCapacityAndUnitCost(row, Size + column, 1, (long)scaledCost);
                if (random.Next(5) != 0)
                {
                    rowTargets[row] += quantum;
                    columnTargets[column] += quantum;
                    supplies[row]++;
                    supplies[Size + column]--;
                }
            }
        }

        for (int node = 0; node < supplies.Length; node++)
            oracle.SetNodeSupply(node, supplies[node]);

        Assert.Equal(MinCostFlow.Status.OPTIMAL, oracle.Solve());
        long allocated = GC.GetAllocatedBytesForCurrentThread();
        var stopwatch = Stopwatch.StartNew();
        var result = MarginRounder.Round(cells, rowTargets, columnTargets, digits);
        stopwatch.Stop();
        allocated = GC.GetAllocatedBytesForCurrentThread() - allocated;

        var table = Assert.IsType<RoundedTable>(result.Table);
        Assert.Equal(floorError + oracle.OptimalCost() / (decimal)objectiveScale, table.TotalAbsoluteError);
        Assert.Equal(table.TotalAbsoluteError, ExhaustiveTests.CheckTable(table, cells, rowTargets, columnTargets, quantum));
        output.WriteLine($"64×64 digits={digits}, sparse={sparse}: {stopwatch.Elapsed.TotalMilliseconds:F1} ms, {allocated:N0} allocated bytes.");
        Assert.True(stopwatch.Elapsed < TimeSpan.FromSeconds(5), $"64×64 smoke took {stopwatch.Elapsed}.");
    }
}
