namespace KeelMatrix.MarginRound;

/// <summary>An immutable rounded table and its exact absolute error.</summary>
public sealed class RoundedTable
{
    private readonly decimal[,] cells;

    internal RoundedTable(decimal[,] cells, int digits, decimal totalAbsoluteError)
    {
        this.cells = cells;
        Digits = digits;
        TotalAbsoluteError = totalAbsoluteError;
    }

    /// <summary>Gets the number of rows.</summary>
    public int RowCount => cells.GetLength(0);

    /// <summary>Gets the number of columns.</summary>
    public int ColumnCount => cells.GetLength(1);

    /// <summary>Gets the number of decimal places requested for the result.</summary>
    public int Digits { get; }

    /// <summary>Gets the sum of the absolute differences between output and input cells.</summary>
    public decimal TotalAbsoluteError { get; }

    /// <summary>Gets the deterministic tie policy identifier, <c>ordered-ssp-v1</c>.</summary>
    /// <remarks>
    /// A change to tie behavior requires a new identifier and release notes that explain
    /// compatibility for callers comparing results across versions.
    /// </remarks>
    public string TiePolicy => "ordered-ssp-v1";

    /// <summary>Gets the rounded value at the zero-based row and column.</summary>
    /// <exception cref="IndexOutOfRangeException">An index is outside the table.</exception>
    public decimal this[int row, int column] => cells[row, column];

    /// <summary>Creates an independent mutable copy of the rounded cells.</summary>
    /// <returns>A new zero-based rectangular array.</returns>
    public decimal[,] ToArray() => (decimal[,])cells.Clone();
}
