require "./spec_helper"

def rendered(commits, labels = {} of String => Array(RepoGraph::Label), **options) : Array(String)
  history = RepoGraph::History.new(commits, labels)
  renderer = RepoGraph::Renderer.new(**options, now: GraphHelper::TIME + 3.hours)
  String.build { |io| renderer.render(history, io) }.lines
end

describe RepoGraph::Renderer do
  it "writes commit and subject rows beside the graph" do
    labels = {"D" => [RepoGraph::Label.new("main", :default), RepoGraph::Label.new("v1", :tag)]}
    rendered(GraphHelper.commits("D BC,C A,B A,A"), labels).should eq([
      "○    D    3h  Ann [main] [v1]",
      "├─╮  change D",
      "│ ●  C    4h  Ann",
      "│ │  change C",
      "● │  B    5h  Ann",
      "├─╯  change B",
      "●    A    6h  Ann",
      "     change A",
    ])
  end

  it "draws with ASCII" do
    rendered(GraphHelper.commits("D BC,C A,B A,A"), glyphs: RepoGraph::Renderer::ASCII)
      .map(&.[0, 3]).should eq(["o  ", "+-.", "| *", "| |", "* |", "+-'", "*  ", "   "])
  end

  it "drops control and direction characters of remote text" do
    commit = GraphHelper.commit("A", [] of String, message: "a\e[31mb\u{202E}c\u0007", author: "x\e]0;t\u{200B}y")
    lines = rendered([commit])
    lines[0].should end_with("x]0;ty")
    lines[1].should end_with("a[31mbc")
  end

  it "cuts lines to the width" do
    commit = GraphHelper.commit("A", [] of String, message: "日本語" * 20)
    lines = rendered([commit], width: 20)
    lines.each { |line| RepoGraph::Text.width(line).should be <= 20 }
    lines[1].should end_with("…")
  end

  it "colors only when asked to" do
    commits = GraphHelper.commits("B A,A")
    rendered(commits).join.should_not contain('\e')
    colored = rendered(commits, color: true)
    colored.join.gsub(/\e\[[0-9;]*m/, "").should eq(rendered(commits).join)
    colored.first.should contain("\e[36m●")
  end
end
