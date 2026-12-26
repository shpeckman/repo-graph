require "./spec_helper"

# Reads public repositories, so only on request: REPO_GRAPH_LIVE=1 crystal spec
if ENV["REPO_GRAPH_LIVE"]? == "1"
  describe "live" do
    %w[github:crystal-lang/crystal gitlab:gitlab-org/cli tangled:tangled.org/core rust-lang/rust].each do |name|
      it "reads #{name}" do
        history = RepoGraph::History.read(name, RepoGraph::Scope.new(limit: 120))
        history.commits.map(&.oid).uniq!.size.should eq(120)
        history.labels.should_not be_empty
        RepoGraph::Layout.new(history.commits).rows.size.should be >= 120
      end
    end
  end
end
