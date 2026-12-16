namespace KeelMatrix.MarginRound;

/// <summary>The outcome of rounding a table with supplied margins.</summary>
public enum RoundingStatus
{
    /// <summary>The rounded table preserves both margin vectors.</summary>
    Success = 0,

    /// <summary>The row targets and column targets have different sums.</summary>
    UnequalGrandTotals = 1,

    /// <summary>At least one target is outside the feasible interval of its row or column.</summary>
    MarginOutOfBounds = 2,

    /// <summary>Each target is individually within bounds, but the targets cannot all be attained together.</summary>
    JointlyInfeasible = 3
}

/// <summary>An immutable rounding outcome with a table on success or witnesses where applicable.</summary>
public sealed class RoundingResult
{
    internal RoundingResult(
        RoundingStatus status, RoundedTable? table = null,
        List<int>? rowWitness = null, List<int>? columnWitness = null)
    {
        Status = status;
        Table = table;
        RowWitness = rowWitness?.AsReadOnly() ?? EmptyWitness;
        ColumnWitness = columnWitness?.AsReadOnly() ?? EmptyWitness;
    }

    private static IReadOnlyList<int> EmptyWitness { get; } = Array.AsReadOnly(Array.Empty<int>());

    /// <summary>Gets the outcome of rounding.</summary>
    public RoundingStatus Status { get; }

    /// <summary>Gets the rounded table on success, or <see langword="null"/> on failure.</summary>
    public RoundedTable? Table { get; }

    /// <summary>
    /// Gets the zero-based rows in ascending order. These are the out-of-bounds rows or the
    /// source-reachable rows in the final residual network for joint infeasibility. Otherwise empty.
    /// </summary>
    public IReadOnlyList<int> RowWitness { get; }

    /// <summary>
    /// Gets the zero-based columns in ascending order. These are the out-of-bounds columns or the
    /// source-reachable columns in the final residual network for joint infeasibility. Otherwise empty.
    /// </summary>
    public IReadOnlyList<int> ColumnWitness { get; }
}
