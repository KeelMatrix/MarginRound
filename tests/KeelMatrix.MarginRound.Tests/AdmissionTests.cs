namespace KeelMatrix.MarginRound.Tests;

public sealed class AdmissionTests
{
    [Fact]
    public void RejectsNullInputsWithParameterNames()
    {
        var cells = new decimal[1, 1];
        Assert.Throws<ArgumentNullException>("cells", () => MarginRounder.Round(null!, [0m], [0m], 0));
        Assert.Throws<ArgumentNullException>("rowTargets", () => MarginRounder.Round(cells, null!, [0m], 0));
        Assert.Throws<ArgumentNullException>("columnTargets", () => MarginRounder.Round(cells, [0m], null!, 0));
    }

    [Theory]
    [InlineData(0, 1)]
    [InlineData(1, 0)]
    [InlineData(65, 1)]
    [InlineData(1, 65)]
    public void RejectsOutOfRangeDimensions(int rows, int columns)
    {
        Assert.Throws<ArgumentOutOfRangeException>("cells",
            () => MarginRounder.Round(new decimal[rows, columns], new decimal[rows], new decimal[columns], 0));
    }

    [Fact]
    public void RejectsShortAndLongMarginVectors()
    {
        var cells = new decimal[1, 1];
        Assert.Throws<ArgumentException>("rowTargets", () => MarginRounder.Round(cells, [], [0m], 0));
        Assert.Throws<ArgumentException>("rowTargets", () => MarginRounder.Round(cells, [0m, 0m], [0m], 0));
        Assert.Throws<ArgumentException>("columnTargets", () => MarginRounder.Round(cells, [0m], [], 0));
        Assert.Throws<ArgumentException>("columnTargets", () => MarginRounder.Round(cells, [0m], [0m, 0m], 0));
    }

    [Theory]
    [InlineData(-1)]
    [InlineData(7)]
    public void RejectsOutOfRangeDigits(int digits)
    {
        Assert.Throws<ArgumentOutOfRangeException>("digits",
            () => MarginRounder.Round(new decimal[1, 1], [0m], [0m], digits));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(6)]
    public void ChecksEveryValueBeforeReturningInfeasibility(int digits)
    {
        decimal quantum = digits == 0 ? 1m : 0.000001m;
        var cells = new decimal[2, 2];
        Assert.Throws<ArgumentOutOfRangeException>("rowTargets",
            () => MarginRounder.Round(cells, [0m, 64_000_000_000m + quantum], [0m, 0m], digits));
        Assert.Throws<ArgumentOutOfRangeException>("columnTargets",
            () => MarginRounder.Round(cells, [1m, 0m], [0m, -64_000_000_000m - quantum], digits));
        Assert.Throws<ArgumentOutOfRangeException>("rowTargets",
            () => MarginRounder.Round(cells, [0m, quantum / 10], [10m, 0m], digits));
        Assert.Throws<ArgumentOutOfRangeException>("columnTargets",
            () => MarginRounder.Round(cells, [10m, 0m], [0m, -quantum / 10], digits));

        cells[1, 1] = -1_000_000_000.000000000001m;
        Assert.Throws<ArgumentOutOfRangeException>("cells",
            () => MarginRounder.Round(cells, [1m, 0m], [0m, 0m], digits));
        cells[1, 1] = 1_000_000_000.000000000001m;
        Assert.Throws<ArgumentOutOfRangeException>("cells",
            () => MarginRounder.Round(cells, [1m, 0m], [0m, 0m], digits));
        cells[1, 1] = -0.0000000000001m;
        var error = Assert.Throws<ArgumentOutOfRangeException>("cells",
            () => MarginRounder.Round(cells, [10m, 0m], [10m, 0m], digits));
        Assert.Null(error.ActualValue);
    }

    [Fact]
    public void AcceptsTrailingZeroesSignedZeroAndExactTwelvePlaceInputs()
    {
        var cells = new decimal[,] { { new decimal(0, 0, 0, true, 28), -0.0000000000010000m, 0.123456000000000m } };
        var result = MarginRounder.Round(cells, [0.123455000000000m], [0m, -0.000001m, 0.123456m], 6);
        var table = Assert.IsType<RoundedTable>(result.Table);
        Assert.Equal(0m, table[0, 0]);
        Assert.Equal(-0.000001m, table[0, 1]);
        Assert.Equal(0.123456m, table[0, 2]);
        Assert.Equal(0.000000999999m, table.TotalAbsoluteError);
    }

    [Fact]
    public void AcceptsClrArraysWithNonzeroLowerBoundsAndReturnsZeroBasedIndexes()
    {
        var cells = (decimal[,])Array.CreateInstance(typeof(decimal), [1, 2], [-2, 4]);
        cells[-2, 4] = 1.5m;
        cells[-2, 5] = -1.5m;

        var rounded = Assert.IsType<RoundedTable>(MarginRounder.Round(cells, [0m], [2m, -2m], 0).Table);
        Assert.Equal(2m, rounded[0, 0]);
        Assert.Equal(-2m, rounded[0, 1]);
        Assert.Equal(0, rounded.ToArray().GetLowerBound(0));
        Assert.Equal(0, rounded.ToArray().GetLowerBound(1));
    }
}
