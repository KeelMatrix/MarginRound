namespace KeelMatrix.MarginRound.Tests;

public sealed class ExhaustiveTests
{
    [Fact]
    public void SeededSmallTablesAgreeWithDirectEnumeration()
    {
        var random = new Random(71341);
        int feasible = 0;
        int infeasible = 0;
        for (int iteration = 0; iteration < 5_000; iteration++)
        {
            int rows = random.Next(1, 4);
            int columns = random.Next(1, 4);
            int digits = iteration % 7;
            decimal quantum = 1m;
            for (int place = 0; place < digits; place++)
                quantum /= 10;

            var cells = new decimal[rows, columns];
            var rowTargets = new decimal[rows];
            var columnTargets = new decimal[columns];
            for (int row = 0; row < rows; row++)
            {
                for (int column = 0; column < columns; column++)
                {
                    // Exercise all 12 input places, both signs, fixed cells and equal-cost edges.
                    decimal remainder = random.Next(5) switch
                    {
                        0 => 0m,
                        1 => 0.5m,
                        2 => 0.000001m,
                        3 => 0.999999m,
                        _ => random.Next(1, 999_999) / 1_000_000m
                    };
                    decimal scaled = random.Next(-6, 7) + remainder;
                    cells[row, column] = scaled * quantum;
                    decimal admitted = (random.Next(2) == 0 ? decimal.Floor(scaled) : decimal.Ceiling(scaled)) * quantum;
                    rowTargets[row] += admitted;
                    columnTargets[column] += admitted;
                }
            }

            if (iteration % 2 == 0 && columns > 1)
            {
                columnTargets[0] += quantum;
                columnTargets[1] -= quantum;
            }

            decimal? best = Enumerate(cells, rowTargets, columnTargets, quantum);
            var result = MarginRounder.Round(cells, rowTargets, columnTargets, digits);
            if (best is null)
            {
                infeasible++;
                Assert.NotEqual(RoundingStatus.Success, result.Status);
                Assert.Null(result.Table);
            }
            else
            {
                feasible++;
                Assert.Equal(RoundingStatus.Success, result.Status);
                var table = Assert.IsType<RoundedTable>(result.Table);
                Assert.Equal(best.Value, CheckTable(table, cells, rowTargets, columnTargets, quantum));
                Assert.Equal(best.Value, table.TotalAbsoluteError);
            }
        }

        Assert.True(feasible >= 2_500);
        Assert.True(infeasible >= 500);
    }

    internal static decimal CheckTable(
        RoundedTable table, decimal[,] cells, decimal[] rows, decimal[] columns, decimal quantum)
    {
        var columnSums = new decimal[columns.Length];
        decimal error = 0;
        for (int i = 0; i < rows.Length; i++)
        {
            decimal rowSum = 0;
            for (int j = 0; j < columns.Length; j++)
            {
                decimal input = cells[i, j];
                decimal choice = table[i, j];
                Assert.True(choice == decimal.Floor(input / quantum) * quantum ||
                    choice == decimal.Ceiling(input / quantum) * quantum);
                rowSum += choice;
                columnSums[j] += choice;
                error += Math.Abs(choice - input);
            }

            Assert.Equal(rows[i], rowSum);
        }

        Assert.Equal(columns, columnSums);
        return error;
    }

    private static decimal? Enumerate(decimal[,] cells, decimal[] rows, decimal[] columns, decimal quantum)
    {
        int count = cells.Length;
        var chosenRows = new decimal[rows.Length];
        var chosenColumns = new decimal[columns.Length];
        decimal? best = null;
        for (int mask = 0; mask < (1 << count); mask++)
        {
            Array.Clear(chosenRows);
            Array.Clear(chosenColumns);
            decimal error = 0;
            for (int index = 0; index < count; index++)
            {
                int row = index / columns.Length;
                int column = index % columns.Length;
                decimal input = cells[row, column];
                decimal choice = ((mask & (1 << index)) == 0
                    ? decimal.Floor(input / quantum)
                    : decimal.Ceiling(input / quantum)) * quantum;

                chosenRows[row] += choice;
                chosenColumns[column] += choice;
                error += Math.Abs(choice - input);
            }

            if (chosenRows.AsSpan().SequenceEqual(rows) && chosenColumns.AsSpan().SequenceEqual(columns) &&
                (best is null || error < best))
            {
                best = error;
            }
        }

        return best;
    }
}
