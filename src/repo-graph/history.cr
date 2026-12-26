module RepoGraph
  # Selects the part of a history to read.
  struct Scope
    # Returns the branches, tags and commit IDs to start from. If empty, the
    # default branch and the most recent other branches are used.
    getter refs : Array(String)

    # Returns how many branches to use besides the default branch, or `nil` for all.
    getter branches : Int32?

    # Returns the greatest number of commits.
    getter limit : Int32

    # Raises `InvalidInputError` if *limit* is below 1 or *branches* is negative.
    def initialize(@refs : Array(String) = [] of String, @branches : Int32? = 20, @limit : Int32 = 200)
      raise InvalidInputError.new("the limit must be at least 1") if @limit < 1
      if (count = @branches) && count < 0
        raise InvalidInputError.new("the number of branches must not be negative")
      end
    end
  end

  # Contains commits, sorted children first, and the names that point to them.
  class History
    # The last second of the year 9999, the latest `Time` can hold.
    private LATEST = 253_402_300_799_i64

    getter commits : Array(Commit)

    # Returns the branches and tags by commit ID.
    getter labels : Hash(String, Array(Label))

    def initialize(@commits : Array(Commit), @labels = {} of String => Array(Label))
    end

    # Reads the history of the repository at *address*, in any form that
    # `Address.parse` takes.
    #
    # Raises `Error` when the repository cannot be read or a ref of *scope*
    # does not exist.
    def self.read(address : String, scope : Scope = Scope.new) : History
      read(Address.parse(address), scope)
    end

    # :ditto:
    def self.read(address : Address, scope : Scope = Scope.new) : History
      return Remote.open(address, &.read(scope)) if address.remote?
      git = Git.new(address.location)
      begin
        git.run("rev-parse", "--git-dir")
      rescue error : Error
        raise Error.new("cannot read #{address}: #{error.message}")
      end
      refs = Refs.read(git)
      starts = refs.starts(scope) { |name| commit?(git, name) }
      new(list(git, starts, scope.limit), refs.labels)
    end

    # :nodoc:
    # Returns the full ID of the commit *name* leads to.
    def self.commit?(git : Git, name : String) : String?
      git.run?("rev-parse", "-q", "--verify", "--end-of-options", "#{name}^{commit}").try(&.chomp)
    end

    # :nodoc:
    # Returns the first *limit* commits reachable from *starts*, or of
    # *starts* alone, the newest available commit first.
    def self.list(git : Git, starts : Array(String), limit : Int32, walk : Bool = true) : Array(Commit)
      return [] of Commit if starts.empty?
      # Unlike `git log`, this ignores the user's settings.
      lines = git.run("rev-list", walk ? "--date-order" : "--no-walk", "--max-count=#{limit}", "--no-commit-header",
        "--encoding=UTF-8", "--format=%H%x00%P%x00%an%x00%ct%x00%s", "--stdin", input: starts.join('\n') + "\n")
      lines.each_line.map do |line|
        oid, parents, author, time, subject = line.split('\0', 5)
        seconds = (time.to_i64? || 0_i64).clamp(0_i64, LATEST)
        Commit.new(oid, parents.split(' ', remove_empty: true), author, Time.unix(seconds), subject)
      end.to_a
    end
  end
end
