namespace KeelMatrix.MarginRound.Tests;

public sealed class ContractTests
{
    [Fact]
    public void HalfCentTieUsesDiagonalAndPreservesBothMargins()
    {
        var result = MarginRounder.Round(
            new decimal[,] { { 0.005m, 0.005m }, { 0.005m, 0.005m } },
            [0.01m, 0.01m], [0.01m, 0.01m], 2);

        Assert.Equal(RoundingStatus.Success, result.Status);
        var table = Assert.IsType<RoundedTable>(result.Table);
        Assert.Equal(0.01m, table[0, 0]);
        Assert.Equal(0m, table[0, 1]);
        Assert.Equal(0m, table[1, 0]);
        Assert.Equal(0.01m, table[1, 1]);
        Assert.Equal(0.02m, table.TotalAbsoluteError);
        Assert.Equal("ordered-ssp-v1", table.TiePolicy);
        Assert.Empty(result.RowWitness);
        Assert.Empty(result.ColumnWitness);
    }
}
