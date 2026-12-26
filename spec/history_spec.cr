require "./spec_helper"

private alias Change = Fixture::Change
private alias History = RepoGraph::History
private alias Scope = RepoGraph::Scope

private def listed(history : History) : Array(String)
  history.commits.map { |commit| ([commit.oid] + commit.parents).join(' ') }
end

private def linear(count : Int32, step : Int64 = 3600_i64) : Array(Change)
  Array.new(count) { |index| Change.new(index == 0 ? [] of Int32 : [index - 1], index * step) }
end

# Makes many short branches that are merged again. With *skew*, some commits
# claim to be older than their parents.
private def busy(count : Int32, seed : Int32, skew : Bool = false) : Array(Change)
  random = Random.new(seed)
  Array.new(count) do |index|
    parents = [] of Int32
    if index > 0
      parents << Math.max(index - 1 - random.rand(12), 0)
      parents << Math.max(index - 1 - random.rand(60), 0) if random.rand(3) == 0
    end
    time = index * 1800_i64
    time -= random.rand(400_000) if skew && random.rand(20) == 0
    Change.new(parents.uniq, time)
  end
end

private def tips(count : Int32) : Hash(String, Int32)
  branches = {"main" => count - 1}
  8.times { |index| branches["topic#{index}"] = Math.max(count - 2 - index * index * 5, 0) }
  branches
end

private def leftovers : Array(String)
  Dir.children(Dir.tempdir).select(&.matches?(/\Arepo-graph-[0-9a-f]{16}\z/))
end

describe RepoGraph::History do
  {
    "a merge-heavy repository"  => busy(1500, 1),
    "another"                   => busy(1500, 2),
    "dates that go back"        => busy(1500, 3, skew: true),
    "a quiet linear repository" => linear(1500, 5_000_000_i64 // 10),
    "less than the limit"       => busy(120, 4),
  }.each do |name, changes|
    it "reads the same from far as git from near: #{name}" do
      Fixture.open(changes, tips(changes.size)) do |fixture|
        expected = fixture.expected(200, "--branches")
        listed(History.read(fixture.path)).should eq(expected)
        history = History.read(fixture.url)
        listed(history).should eq(expected)
        history.labels.should eq(History.read(fixture.path).labels)
      end
    end
  end

  it "reads one commit" do
    Fixture.open(linear(1), {"main" => 0}) do |fixture|
      [fixture.path, fixture.url].each do |address|
        history = History.read(address)
        listed(history).should eq([fixture.oids[0]])
        commit = history.commits[0]
        {commit.subject, commit.author, commit.time}.should eq({"change 0", "Ann", GraphHelper::TIME})
      end
    end
  end

  it "reads an empty repository" do
    Fixture.open([] of Change, {} of String => Int32) do |fixture|
      [fixture.path, fixture.url].each do |address|
        history = History.read(address)
        history.commits.should be_empty
        history.labels.should be_empty
      end
    end
  end

  it "starts from the refs asked for" do
    changes = busy(1500, 5)
    Fixture.open(changes, tips(1500).merge({"old" => 300})) do |fixture|
      fixture.git("tag", "light", fixture.oids[200])
      fixture.git("tag", "-a", "-m", "release", "full", fixture.oids[400])
      {
        "old"             => 300,
        "light"           => 200,
        "full"            => 400,
        "HEAD"            => 1499,
        fixture.oids[250] => 250,
      }.each do |ref, index|
        expected = fixture.expected(50, fixture.oids[index])
        [fixture.path, fixture.url].each do |address|
          listed(History.read(address, Scope.new([ref], limit: 50))).should eq(expected)
        end
      end
    end
  end

  it "takes the default branch and the most recent others" do
    changes = linear(3) + [Change.new([0], 90_000_i64), Change.new([0], 80_000_i64)]
    Fixture.open(changes, {"main" => 2, "new" => 3, "older" => 4}) do |fixture|
      [fixture.path, fixture.url].each do |address|
        listed(History.read(address, Scope.new(branches: 1))).should eq(
          fixture.expected(9, fixture.oids[2], fixture.oids[3]))
        listed(History.read(address, Scope.new(branches: 0))).should eq(fixture.expected(9, fixture.oids[2]))
        listed(History.read(address, Scope.new(branches: nil))).should eq(fixture.expected(9, "--branches"))
      end
    end
  end

  it "names branches and tags" do
    Fixture.open(linear(3), {"main" => 2, "topic/a" => 1}) do |fixture|
      fixture.git("tag", "-a", "-m", "release", "v1", fixture.oids[1])
      tree = fixture.git("rev-parse", "#{fixture.oids[0]}^{tree}").chomp
      fixture.git("tag", "tree", tree)
      [fixture.path, fixture.url].each do |address|
        labels = History.read(address).labels
        labels[fixture.oids[2]].map { |label| {label.name, label.kind.to_s} }.should eq([{"main", "Default"}])
        labels[fixture.oids[1]].map { |label| {label.name, label.kind.to_s} }.should eq(
          [{"topic/a", "Branch"}, {"v1", "Tag"}])
        expect_raises(RepoGraph::Error, %(there is no branch, tag or commit "tree")) do
          History.read(address, Scope.new(["tree"]))
        end
      end
    end
  end

  it "names the remote branches and a detached HEAD of a local repository" do
    Fixture.open(linear(3), {"main" => 1}) do |fixture|
      fixture.git("update-ref", "refs/remotes/origin/main", fixture.oids[2])
      fixture.git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main")
      fixture.git("update-ref", "--no-deref", "HEAD", fixture.oids[0])
      File.write(File.join(fixture.path, "HEAD"), "#{fixture.oids[0]}\n")
      labels = History.read(fixture.path).labels
      labels[fixture.oids[0]].map { |label| {label.name, label.kind.to_s} }.should eq([{"HEAD", "Default"}])
      labels[fixture.oids[2]].map { |label| {label.name, label.kind.to_s} }.should eq([{"origin/main", "Remote"}])
    end
  end

  it "takes short commit IDs only from a local repository" do
    Fixture.open(linear(3), {"main" => 2}) do |fixture|
      short = fixture.oids[1][0, 12]
      listed(History.read(fixture.path, Scope.new([short]))).should eq(fixture.expected(9, short))
      expect_raises(RepoGraph::Error, "there is no branch") { History.read(fixture.url, Scope.new([short])) }
    end
  end

  it "reports what does not exist and leaves nothing behind" do
    before = leftovers
    Fixture.open(linear(3), {"main" => 2}) do |fixture|
      [fixture.path, fixture.url].each do |address|
        ["nope", "--all", "f" * 40].each do |ref|
          expect_raises(RepoGraph::Error, "there is no branch, tag or commit #{ref.inspect}") do
            History.read(address, Scope.new([ref]))
          end
        end
        expect_raises(RepoGraph::Error, "cannot read") { History.read("#{address}-nope") }
      end
    end
    (leftovers - before).should be_empty
  end

  it "tells why ssh failed" do
    before = ENV["GIT_SSH_COMMAND"]?
    ENV["GIT_SSH_COMMAND"] = "sh -c 'echo Host key verification failed. >&2; exit 255'"
    expect_raises(RepoGraph::Error, /: Host key verification failed\.\z/) do
      RepoGraph::History.read("git@example.invalid:some/repo")
    end
  ensure
    ENV["GIT_SSH_COMMAND"] = before
  end

  it "rejects impossible scopes" do
    expect_raises(RepoGraph::InvalidInputError, "at least 1") { Scope.new(limit: 0) }
    expect_raises(RepoGraph::InvalidInputError, "negative") { Scope.new(branches: -1) }
  end
end
