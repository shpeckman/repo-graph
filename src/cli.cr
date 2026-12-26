require "./repo-graph"

# An interrupted command cleans up and exits by itself while it reads.
Process.on_terminate { exit 130 unless RepoGraph::Git.interrupt }

exit RepoGraph::CLI.run(ARGV, STDOUT, STDERR)
