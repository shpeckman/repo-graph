module RepoGraph
  # :nodoc:
  #
  # Makes text from repositories safe to print and measures it.
  module Text
    ELLIPSIS = "…"

    # Zero-width, bidirectional and other invisible formatting characters.
    private INVISIBLE = {
      0x00AD..0x00AD, 0x061C..0x061C, 0x180E..0x180E, 0x200B..0x200F, 0x2028..0x202E,
      0x2060..0x206F, 0xFEFF..0xFEFF, 0xFFF9..0xFFFB, 0xE0000..0xE007F,
    }

    # Characters that take two columns.
    private WIDE = {
      0x1100..0x115F, 0x231A..0x231B, 0x23E9..0x23EC, 0x25FD..0x25FE, 0x2614..0x2615, 0x26A1..0x26A1,
      0x2705..0x2705, 0x2728..0x2728, 0x274C..0x274C, 0x2753..0x2755, 0x2757..0x2757, 0x2795..0x2797,
      0x2B50..0x2B50, 0x2E80..0x303E, 0x3041..0x33FF, 0x3400..0x4DBF, 0x4E00..0x9FFF, 0xA000..0xA4CF,
      0xA960..0xA97F, 0xAC00..0xD7A3, 0xF900..0xFAFF, 0xFE30..0xFE6F, 0xFF00..0xFF60, 0xFFE0..0xFFE6,
      0x1F300..0x1F64F, 0x1F680..0x1F6FF, 0x1F900..0x1F9FF, 0x1FA70..0x1FAFF, 0x20000..0x3FFFD,
    }

    def self.clean(text : String) : String
      String.build(text.bytesize) do |io|
        text.scrub.each_char do |char|
          if char == '\t'
            io << ' '
          elsif !char.control? && !INVISIBLE.any?(&.includes?(char.ord))
            io << char
          end
        end
      end
    end

    def self.width(char : Char) : Int32
      return 1 if char.ord < 0x300
      return 0 if char.mark?
      WIDE.any?(&.includes?(char.ord)) ? 2 : 1
    end

    def self.width(text : String) : Int32
      text.each_char.sum(0) { |char| width(char) }
    end

    # Returns *text*, shortened to *columns* if it is wider.
    def self.fit(text : String, columns : Int32) : String
      return text if width(text) <= columns
      return "" if columns < 1
      used = 1
      String.build do |io|
        text.each_char do |char|
          used += width(char)
          break if used > columns
          io << char
        end
        io << ELLIPSIS
      end
    end
  end
end
