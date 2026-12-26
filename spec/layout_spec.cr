require "./spec_helper"

# The scenarios in `SCENARIOS` come from gitgraph.nvim
# (https://github.com/isakbm/gitgraph.nvim), lua/gitgraph/tests.lua:
#
# MIT License
#
# Copyright (c) 2024 Isak Buhl-Mortensen
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
SCENARIOS = {
  "foo"              => "G D,F C,E C,D AB,C A,B A,A",
  "bar"              => "F C,E B,D A,C BA,B A,A",
  "bi-crossing 1"    => "J G,I F,H F,G EB,F D,E A,D A,C A,B A,A",
  "bi-crossing 2"    => "G C,F D,E C,D CB,C A,B A,A",
  "branch out"       => "E AB,D B,C B,B A,A",
  "branch in"        => "F B,E BDC,D A,C A,B A,A",
  "ultra branch in"  => "H E,G E,F EDC,E B,D A,C A,B A,A",
  "alphred"          => "G DCBFE,F E,E D,D CA,C A,B A,A",
  "gustav"           => "G ABFCDE,F DCEB,E ACB,D A,C B,B A,A",
  "frank"            => "G EAFDC,F DEA,E C,D CA,C B,B A,A",
  "julia"            => "G BFDEAC,F ECBA,E ACB,D CA,C B,B A,A",
  "letieu"           => "H CG,G C,F BE,E BD,D BA,C B,B A,A",
  "different family" => "H F,G D,F E,E B,D C,C,B A,A",
  "strange 1"        => "G ADBEF,F CADEB,E DA,D BC,C BA,B A,A",
}

# Reads the parents of a commit back from the drawn lines alone.
class Tracer
  alias Links = RepoGraph::Cell::Links

  def initialize(@commits : Array(RepoGraph::Commit))
    @rows = RepoGraph::Layout.new(@commits).rows
  end

  # The commits the lines lead to, and the columns that run off the bottom.
  def parents(index : Int32) : {Set(String), Set(Int32)}
    found = Set(String).new
    open = Set(Int32).new
    row = @rows.index! { |candidate| candidate.commit == index && candidate.line == 0 }
    column = @rows[row].cells.index! { |cell| !cell.kind.line? }
    down(row, column, found, open, fork: true) if @rows[row].cells[column].links.down?
    {found, open}
  end

  private def down(row, column, found, open, fork = false) : Nil
    row += 1
    return open << column if row == @rows.size
    cell = @rows[row].cells[column]? || raise "line ends at row #{row}, column #{column}"
    raise "line enters a cell without an upper link" unless cell.links.up?
    return found << @commits[@rows[row].commit].oid unless cell.kind.line?
    down(row, column, found, open) if cell.links.down?
    return unless fork || !cell.links.down?
    across(row, column, -1, Links::Right, found, open) if cell.links.left?
    across(row, column, 1, Links::Left, found, open) if cell.links.right?
  end

  private def across(row, column, step, back, found, open) : Nil
    ahead = back.left? ? Links::Right : Links::Left
    loop do
      column += step
      links = @rows[row].cells[column].links
      next if links == (Links::Up | Links::Down)
      raise "broken line at row #{row}, column #{column}" unless links.includes?(back)
      down(row, column, found, open) if links.down?
      break unless links.includes?(ahead)
    end
  end
end

def check_edges(commits : Array(RepoGraph::Commit)) : Nil
  tracer = Tracer.new(commits)
  known = commits.map(&.oid).to_set
  commits.each_with_index do |commit, index|
    present, missing = commit.parents.not_nil!.uniq.partition { |oid| known.includes?(oid) }
    found, open = tracer.parents(index)
    found.should eq(present.to_set)
    open.size.should eq(missing.size)
  end
end

describe RepoGraph::Layout do
  it "draws nothing for no commits" do
    RepoGraph::Layout.new([] of RepoGraph::Commit).rows.should be_empty
  end

  it "keeps branches in their lanes and crossed lines whole" do
    GraphHelper.draw(GraphHelper.commits(SCENARIOS["foo"])).should eq([
      "G",
      "│",
      "│ F",
      "│ │",
      "│ │ E",
      "│ │ │",
      "D │ │",
      "├─│─│─╮",
      "│ ├─╯ │",
      "│ C   │",
      "│ │   │",
      "│ │   B",
      "├─┴───╯",
      "A",
      "",
    ])
  end

  it "draws a merge and its branch" do
    GraphHelper.draw(GraphHelper.commits("D BC,C A,B A,A")).should eq([
      "D", "├─╮", "│ C", "│ │", "B │", "├─╯", "A", "",
    ])
  end

  it "draws an octopus merge" do
    GraphHelper.draw(GraphHelper.commits("E BCD,D A,C A,B A,A")).should eq([
      "E", "├─┬─╮", "│ │ D", "│ │ │", "│ C │", "│ │ │", "B │ │", "├─┴─╯", "A", "",
    ])
  end

  it "separates histories without a common root" do
    GraphHelper.draw(GraphHelper.commits("D B,C A,B,A")).should eq([
      "D", "│", "│ C", "│ │", "B │", "  │", "  A", "",
    ])
  end

  it "keeps lanes of parents outside the window open" do
    GraphHelper.draw(GraphHelper.commits("C AX,B Y")).should eq([
      "C", "├─╮", "│ │ B", "│ │ │",
    ])
  end

  it "counts a repeated parent once" do
    GraphHelper.draw(GraphHelper.commits("B AA,A")).should eq(["B", "│", "A", ""])
  end

  it "colors a line by its lane" do
    rows = RepoGraph::Layout.new(GraphHelper.commits("D BC,C A,B A,A")).rows
    rows[1].cells.map(&.lane).should eq([0, 1, 1])
  end

  it "rejects a parent before its child" do
    expect_raises(ArgumentError, "precedes its child") do
      RepoGraph::Layout.new(GraphHelper.commits("A,B A"))
    end
  end

  SCENARIOS.each do |name, text|
    it "connects every commit with exactly its parents: #{name}" do
      check_edges(GraphHelper.commits(text))
    end
  end

  it "connects every commit with exactly its parents: random histories" do
    random = Random.new(7)
    400.times do
      size = random.rand(2..40)
      commits = Array.new(size) do |index|
        parents = Array.new(random.rand(0..4)) do
          index + 1 + random.rand(random.rand(1..12))
        end
        GraphHelper.commit("c#{index}", parents.map { |parent| "c#{parent}" })
      end
      check_edges(commits)
    end
  end
end
