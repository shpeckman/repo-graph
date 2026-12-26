module RepoGraph
  # :nodoc:
  module Terminal
    private lib LibTerminal
      struct Winsize
        rows : UInt16
        columns : UInt16
        x_pixels : UInt16
        y_pixels : UInt16
      end

      fun ioctl(fd : Int32, request : LibC::ULong, ...) : Int32
    end

    private TIOCGWINSZ = {{ flag?(:linux) ? 0x5413 : 0x40087468 }}

    # Returns the columns of the terminal behind *io*, or `nil` if it is none.
    def self.width(io : IO) : Int32?
      return unless io.is_a?(IO::FileDescriptor) && io.tty?
      size = LibTerminal::Winsize.new
      status = LibTerminal.ioctl(io.fd, LibC::ULong.new(TIOCGWINSZ), pointerof(size))
      size.columns.to_i if status == 0 && size.columns > 0
    end
  end
end
