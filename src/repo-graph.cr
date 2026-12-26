require "./repo-graph/*"

# Draws the commit graph of git repositories, local or on any host.
#
# ```
# history = RepoGraph::History.read("github:crystal-lang/crystal")
# RepoGraph::Renderer.new(color: true).render(history, STDOUT)
# ```
module RepoGraph
  VERSION = {{ `shards version "#{__DIR__}"`.chomp.stringify }}
end
