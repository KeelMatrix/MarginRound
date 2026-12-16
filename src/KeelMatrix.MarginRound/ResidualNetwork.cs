namespace KeelMatrix.MarginRound;

internal sealed class ResidualNetwork
{
    private const long Unreachable = long.MaxValue / 4;
    private readonly List<Edge>[] adjacency;
    private readonly long[] distance;
    private readonly long[] potential;
    private readonly bool[] settled;
    private readonly Edge?[] predecessor;

    internal ResidualNetwork(int marginNodes)
    {
        Source = marginNodes;
        Sink = marginNodes + 1;
        int count = marginNodes + 2;
        adjacency = new List<Edge>[count];
        for (int node = 0; node < count; node++)
            adjacency[node] = new List<Edge>();

        distance = new long[count];
        potential = new long[count];
        settled = new bool[count];
        predecessor = new Edge?[count];
    }

    internal int Source { get; }
    internal int Sink { get; }

    internal Edge AddEdge(int from, int to, int capacity, long cost)
    {
        var edge = new Edge(from, to, capacity, cost, adjacency[to].Count);
        var reverse = new Edge(to, from, 0, -cost, adjacency[from].Count);
        adjacency[from].Add(edge);
        adjacency[to].Add(reverse);
        return edge;
    }

    internal bool TrySend(int remaining, CancellationToken cancellationToken, Action? onPathAugmented)
    {
        while (remaining > 0)
        {
            cancellationToken.ThrowIfCancellationRequested();
            FindShortestPaths(cancellationToken);
            cancellationToken.ThrowIfCancellationRequested();
            if (distance[Sink] == Unreachable)
                return false;

            // Finish all reachable nodes before adjusting potentials, including nodes beyond the sink.
            for (int node = 0; node < potential.Length; node++)
            {
                if (distance[node] != Unreachable)
                    potential[node] += distance[node];
            }

            // Every source-to-sink path uses a unit-capacity fractional cell edge.
            for (int node = Sink; node != Source;)
            {
                Edge edge = predecessor[node]!;
                edge.Capacity--;
                adjacency[node][edge.ReverseIndex].Capacity++;
                node = edge.From;
            }

            remaining--;
            onPathAugmented?.Invoke();
        }

        return true;
    }

    internal List<int> ReachableIndexes(int offset, int count)
    {
        var indexes = new List<int>();
        for (int index = 0; index < count; index++)
        {
            if (distance[offset + index] != Unreachable)
                indexes.Add(index);
        }

        return indexes;
    }

    private void FindShortestPaths(CancellationToken cancellationToken)
    {
        for (int node = 0; node < distance.Length; node++)
            distance[node] = Unreachable;

        Array.Clear(settled, 0, settled.Length);
        Array.Clear(predecessor, 0, predecessor.Length);
        distance[Source] = 0;

        for (int node = NextNode(); node >= 0; node = NextNode())
        {
            cancellationToken.ThrowIfCancellationRequested();
            settled[node] = true;
            foreach (Edge edge in adjacency[node])
            {
                if (edge.Capacity == 0 || settled[edge.To])
                    continue;

                long reducedCost = edge.Cost + potential[node] - potential[edge.To];
                long candidate = distance[node] + reducedCost;
                if (candidate < distance[edge.To])
                {
                    distance[edge.To] = candidate;
                    predecessor[edge.To] = edge;
                }
            }
        }
    }

    private int NextNode()
    {
        int next = -1;
        long minimum = Unreachable;
        for (int node = 0; node < distance.Length; node++)
        {
            if (!settled[node] && distance[node] < minimum)
            {
                next = node;
                minimum = distance[node];
            }
        }

        return next;
    }

    internal sealed class Edge(int from, int to, int capacity, long cost, int reverseIndex)
    {
        internal int From { get; } = from;
        internal int To { get; } = to;
        internal int Capacity { get; set; } = capacity;
        internal long Cost { get; } = cost;
        internal int ReverseIndex { get; } = reverseIndex;
    }
}
