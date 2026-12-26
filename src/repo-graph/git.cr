module RepoGraph
  # :nodoc:
  #
  # Runs the git program. Nothing else starts processes.
  class Git
    # Raised when `.interrupt` stopped git.
    class Interrupted < Exception
    end

    # Messages are parsed, nothing may wait for an answer, and variables that
    # a hook or alias sets must not redirect git to another repository.
    private ENVIRONMENT = {
      "LC_ALL"                           => "C",
      "GIT_TERMINAL_PROMPT"              => "0",
      "GIT_ASKPASS"                      => "",
      "GIT_NO_LAZY_FETCH"                => "1",
      "GIT_DIR"                          => nil,
      "GIT_WORK_TREE"                    => nil,
      "GIT_COMMON_DIR"                   => nil,
      "GIT_INDEX_FILE"                   => nil,
      "GIT_OBJECT_DIRECTORY"             => nil,
      "GIT_ALTERNATE_OBJECT_DIRECTORIES" => nil,
      "GIT_SHALLOW_FILE"                 => nil,
      "GIT_NAMESPACE"                    => nil,
    } of String => String?

    # What hosts answer when a repository is missing or private. They do not
    # tell which.
    private DENIED = /not found|could not be found|does not exist|does not appear to be a git repository|could not read (Username|Password)|Authentication failed|(permission|access) denied|returned error: 40[134]/i

    @@running : Process? = nil
    @@interrupted = false
    @@guards = 0

    # Stops git and makes it impossible to start again. Returns `false` if the
    # caller has to exit by itself, as neither `#run` nor `.guard` will raise
    # `Interrupted`.
    def self.interrupt : Bool
      @@interrupted = true
      process = @@running
      process.try(&.terminate) rescue nil
      !process.nil? || @@guards > 0
    end

    # Runs a block that has to clean up even when interrupted.
    def self.guard(& : -> T) : T forall T
      @@guards += 1
      result = begin
        yield
      ensure
        @@guards -= 1
      end
      raise Interrupted.new if @@interrupted
      result
    end

    def initialize(@directory : String, @options = [] of String)
    end

    # Returns the output of a git command.
    def run(*args : String, input : String = "") : String
      status, output, errors = execute(args, input)
      raise Error.new(reason(errors)) unless status.success?
      output
    end

    # Returns the output of a git command, or `nil` if it fails.
    def run?(*args : String) : String?
      status, output, _ = execute(args, "")
      output if status.success?
    end

    private def execute(args, input : String) : {Process::Status, String, String}
      raise Interrupted.new if @@interrupted
      output, errors = IO::Memory.new, IO::Memory.new
      process = Process.new("git", ["-C", @directory] + @options + args.to_a, env: ENVIRONMENT,
        input: IO::Memory.new(input), output: output, error: errors)
      @@running = process
      status = process.wait
      raise Interrupted.new if @@interrupted
      {status, output.to_s, errors.to_s}
    rescue File::NotFoundError
      raise Error.new("the git program was not found")
    rescue error : IO::Error
      raise Error.new("git failed: #{error.message}")
    ensure
      @@running = nil
    end

    private def reason(errors : String) : String
      return "not found, or no access to it" if errors.matches?(DENIED)
      lines = errors.lines.map(&.strip).reject { |line| line.empty? || line.starts_with?("warning:") }
      # ssh tells the reason on the line before this one.
      closed = lines.index("fatal: Could not read from remote repository.")
      return lines[closed - 1] if closed && closed > 0
      line = lines.find(&.matches?(/\A(fatal|error|ssh|remote):/i)) || lines.last? || "git failed"
      line.sub(/\A(fatal|error): /i, "")
    end
  end
end
