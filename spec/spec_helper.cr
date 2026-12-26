require "spec"
require "file_utils"
require "random/secure"
require "../src/repo-graph"

# Keeps the user's settings out of the specs.
ENV["GIT_CONFIG_GLOBAL"] = "/dev/null"
ENV["GIT_CONFIG_NOSYSTEM"] = "1"

module GraphHelper
  TIME = Time.utc(2026, 1, 2, 3, 4, 5)

  # Builds commits from "C AB,B A,A": a name and its parents, newest first,
  # each an hour older than the one before.
  def self.commits(text : String) : Array(RepoGraph::Commit)
    text.split(',').map_with_index do |entry, index|
      name, _, parents = entry.strip.partition(' ')
      commit(name, parents.chars.map(&.to_s), TIME - index.hours)
    end
  end

  def self.commit(oid : String, parents : Array(String), time : Time = TIME, message : String = "change #{oid}",
                  author : String = "Ann") : RepoGraph::Commit
    RepoGraph::Commit.new(oid, parents, author, time, message)
  end

  # Draws the graph alone, with the names of the commits as their dots.
  def self.draw(commits : Array(RepoGraph::Commit)) : Array(String)
    RepoGraph::Layout.new(commits).rows.map do |row|
      row.cells.join do |cell|
        cell.kind.line? ? RepoGraph::Renderer::UNICODE.lines[cell.links.value] : commits[row.commit].oid
      end.rstrip
    end
  end
end

# A repository in a temporary directory, made without `git commit`, so that
# dates are exact and many commits take no time.
class Fixture
  # A commit to make: the indices of its parents, all lower than its own, and
  # its time in seconds after `GraphHelper::TIME`.
  record Change, parents : Array(Int32), time : Int64

  getter path : String

  # Returns the commit IDs, in the order of the changes.
  getter oids = [] of String

  # Makes a repository for the block and removes it afterwards.
  def self.open(changes : Array(Change), branches : Hash(String, Int32), & : Fixture ->) : Nil
    path = File.join(Dir.tempdir, "repo-graph-spec-#{Random::Secure.hex(8)}")
    Dir.mkdir(path)
    begin
      yield new(path, changes, branches)
    ensure
      FileUtils.rm_rf(path)
    end
  end

  def initialize(@path : String, changes : Array(Change), branches : Hash(String, Int32))
    git("init", "-q", "--bare", "--initial-branch=main", ".")
    git("config", "uploadpack.allowFilter", "true")
    git("config", "uploadpack.allowAnySHA1InWant", "true")
    marks = File.join(@path, "marks")
    git("fast-import", "--quiet", "--export-marks=#{marks}", input: stream(changes, branches))
    unless changes.empty?
      found = File.read_lines(marks).to_h { |line| {line.split[0].lchop(':').to_i, line.split[1]} }
      @oids = Array.new(changes.size) { |index| found[index + 1] }
    end
  end

  # Returns the address that makes git use its network protocol.
  def url : String
    "file://#{@path}"
  end

  def git(*args : String, input : String = "") : String
    output = IO::Memory.new
    errors = IO::Memory.new
    environment = {
      "GIT_AUTHOR_NAME" => "Ann", "GIT_AUTHOR_EMAIL" => "ann@example.org",
      "GIT_COMMITTER_NAME" => "Ann", "GIT_COMMITTER_EMAIL" => "ann@example.org",
    }
    status = Process.run("git", ["-C", @path, *args], env: environment, input: IO::Memory.new(input), output: output,
      error: errors)
    raise "git #{args.join(' ')}: #{errors}" unless status.success?
    output.to_s
  end

  # Returns what git itself lists: each commit with its parents.
  def expected(limit : Int32, *starts : String) : Array(String)
    git("rev-list", "--date-order", "--parents", "--max-count=#{limit}", *starts).lines
  end

  private def stream(changes, branches) : String
    String.build do |io|
      changes.each_with_index do |change, index|
        # A ref of its own, as an existing one would add a parent.
        io << "commit refs/fixture/" << index << "\nmark :" << index + 1 << '\n'
        io << "committer Ann <ann@example.org> " << GraphHelper::TIME.to_unix + change.time << " +0000\n"
        message = "change #{index}"
        io << "data " << message.bytesize << '\n' << message << '\n'
        change.parents.each_with_index do |parent, position|
          io << (position == 0 ? "from :" : "merge :") << parent + 1 << '\n'
        end
        io << '\n'
      end
      branches.each { |name, index| io << "reset refs/heads/" << name << "\nfrom :" << index + 1 << "\n\n" }
      changes.each_index { |index| io << "reset refs/fixture/" << index << "\nfrom " << "0" * 40 << "\n\n" }
    end
  end
end
