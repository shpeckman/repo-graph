require "uri"

module RepoGraph
  # Tells where a repository is.
  #
  # ```
  # RepoGraph::Address.parse("crystal-lang/crystal").location  # => "https://github.com/crystal-lang/crystal"
  # RepoGraph::Address.parse("gitlab:gitlab-org/cli").location # => "https://gitlab.com/gitlab-org/cli"
  # RepoGraph::Address.parse("./crystal").remote?              # => false
  # ```
  struct Address
    # A host with short names. Repositories of a *nested* one can be in
    # groups of any depth, on others they are always OWNER/NAME.
    private record Forge, name : String, host : String, nested : Bool = false

    private GITHUB  = Forge.new("github", "github.com")
    private TANGLED = Forge.new("tangled", "tangled.org")
    private FORGES  = {
      GITHUB,
      TANGLED,
      Forge.new("gitlab", "gitlab.com", nested: true),
      Forge.new("codeberg", "codeberg.org"),
      Forge.new("bitbucket", "bitbucket.org"),
    }

    # Returns the URL or path for git.
    getter location : String

    # Returns `true` if the repository is read through a URL.
    getter? remote : Bool

    def initialize(@location : String, @remote : Bool)
    end

    # Returns the address that *text* stands for: a path, a URL, `HOST/PATH`,
    # `FORGE:OWNER/NAME`, or `OWNER/NAME` on GitHub or, if the owner is a
    # domain name or DID, on Tangled.
    #
    # Raises `InvalidInputError` if *text* names no repository.
    def self.parse(text : String) : Address
      raise InvalidInputError.new("the repository name is empty") if text.blank?
      return local(text) if text.starts_with?('/') || text.starts_with?('.') || text.starts_with?('~')
      return url(text) if text.includes?("://")
      return forge(TANGLED, text) if text.starts_with?("did:") || text.starts_with?('@')

      prefix, colon, rest = text.partition(':')
      if !colon.empty? && !prefix.includes?('/')
        known = FORGES.find { |item| item.name == prefix }
        # Without a known prefix this is the short form of an ssh URL.
        return known ? forge(known, rest) : new(text, remote: true)
      end

      parts = text.split('/', remove_empty: true)
      case
      when parts.size < 2
        local(text)
      when parts.size == 2 && !(FORGES.any? { |item| item != TANGLED && item.host == parts[0].downcase })
        forge(parts[0].includes?('.') ? TANGLED : GITHUB, text)
      when parts[0].includes?('.')
        url("https://#{text}")
      else
        raise InvalidInputError.new("#{text.inspect} is ambiguous: write gitlab:#{text} or ./#{text}")
      end
    end

    # Returns the location without a user name or password.
    def to_s(io : IO) : Nil
      io << (remote? ? location.sub(%r{://[^/@]*@}, "://") : location)
    end

    private def self.local(text : String) : Address
      new(Path[text].expand(home: true).to_s, remote: false)
    end

    private def self.forge(forge : Forge, path : String) : Address
      url("https://#{forge.host}/#{path.lchop('/')}")
    end

    # Cuts the address of a web page down to its repository.
    private def self.url(text : String) : Address
      return new(text, remote: true) unless text.starts_with?("https://") || text.starts_with?("http://")
      uri = URI.parse(text)
      host = uri.host.try(&.downcase.lchop("www."))
      raise InvalidInputError.new("the URL has no host") if host.nil? || host.empty?
      forge = FORGES.find { |item| item.host == host }
      # GitLab, which many run themselves, puts its pages below "/-/".
      return new(text.sub(%r{/-/.*}m, ""), remote: true) unless forge

      parts = URI.decode(uri.path).split('/', remove_empty: true)
      parts = parts.take_while { |part| part != "-" }
      parts = parts.first(2) unless forge.nested
      parts[0] = parts[0].lchop('@') if forge == TANGLED && !parts.empty?
      unless parts.size >= 2 || (forge == TANGLED && parts.first?.try(&.starts_with?("did:")))
        raise InvalidInputError.new("#{text} names no repository")
      end
      uri.host = host
      uri.path = "/#{parts.join('/')}"
      uri.query = uri.fragment = nil
      new(uri.to_s, remote: true)
    rescue URI::Error
      raise InvalidInputError.new("the URL is not valid")
    end
  end
end
