module RepoGraph
  # Represents one character cell of a graph row.
  struct Cell
    # Lists the sides of the cell its line reaches.
    @[Flags]
    enum Links : UInt8
      Up
      Down
      Left
      Right
    end

    # Lists what a cell shows.
    enum Kind : UInt8
      Line
      Commit
      Merge
    end

    getter links : Links
    getter kind : Kind

    # Returns the number of the lane the line belongs to, counted from the left.
    getter lane : Int32

    def initialize(@links : Links = Links::None, @lane : Int32 = 0, @kind : Kind = Kind::Line)
    end

    def blank? : Bool
      links.none? && kind.line?
    end

    # Returns the cell with *more* links.
    def link(more : Links) : Cell
      Cell.new(links | more, lane, kind)
    end
  end

  # Represents one text row of the graph.
  struct Row
    getter cells : Array(Cell)

    # Returns the index of the commit the row belongs to.
    getter commit : Int32

    # Returns the position among the rows of the commit: 0 has the commit
    # itself, 1 and above connect it to the commits below.
    getter line : Int32

    def initialize(@cells : Array(Cell), @commit : Int32, @line : Int32)
    end
  end

  # Places commits on lanes and connects them to their parents.
  #
  # Lanes are in the even columns. Every commit has at least two rows.
  class Layout
    private FREE = -1

    getter rows : Array(Row)

    # Arranges *commits*, which must be sorted children first.
    #
    # Raises `ArgumentError` when a parent precedes its child.
    def initialize(commits : Indexable(Commit))
      @rows = Array(Row).new(commits.size * 2)
      @lanes = [] of Int32
      place(resolve(commits))
    end

    # Turns ids into indexes. Parents outside of *commits* get the numbers after the last index.
    private def resolve(commits) : Array(Array(Int32))
      numbers = Hash(String, Int32).new(initial_capacity: commits.size)
      commits.each_with_index { |commit, index| numbers[commit.oid] = index }
      commits.map_with_index do |commit, index|
        commit.parents.uniq.map do |oid|
          number = numbers.put_if_absent(oid) { numbers.size }
          raise ArgumentError.new("commit #{oid} precedes its child #{commit.oid}") if number <= index
          number
        end
      end.to_a
    end

    private def place(graph : Array(Array(Int32))) : Nil
      graph.each_with_index do |parents, index|
        waiting = @lanes.index(index)
        lane = waiting || occupy(index)
        cells = verticals
        links = Cell::Links::None
        links |= Cell::Links::Up if waiting
        links |= Cell::Links::Down unless parents.empty?
        cells[lane * 2] = Cell.new(links, lane, parents.size > 1 ? Cell::Kind::Merge : Cell::Kind::Commit)
        add(cells, index, 0)

        @lanes[lane] = parents.first? || FREE
        connect(parents, lane, index)
      end
    end

    # Adds the rows between the commit *index* and the next one. The first
    # leads to further parents, and lanes that meet at the next commit join.
    # Both share a row only where they cannot touch.
    private def connect(parents : Array(Int32), lane : Int32, index : Int32) : Nil
      fresh = [] of Int32
      forks = (1...parents.size).map do |position|
        parent = parents[position]
        nearest(parent, lane) || occupy(parent).tap { |taken| fresh << taken }
      end
      joins = [] of Int32
      @lanes.each_with_index { |number, column| joins << column if number == index + 1 }

      cells = verticals
      fresh.each { |column| cells[column * 2] = Cell.new(Cell::Links::Down, column) }
      line = 1
      unless forks.empty?
        bridge(cells, lane, forks)
        if joins.size > 1 && overlap?(forks, lane, joins)
          add(cells, index, line)
          cells = verticals
          line += 1
        end
      end
      if joins.size > 1
        hub = joins.shift
        joins.each do |column|
          cells[column * 2] = Cell.new(Cell::Links::Up, column)
          @lanes[column] = FREE
        end
        bridge(cells, hub, joins)
      end
      add(cells, index, line)
      while @lanes.last? == FREE
        @lanes.pop
      end
    end

    private def overlap?(forks : Array(Int32), lane : Int32, joins : Array(Int32)) : Bool
      first, last = forks.minmax
      joins.first <= Math.max(last, lane) && Math.min(first, lane) <= joins.last
    end

    private def nearest(number : Int32, lane : Int32) : Int32?
      best = nil
      @lanes.each_with_index do |waiting, column|
        next unless waiting == number
        best = column if best.nil? || (column - lane).abs < (best - lane).abs
      end
      best
    end

    # Gives the leftmost free lane to *number*.
    private def occupy(number : Int32) : Int32
      if lane = @lanes.index(FREE)
        @lanes[lane] = number
        lane
      else
        @lanes << number
        @lanes.size - 1
      end
    end

    private def verticals : Array(Cell)
      Array(Cell).new(Math.max(@lanes.size * 2 - 1, 0)) do |column|
        lane = column // 2
        if column.even? && @lanes[lane] != FREE
          Cell.new(Cell::Links::Up | Cell::Links::Down, lane)
        else
          Cell.new
        end
      end
    end

    # Draws lines from the lane *hub* to the lanes *members*. Lanes that are
    # only crossed stay whole. The nearest member is drawn last, so each piece
    # has the lane of the nearest member it leads to.
    private def bridge(cells : Array(Cell), hub : Int32, members : Array(Int32)) : Nil
      members.sort_by { |member| -(member - hub).abs }.each do |member|
        rightward = member > hub
        away = rightward ? Cell::Links::Right : Cell::Links::Left
        back = rightward ? Cell::Links::Left : Cell::Links::Right
        step = rightward ? 1 : -1
        cells[hub * 2] = cells[hub * 2].link(away)
        column = hub * 2 + step
        until column == member * 2
          cell = cells[column]
          if column.even? && members.includes?(column // 2)
            cells[column] = cell.link(away | back)
          elsif !cell.links.up? && !cell.links.down?
            cells[column] = Cell.new(away | back, member)
          end
          column += step
        end
        cells[column] = cells[column].link(back)
      end
    end

    private def add(cells : Array(Cell), commit : Int32, line : Int32) : Nil
      while cells.last?.try(&.blank?)
        cells.pop
      end
      @rows << Row.new(cells, commit, line)
    end
  end
end
