module RepoGraph
  # Raised when a repository cannot be read.
  class Error < Exception
  end

  # Raised when an address or a scope makes no sense.
  class InvalidInputError < Error
  end
end
