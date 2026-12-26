require "file_utils"
require "random/secure"

module RepoGraph
  # :nodoc:
  #
  # Reads a repository through a temporary clone that has only commits, and
  # only as many as the graph needs. Works with every host git can read.
  class Remote
    # Commits per start in the first fetch, which shows how busy the
    # repository is.
    private DEPTH = 10

    # Most fetches by date before the one by depth.
    private ROUNDS = 5

    # Settings that keep the user's own from changing the clone, and git from
    # tidying it up in the background.
    private OPTIONS = {
      "gc.auto=0", "maintenance.auto=false", "core.hooksPath=/dev/null", "clone.defaultRemoteName=origin",
    }.flat_map { |setting| ["-c", setting] }

    # Yields the repository at *address* and removes the clone afterwards.
    def self.open(address : Address, & : Remote -> T) : T forall T
      directory = File.join(Dir.tempdir, "repo-graph-#{Random::Secure.hex(8)}")
      Git.guard do
        Dir.mkdir(directory, 0o700)
        begin
          clone(address, directory)
          yield new(directory)
        ensure
          FileUtils.rm_rf(directory)
        end
      end
    end

    private def self.clone(address : Address, directory : String) : Nil
      Git.new(directory, OPTIONS).run("clone", "-q", "--bare", "--template=", "--depth=1", "--no-single-branch",
        "--filter=tree:0", "--", address.location, directory)
    rescue error : Error
      raise Error.new("cannot read #{address}: #{error.message}")
    end

    def initialize(@directory : String)
      @git = Git.new(@directory, OPTIONS)
    end

    def read(scope : Scope) : History
      refs = Refs.read(@git)
      starts = refs.starts(scope) { |name| commit?(name) }
      # `limit` starts are enough: each is listed before any older one.
      tips = History.list(@git, starts, scope.limit, walk: false)
      History.new(widen(tips, scope.limit), refs.labels)
    end

    private def commit?(name : String) : String?
      return unless name.matches?(/\A([0-9a-f]{40}|[0-9a-f]{64})\z/i)
      History.commit?(@git, name) || begin
        fetch([name], "--depth=1")
        History.commit?(@git, name)
      rescue Error
        nil
      end
    end

    # Fetches older commits until all listed ones have their parents.
    #
    # A fixed depth would do, but reaches very many commits where there are
    # many merges. Fetches by date do not, so the first commits serve to guess
    # the date.
    private def widen(tips : Array(Commit), limit : Int32) : Array(Commit)
      return tips if tips.empty?
      newest = tips.first.time
      window = 1.hour
      fetch(tips.map(&.oid), "--depth=#{Math.min(DEPTH, limit + 1)}")
      ROUNDS.times do
        commits = list(tips, limit)
        known = known(commits)
        return commits if known == commits.size
        span = Math.max(newest - commits[known].time, 1.hour)
        window = Math.max(window * 4, span * (1.5 * limit / Math.max(known, 1)))
        break if window.total_seconds >= newest.to_unix
        since = newest - window
        begin
          fetch(tips.select { |tip| tip.time >= since }.map(&.oid), "--shallow-since=#{since.to_rfc3339}")
        rescue Error
          # Not every server can do this.
          break
        end
      end
      # No listed commit can be deeper than this.
      fetch(tips.map(&.oid), "--depth=#{limit + 1}")
      list(tips, limit)
    end

    private def list(tips : Array(Commit), limit : Int32) : Array(Commit)
      History.list(@git, tips.map(&.oid), limit)
    end

    # Returns how many commits precede the first one whose parents were not fetched.
    private def known(commits : Array(Commit)) : Int32
      cut = shallow.to_set
      commits.index { |commit| cut.includes?(commit.oid) } || commits.size
    end

    # Full IDs keep working when a branch moves in the meantime.
    private def fetch(oids : Array(String), extent : String) : Nil
      @git.run("fetch", "-q", "--no-tags", "--no-write-fetch-head", "--filter=tree:0", extent, "--stdin", "origin",
        input: oids.join('\n') + "\n")
      forget_absent
    end

    # A fetch by date may name cut commits that it does not send, as they are
    # behind another cut commit. The next fetch would fail because of them.
    private def forget_absent : Nil
      cut = shallow
      return if cut.empty?
      found = @git.run("cat-file", "--batch-check", input: cut.join('\n') + "\n").each_line.map(&.ends_with?(" missing")).to_a
      present = cut.zip(found).compact_map { |oid, missing| oid unless missing }
      return if present.size == cut.size
      File.write(shallow_path, present.join { |oid| "#{oid}\n" })
    end

    # Returns the IDs of the commits whose parents were not fetched.
    private def shallow : Array(String)
      File.exists?(shallow_path) ? File.read_lines(shallow_path) : [] of String
    end

    private def shallow_path : String
      File.join(@directory, "shallow")
    end
  end
end
