using System;
using System.Collections.Generic;
using System.Linq;

namespace CppBuildAdvisor
{
    public sealed class ProjectGraphMetrics
    {
        public int ProjectWidth { get; private set; }
        public long TranslationUnitOverlapUpperBound { get; private set; }
        public int DependencyDepth { get; private set; }

        public static ProjectGraphMetrics Calculate(int[][] dependencies, int[] sourceCounts)
        {
            int n = dependencies.Length;
            if (sourceCounts.Length != n || sourceCounts.Any(w => w < 0))
                throw new ArgumentException("Supply one nonnegative source count per project.");

            var reachable = new bool[n][];
            var depth = new int[n];
            var state = new int[n];
            for (int i = 0; i < n; i++)
                reachable[i] = new bool[n];

            for (int i = 0; i < n; i++)
                Visit(i, dependencies, reachable, depth, state);

            return new ProjectGraphMetrics
            {
                ProjectWidth = (int)AntichainWeight(reachable, Enumerable.Repeat(1, n).ToArray()),
                TranslationUnitOverlapUpperBound = AntichainWeight(reachable, sourceCounts),
                DependencyDepth = n == 0 ? 0 : depth.Max()
            };
        }

        private static void Visit(int node, int[][] dependencies, bool[][] reachable, int[] depth, int[] state)
        {
            if (state[node] == 1)
                throw new ArgumentException("Declared project dependencies contain a cycle at node " + node + ".");
            if (state[node] == 2)
                return;
            state[node] = 1;
            depth[node] = 1;
            foreach (int dependency in dependencies[node].Distinct())
            {
                if (dependency < 0 || dependency >= dependencies.Length)
                    throw new ArgumentException("Dependency index is outside the graph.");
                Visit(dependency, dependencies, reachable, depth, state);
                reachable[node][dependency] = true;
                for (int j = 0; j < dependencies.Length; j++)
                    reachable[node][j] |= reachable[dependency][j];
                depth[node] = Math.Max(depth[node], depth[dependency] + 1);
            }
            state[node] = 2;
        }

        private sealed class Edge
        {
            public int To;
            public int Reverse;
            public long Remaining;
        }

        // Weighted Dilworth reduction: duplicate each weighted node conceptually,
        // but use capacities instead of allocating one vertex per source file.
        private static long AntichainWeight(bool[][] reachable, int[] weights)
        {
            int n = weights.Length, source = 2 * n, sink = source + 1;
            var edges = new List<Edge>[sink + 1];
            for (int i = 0; i < edges.Length; i++)
                edges[i] = new List<Edge>();
            long total = weights.Sum(w => (long)w);
            for (int i = 0; i < n; i++)
            {
                AddEdge(edges, source, i, weights[i]);
                AddEdge(edges, i + n, sink, weights[i]);
                for (int j = 0; j < n; j++)
                    if (reachable[i][j])
                        AddEdge(edges, i, j + n, total + 1);
            }

            long flow = 0;
            var level = new int[edges.Length];
            while (true)
            {
                Array.Fill(level, -1);
                level[source] = 0;
                var queue = new Queue<int>();
                queue.Enqueue(source);
                while (queue.Count > 0)
                {
                    int node = queue.Dequeue();
                    foreach (Edge edge in edges[node])
                        if (edge.Remaining > 0 && level[edge.To] < 0)
                        {
                            level[edge.To] = level[node] + 1;
                            queue.Enqueue(edge.To);
                        }
                }
                if (level[sink] < 0)
                    break;
                var cursor = new int[edges.Length];
                long sent;
                while ((sent = Send(source, sink, long.MaxValue, edges, level, cursor)) > 0)
                    flow += sent;
            }
            return total - flow;
        }

        private static void AddEdge(List<Edge>[] edges, int from, int to, long capacity)
        {
            var forward = new Edge { To = to, Reverse = edges[to].Count, Remaining = capacity };
            var reverse = new Edge { To = from, Reverse = edges[from].Count, Remaining = 0 };
            edges[from].Add(forward);
            edges[to].Add(reverse);
        }

        private static long Send(int node, int sink, long amount, List<Edge>[] edges, int[] level, int[] cursor)
        {
            if (node == sink)
                return amount;
            for (; cursor[node] < edges[node].Count; cursor[node]++)
            {
                Edge edge = edges[node][cursor[node]];
                if (edge.Remaining == 0 || level[edge.To] != level[node] + 1)
                    continue;
                long sent = Send(edge.To, sink, Math.Min(amount, edge.Remaining), edges, level, cursor);
                if (sent == 0)
                    continue;
                edge.Remaining -= sent;
                edges[edge.To][edge.Reverse].Remaining += sent;
                return sent;
            }
            return 0;
        }
    }
}
