namespace KeelMatrix.MarginRound.Tests;

public sealed class OutcomeTests
{
    [Fact]
    public void UnequalTotalsTakePrecedenceOverOutOfBoundsMargins()
    {
        var result = MarginRounder.Round(new decimal[1, 1], [10m], [11m], 0);
        Assert.Equal(RoundingStatus.UnequalGrandTotals, result.Status);
        Assert.Null(result.Table);
        Assert.Empty(result.RowWitness);
        Assert.Empty(result.ColumnWitness);
    }

    [Fact]
    public void ListsAllOutOfBoundsMarginsInIndexOrder()
    {
        var result = MarginRounder.Round(
            new decimal[,] { { -0.5m, 0m }, { 0m, 0m }, { 0m, 0.5m } },
            [-2m, 0m, 2m], [-2m, 2m], 0);

        Assert.Equal(RoundingStatus.MarginOutOfBounds, result.Status);
        Assert.Null(result.Table);
        Assert.Equal([0, 2], result.RowWitness);
        Assert.Equal([0, 1], result.ColumnWitness);
        Assert.Throws<NotSupportedException>(() => ((IList<int>)result.RowWitness)[0] = 10);
        Assert.Throws<NotSupportedException>(() => ((IList<int>)result.ColumnWitness).Add(10));
    }

    [Fact]
    public void FindsJointInfeasibilityWithTheFinalResidualCut()
    {
        var result = MarginRounder.Round(
            new decimal[,] { { 0.5m, 0.5m, 0m }, { 0.5m, 0.5m, 0m }, { 0m, 0m, 0.5m } },
            [2m, 1m, 0m], [1m, 1m, 1m], 0);

        Assert.Equal(RoundingStatus.JointlyInfeasible, result.Status);
        Assert.Null(result.Table);
        Assert.Equal([0, 1], result.RowWitness);
        Assert.Equal([0, 1], result.ColumnWitness);
    }

    [Fact]
    public void ReroutesTiedPathsToCompleteTheFlow()
    {
        var result = MarginRounder.Round(
            new decimal[,] { { 0.5m, 0.5m, 0m }, { 0.5m, 0m, 0.5m } },
            [1m, 1m], [1m, 1m, 0m], 0);

        var table = Assert.IsType<RoundedTable>(result.Table);
        Assert.Equal(new decimal[] { 0m, 1m, 0m, 1m, 0m, 0m }, table.ToArray().Cast<decimal>());
    }

    [Fact]
    public void SignedTieUsesMathematicalFloor()
    {
        var result = MarginRounder.Round(
            new decimal[,] { { -0.5m, -0.5m }, { -0.5m, -0.5m } },
            [-1m, -1m], [-1m, -1m], 0);

        var table = Assert.IsType<RoundedTable>(result.Table);
        Assert.Equal(new decimal[] { 0m, -1m, -1m, 0m }, table.ToArray().Cast<decimal>());
        Assert.Equal(2m, table.TotalAbsoluteError);
    }

    [Fact]
    public void ReturnedTableOwnsItsValuesAndProducesIndependentCopies()
    {
        var cells = new decimal[,] { { 2m, -0.125m } };
        decimal[] rows = [1.9m];
        decimal[] columns = [2m, -0.1m];
        var result = MarginRounder.Round(cells, rows, columns, 1);
        var table = Assert.IsType<RoundedTable>(result.Table);

        Assert.Equal(new decimal[] { 2m, -0.125m }, cells.Cast<decimal>());
        Assert.Equal([1.9m], rows);
        Assert.Equal([2m, -0.1m], columns);
        Assert.Equal(1, table.RowCount);
        Assert.Equal(2, table.ColumnCount);
        Assert.Equal(1, table.Digits);
        Assert.Equal(0.025m, table.TotalAbsoluteError);

        cells[0, 1] = 100m;
        rows[0] = 0m;
        columns[1] = 0m;
        var copy = table.ToArray();
        copy[0, 1] = 99m;
        Assert.Equal(-0.1m, table[0, 1]);
        Assert.Equal(-0.1m, table.ToArray()[0, 1]);

        Assert.Throws<IndexOutOfRangeException>(() => table[-1, 0]);
        Assert.Throws<IndexOutOfRangeException>(() => table[1, 0]);
        Assert.Throws<IndexOutOfRangeException>(() => table[0, -1]);
        Assert.Throws<IndexOutOfRangeException>(() => table[0, 2]);
    }
}
