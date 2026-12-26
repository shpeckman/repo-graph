require "./spec_helper"

private def run(*args : String) : {Int32, String, String}
  output = IO::Memory.new
  errors = IO::Memory.new
  status = RepoGraph::CLI.run(args.to_a, output, errors)
  {status, output.to_s, errors.to_s}
end

private CHANGES = Array.new(3) { |index| Fixture::Change.new(index == 0 ? [] of Int32 : [index - 1], index * 60_i64) }

describe RepoGraph::CLI do
  it "prints help and version" do
    status, output, _ = run("--help")
    status.should eq(0)
    output.should contain("--limit")
    run("--version").should eq({0, "repo-graph #{RepoGraph::VERSION}\n", ""})
  end

  it "rejects wrong usage" do
    [%w[a/b c/d], %w[--nope], %w[--limit x], %w[--limit 0], %w[--color red], %w[github:a]].each do |args|
      output = IO::Memory.new
      errors = IO::Memory.new
      RepoGraph::CLI.run(args, output, errors).should eq(2)
      errors.to_s.should start_with("repo-graph: ")
      output.to_s.should be_empty
    end
  end

  it "draws a repository" do
    Fixture.open(CHANGES, {"main" => 2}) do |fixture|
      [fixture.path, fixture.url].each do |address|
        status, output, errors = run("--color", "never", address)
        {status, errors}.should eq({0, ""})
        output.should contain("main")
        output.should contain("change 2")
        output.should_not contain('\e')
        run("--color", "always", address)[1].should contain('\e')
        run("--ascii", address)[1].ascii_only?.should be_true
      end
    end
  end

  it "tells about failures" do
    Fixture.open([] of Fixture::Change, {} of String => Int32) do |fixture|
      status, output, errors = run(fixture.path)
      status.should eq(0)
      (output + errors).should contain("the repository has no commits")
      status, output, errors = run("--ref", "nope", fixture.path)
      {status, output}.should eq({1, ""})
      errors.should contain(%(there is no branch, tag or commit "nope"))
    end
  end
end
