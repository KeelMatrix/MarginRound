namespace KeelMatrix.MarginRound;

/// <summary>Rounds decimal tables with caller-specified row and column totals.</summary>
public static class MarginRounder
{
    private const int MaximumDimension = 64;
    private const decimal MaximumCell = 1_000_000_000m;
    private const decimal MaximumTarget = MaximumDimension * MaximumCell;
    private const long CostScale = 1_000_000_000_000;

    /// <summary>
    /// Chooses a floor or ceiling at the requested precision for each cell, preserves both
    /// supplied margin vectors, and minimizes the total absolute error.
    /// </summary>
    /// <param name="cells">
    /// A table with 1–64 rows and columns. Each value has magnitude at most 1,000,000,000
    /// and at most 12 significant fractional decimal places.
    /// </param>
    /// <param name="rowTargets">One exactly quantized target per row, with magnitude at most 64,000,000,000.</param>
    /// <param name="columnTargets">One exactly quantized target per column, with magnitude at most 64,000,000,000.</param>
    /// <param name="digits">Decimal places in the result, from 0 through 6.</param>
    /// <param name="cancellationToken">A token observed during validation and solving.</param>
    /// <returns>The rounded table or a mathematical infeasibility status.</returns>
    /// <remarks>
    /// Keep the input arrays stable until this call returns. The method does not mutate them.
    /// Concurrent calls on stable inputs are supported. Results always use zero-based indexes.
    /// </remarks>
    /// <exception cref="ArgumentNullException">An input array is null.</exception>
    /// <exception cref="ArgumentException">A target vector length differs from its corresponding table dimension.</exception>
    /// <exception cref="ArgumentOutOfRangeException">A dimension, precision, cell, or target is outside its admitted domain.</exception>
    /// <exception cref="OperationCanceledException">The caller requested cancellation.</exception>
    public static RoundingResult Round(
        decimal[,] cells, decimal[] rowTargets, decimal[] columnTargets,
        int digits, CancellationToken cancellationToken = default) =>
        RoundCore(cells, rowTargets, columnTargets, digits, cancellationToken, onPathAugmented: null);

    internal static RoundingResult RoundCore(
        decimal[,] cells, decimal[] rowTargets, decimal[] columnTargets,
        int digits, CancellationToken cancellationToken, Action? onPathAugmented)
    {
        cancellationToken.ThrowIfCancellationRequested();

        if (cells is null)
            throw new ArgumentNullException(nameof(cells));
        if (rowTargets is null)
            throw new ArgumentNullException(nameof(rowTargets));
        if (columnTargets is null)
            throw new ArgumentNullException(nameof(columnTargets));

        int rows = cells.GetLength(0);
        int columns = cells.GetLength(1);
        if (rows is < 1 or > MaximumDimension || columns is < 1 or > MaximumDimension)
            throw new ArgumentOutOfRangeException(nameof(cells), "Both dimensions must be from 1 through 64.");
        if (rowTargets.Length != rows)
            throw new ArgumentException("Provide one target per row.", nameof(rowTargets));
        if (columnTargets.Length != columns)
            throw new ArgumentException("Provide one target per column.", nameof(columnTargets));
        if (digits is < 0 or > 6)
            throw new ArgumentOutOfRangeException(nameof(digits), "Digits must be from 0 through 6.");

        long scale = 1;
        for (int place = 0; place < digits; place++)
            scale *= 10;

        var rowDemand = new long[rows];
        var columnDemand = new long[columns];
        long rowTotal = ReadTargets(rowTargets, rowDemand, scale, nameof(rowTargets));
        long columnTotal = ReadTargets(columnTargets, columnDemand, scale, nameof(columnTargets));

        var snapshot = new decimal[rows, columns];
        var floors = new long[rows, columns];
        var costs = new long[rows, columns];
        var rowChoices = new int[rows];
        var columnChoices = new int[columns];
        int firstRow = cells.GetLowerBound(0);
        int firstColumn = cells.GetLowerBound(1);

        for (int row = 0; row < rows; row++)
        {
            cancellationToken.ThrowIfCancellationRequested();
            for (int column = 0; column < columns; column++)
            {
                decimal value = cells[firstRow + row, firstColumn + column];
                if (value is < -MaximumCell or > MaximumCell)
                    throw new ArgumentOutOfRangeException(nameof(cells), "Cell magnitude exceeds the supported range.");
                if (decimal.Round(value, 12) != value)
                    throw new ArgumentOutOfRangeException(nameof(cells), "Cells must be exact at 12 decimal places.");

                snapshot[row, column] = value;
                decimal scaled = value * scale;
                long floor = (long)decimal.Floor(scaled);
                floors[row, column] = floor;
                rowDemand[row] -= floor;
                columnDemand[column] -= floor;

                decimal fraction = scaled - floor;
                if (fraction > 0)
                {
                    costs[row, column] = ToExactInteger(2 * (1 - fraction) * CostScale);
                    rowChoices[row]++;
                    columnChoices[column]++;
                }
            }
        }

        cancellationToken.ThrowIfCancellationRequested();
        if (rowTotal != columnTotal)
            return new RoundingResult(RoundingStatus.UnequalGrandTotals);

        var badRows = FindOutOfBounds(rowDemand, rowChoices);
        var badColumns = FindOutOfBounds(columnDemand, columnChoices);
        if (badRows.Count > 0 || badColumns.Count > 0)
            return new RoundingResult(RoundingStatus.MarginOutOfBounds, rowWitness: badRows, columnWitness: badColumns);

        return Solve(snapshot, floors, costs, rowDemand, columnDemand, scale, digits, cancellationToken, onPathAugmented);
    }

    private static long ReadTargets(decimal[] targets, long[] scaledTargets, long scale, string parameter)
    {
        long total = 0;
        for (int index = 0; index < targets.Length; index++)
        {
            decimal value = targets[index];
            if (value is < -MaximumTarget or > MaximumTarget)
                throw new ArgumentOutOfRangeException(parameter, "Target magnitude exceeds the supported range.");

            decimal scaled = value * scale;
            if (scaled != decimal.Truncate(scaled))
                throw new ArgumentOutOfRangeException(parameter, "Targets must be exact at the requested digits.");

            scaledTargets[index] = (long)scaled;
            total += scaledTargets[index];
        }

        return total;
    }

    private static long ToExactInteger(decimal value)
    {
        if (value != decimal.Truncate(value))
            throw new InvalidOperationException("Expected an integral rounding cost.");

        return (long)value;
    }

    private static List<int> FindOutOfBounds(long[] demand, int[] choices)
    {
        var indexes = new List<int>();
        for (int index = 0; index < demand.Length; index++)
        {
            if (demand[index] < 0 || demand[index] > choices[index])
                indexes.Add(index);
        }

        return indexes;
    }

    private static RoundingResult Solve(
        decimal[,] snapshot, long[,] floors, long[,] costs, long[] rowDemand, long[] columnDemand,
        long scale, int digits, CancellationToken cancellationToken, Action? onPathAugmented)
    {
        int rows = rowDemand.Length;
        int columns = columnDemand.Length;
        var network = new ResidualNetwork(rows + columns);
        int flow = 0;
        for (int row = 0; row < rows; row++)
        {
            int capacity = (int)rowDemand[row];
            network.AddEdge(network.Source, row, capacity, 0);
            flow += capacity;
        }

        for (int column = 0; column < columns; column++)
            network.AddEdge(rows + column, network.Sink, (int)columnDemand[column], 0);

        var cellEdges = new ResidualNetwork.Edge?[rows, columns];
        if (flow > 0)
        {
            for (int row = 0; row < rows; row++)
            {
                for (int column = 0; column < columns; column++)
                {
                    long cost = costs[row, column];
                    if (cost > 0)
                        cellEdges[row, column] = network.AddEdge(row, rows + column, 1, cost);
                }
            }

            if (!network.TrySend(flow, cancellationToken, onPathAugmented))
            {
                return new RoundingResult(
                    RoundingStatus.JointlyInfeasible,
                    rowWitness: network.ReachableIndexes(0, rows),
                    columnWitness: network.ReachableIndexes(rows, columns));
            }
        }

        decimal error = 0;
        for (int row = 0; row < rows; row++)
        {
            for (int column = 0; column < columns; column++)
            {
                long units = floors[row, column];
                if (cellEdges[row, column] is { Capacity: 0 })
                    units++;

                decimal rounded = (decimal)units / scale;
                error += Math.Abs(rounded - snapshot[row, column]);
                snapshot[row, column] = rounded;
            }
        }

        cancellationToken.ThrowIfCancellationRequested();
        return new RoundingResult(RoundingStatus.Success, new RoundedTable(snapshot, digits, error));
    }
}
