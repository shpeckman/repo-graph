module RepoGraph
  # Represents a branch or tag name shown at a commit.
  struct Label
    enum Kind
      # The default branch, or the current one of a local repository.
      Default
      Branch
      # A branch of another repository, as last fetched.
      Remote
      Tag
    end

    getter name : String
    getter kind : Kind

    def initialize(@name : String, @kind : Kind)
    end
  end

  # :nodoc:
  #
  # Contains the branches and tags of a repository.
  class Refs
    private record Tip, label : Label, oid : String, time : Int64 = 0_i64

    private FIELDS = "%(refname)%00%(objectname)%00%(committerdate:unix)%00%(symref)"

    def initialize(@tips : Array(Tip))
    end

    def self.read(git : Git) : Refs
      head = git.run?("symbolic-ref", "-q", "HEAD").try(&.chomp)
      tips = [] of Tip
      if head.nil? && (oid = git.run?("rev-parse", "-q", "--verify", "HEAD^{commit}"))
        tips << Tip.new(Label.new("HEAD", :default), oid.chomp)
      end
      git.run("for-each-ref", "--format=#{FIELDS}", "refs/heads", "refs/remotes").each_line do |line|
        name, oid, time, target = line.split('\0')
        next unless target.empty?
        kind = case
               when name == head                     then Label::Kind::Default
               when name.starts_with?("refs/heads/") then Label::Kind::Branch
               else                                       Label::Kind::Remote
               end
        tips << Tip.new(Label.new(name.split('/', 3).last, kind), oid, time.to_i64? || 0_i64)
      end
      new(tips.concat(tags(git)).sort_by!(&.label.kind))
    end

    # Tags may point to trees, which a clone of commits lacks. `for-each-ref`
    # fails on those.
    private def self.tags(git : Git) : Array(Tip)
      targets = {} of String => String
      # Fails if there are no tags.
      git.run?("show-ref", "--tags", "--dereference").try &.each_line do |line|
        oid, _, name = line.partition(' ')
        # The line of the tagged object follows the line of the tag.
        targets[name.lchop("refs/tags/").rchop("^{}")] = oid
      end
      targets.map { |name, oid| Tip.new(Label.new(name, :tag), oid) }
    end

    # Returns the names by commit ID.
    def labels : Hash(String, Array(Label))
      labels = {} of String => Array(Label)
      @tips.each { |tip| (labels[tip.oid] ||= [] of Label) << tip.label }
      labels
    end

    # Returns the IDs of the commits *scope* starts from. Yields what may be
    # the ID of a commit to get its full ID, or `nil` if it is none.
    def starts(scope : Scope, & : String -> String?) : Array(String)
      unless scope.refs.empty?
        return scope.refs.map do |name|
          tip = @tips.find { |item| name == "HEAD" ? item.label.kind.default? : item.label.name == name }
          yield(tip ? tip.oid : name) || raise Error.new("there is no branch, tag or commit #{name.inspect}")
        end.uniq!
      end

      default, others = @tips.reject(&.label.kind.tag?).partition(&.label.kind.default?)
      others.sort_by! { |tip| -tip.time }
      if count = scope.branches
        others = others.first(count)
      end
      (default + others).map(&.oid).uniq!
    end
  end
end
