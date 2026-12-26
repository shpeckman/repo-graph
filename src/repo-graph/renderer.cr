module RepoGraph
  # Writes a `History` as text.
  class Renderer
    # Maps cells to characters. Lines are ordered by the bits of `Cell::Links`.
    record Glyphs, lines : String, commit : Char, merge : Char

    UNICODE = Glyphs.new(" │││─╯╮┤─╰╭├─┴┬┼", '●', '○')
    ASCII   = Glyphs.new(" |||-'.+-'.+-+++", '*', 'o')

    private RESET  = "\e[0m"
    private LANES  = {"\e[36m", "\e[35m", "\e[33m", "\e[32m", "\e[34m"}
    private HASH   = "\e[33m"
    private DIM    = "\e[2m"
    private LABELS = {
      Label::Kind::Default => "\e[1;32m",
      Label::Kind::Branch  => "\e[32m",
      Label::Kind::Remote  => "\e[31m",
      Label::Kind::Tag     => "\e[1;33m",
    }

    # Creates a renderer. Lines are cut to *width* columns, unless it is `nil`.
    # Ages are relative to *now*.
    def initialize(@glyphs : Glyphs = UNICODE, @color : Bool = false, @width : Int32? = nil, @now : Time = Time.utc)
    end

    # Writes the graph of *history* to *io*.
    def render(history : History, io : IO) : Nil
      rows = Layout.new(history.commits).rows
      indent = rows.max_of?(&.cells.size) || 0
      # A very wide graph must not push all text off the screen.
      @width.try { |width| indent = Math.min(indent, width // 2) }
      rows.each do |row|
        line = Line.new(io, @color, @width)
        draw(row, line)
        describe(row, history, line, indent + 2)
        io << '\n'
      end
    end

    private def draw(row : Row, line : Line) : Nil
      row.cells.each do |cell|
        glyph = case cell.kind
                in .line?   then @glyphs.lines[cell.links.value]
                in .commit? then @glyphs.commit
                in .merge?  then @glyphs.merge
                end
        line.put(glyph.to_s, cell.blank? ? nil : LANES[cell.lane % LANES.size])
      end
    end

    private def describe(row : Row, history : History, line : Line, indent : Int32) : Nil
      return if row.line > 1
      commit = history.commits[row.commit]
      if row.line == 1
        subject = Text.clean(commit.subject)
        return if subject.empty?
        line.pad(indent)
        line.put(subject)
      else
        line.pad(indent)
        line.put(commit.oid[0, 8], HASH)
        line.put("  ")
        line.put(age(commit.time).rjust(4), DIM)
        line.put("  ")
        line.put(Text.clean(commit.author))
        history.labels[commit.oid]?.try &.each do |label|
          line.put(" ")
          line.put("[#{Text.clean(label.name)}]", LABELS[label.kind])
        end
      end
    end

    private def age(time : Time) : String
      span = @now - time
      case
      when span < 1.minute then "now"
      when span < 1.hour   then "#{span.total_minutes.to_i}m"
      when span < 1.day    then "#{span.total_hours.to_i}h"
      when span < 14.days  then "#{span.total_days.to_i}d"
      when span < 60.days  then "#{span.total_days.to_i // 7}w"
      when span < 365.days then "#{span.total_days.to_i // 30}mo"
      else                      "#{span.total_days.to_i // 365}y"
      end
    end

    # Writes one line and stops at the last column.
    private class Line
      @column = 0
      @full = false

      def initialize(@io : IO, @color : Bool, @width : Int32?)
      end

      def put(text : String, style : String? = nil) : Nil
        return if @full || text.empty?
        size = Text.width(text)
        if (width = @width) && @column + size > width
          text = Text.fit(text, width - @column)
          size = Text.width(text)
          @full = true
          return if text.empty?
        end
        @column += size
        if @color && style
          @io << style << text << RESET
        else
          @io << text
        end
      end

      # Moves to *column*, but at least two columns on when something is there.
      def pad(column : Int32) : Nil
        put(" " * Math.max(column - @column, 2))
      end
    end
  end
end
