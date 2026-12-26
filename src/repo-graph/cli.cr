require "option_parser"

module RepoGraph
  # Runs the `repo-graph` command.
  module CLI
    private BANNER = <<-TEXT
      Usage: repo-graph [options] [REPO]

      Draws the commit graph of a git repository.
      REPO is one of these, or the current directory if left out:
        ./DIR, /DIR           a local repository
        OWNER/NAME            on GitHub, or on Tangled if OWNER is a domain name
        FORGE:OWNER/NAME      FORGE is github, gitlab, tangled, codeberg or bitbucket
        HOST/PATH, URL        any host that git can read


      TEXT

    private enum Color
      Auto
      Always
      Never
    end

    # Runs the command with *args* and returns its exit status.
    def self.run(args : Array(String), output : IO, errors : IO) : Int32
      refs = [] of String
      branches = 20.as(Int32?)
      limit = 200
      glyphs = Renderer::UNICODE
      color = Color::Auto
      names = [] of String
      notice = nil

      parser = OptionParser.new do |options|
        options.banner = BANNER
        options.on("--ref NAME", "Start from this branch, tag or commit ID (repeatable)") { |name| refs << name }
        options.on("--branches N", "Show the default branch and the N most recent others (20)") { |text| branches = number(text, "--branches", 0) }
        options.on("--all", "Show all branches") { branches = nil }
        options.on("--limit N", "Show at most N commits (200)") { |text| limit = number(text, "--limit", 1) }
        options.on("--ascii", "Draw with ASCII characters") { glyphs = Renderer::ASCII }
        options.on("--color WHEN", "auto, always or never (auto)") do |text|
          color = Color.parse?(text) || raise InvalidInputError.new("--color must be auto, always or never")
        end
        options.on("--version", "Show the version") { notice = "repo-graph #{VERSION}" }
        options.on("-h", "--help", "Show this help") { notice = options.to_s }
        options.unknown_args { |before, after| names = before + after }
      end
      parser.parse(args.dup)

      if text = notice
        output.puts text
        return 0
      end
      raise InvalidInputError.new("expected one repository") if names.size > 1

      name = names.first? || "."
      history = read(name, Scope.new(refs, branches, limit))
      if history.commits.empty?
        errors.puts "repo-graph: the repository has no commits"
        return 0
      end
      Renderer.new(glyphs, color?(color, output), Terminal.width(output)).render(history, output)
      output.flush
      0
    rescue error : InvalidInputError | OptionParser::Exception
      errors.puts "repo-graph: #{Text.clean(error.message.to_s)}", "Try repo-graph --help."
      2
    rescue error : Error
      errors.puts "repo-graph: #{Text.clean(error.message.to_s)}"
      1
    rescue Git::Interrupted
      130
    rescue error : IO::Error
      # The reader of a pipe, such as a pager, may quit early.
      raise error unless error.os_error == Errno::EPIPE
      0
    end

    private def self.read(name : String, scope : Scope) : History
      address = Address.parse(name)
      History.read(address, scope)
    rescue error : Error
      raise error unless address && address.remote? && Dir.exists?(name)
      raise Error.new("#{error.message} (for the directory, write ./#{name})")
    end

    private def self.number(text : String, option : String, least : Int32) : Int32
      value = text.to_i?
      raise InvalidInputError.new("#{option} must be a number of at least #{least}") if value.nil? || value < least
      value
    end

    private def self.color?(color : Color, output : IO) : Bool
      case color
      in .always? then true
      in .never?  then false
      in .auto?   then output.tty? && ENV["NO_COLOR"]?.presence.nil? && ENV["TERM"]? != "dumb"
      end
    end
  end
end
