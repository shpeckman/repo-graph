module RepoGraph
  # Represents one commit.
  struct Commit
    # Returns the full commit ID.
    getter oid : String

    # Returns the IDs of the parents, the first parent first.
    getter parents : Array(String)

    # Returns the name of the author.
    getter author : String

    # Returns when the commit was committed.
    getter time : Time

    # Returns the first paragraph of the message as one line.
    getter subject : String

    def initialize(@oid : String, @parents : Array(String), @author : String, @time : Time, @subject : String)
    end
  end
end
