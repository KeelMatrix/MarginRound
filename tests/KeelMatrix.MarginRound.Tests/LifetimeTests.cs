namespace KeelMatrix.MarginRound.Tests;

public sealed class LifetimeTests
{
    [Fact]
    public void PreCanceledCallCarriesCallerToken()
    {
        using var source = new CancellationTokenSource();
        source.Cancel();
        var error = Assert.Throws<OperationCanceledException>(
            () => MarginRounder.Round(new decimal[1, 1], [0m], [0m], 0, source.Token));
        Assert.Equal(source.Token, error.CancellationToken);
    }

    [Fact]
    public void CancellationDuringLargeSolveCarriesCallerToken()
    {
        const int size = 64;
        var cells = new decimal[size, size];
        for (int row = 0; row < size; row++)
        {
            for (int column = 0; column < size; column++)
                cells[row, column] = 0.5m;
        }

        decimal[] targets = Enumerable.Repeat(63m, size).ToArray();
        using var source = new CancellationTokenSource();
        int completedPaths = 0;
        var error = Assert.Throws<OperationCanceledException>(() =>
            MarginRounder.RoundCore(cells, targets, targets, 0, source.Token, onPathAugmented: () =>
            {
                completedPaths++;
                source.Cancel();
            }));

        Assert.Equal(source.Token, error.CancellationToken);
        Assert.Equal(1, completedPaths);
        Assert.All(cells.Cast<decimal>(), value => Assert.Equal(0.5m, value));
        Assert.All(targets, target => Assert.Equal(63m, target));
    }

    [Fact]
    public async Task ConcurrentCallsOnSharedInputsProduceIndependentIdenticalTables()
    {
        var cells = new decimal[,] { { 0.5m, 0.5m, 0m }, { 0.5m, 0m, 0.5m } };
        decimal[] rows = [1m, 1m];
        decimal[] columns = [1m, 1m, 0m];
        var calls = Enumerable.Range(0, 30).Select(_ => Task.Run(() => MarginRounder.Round(cells, rows, columns, 0)));
        var results = await Task.WhenAll(calls);
        Assert.All(results, result =>
        {
            var table = Assert.IsType<RoundedTable>(result.Table);
            Assert.Equal(new decimal[] { 0m, 1m, 0m, 1m, 0m, 0m }, table.ToArray().Cast<decimal>());
        });
        Assert.Equal(results.Length, results.Select(result => result.Table).Distinct().Count());
    }
}
