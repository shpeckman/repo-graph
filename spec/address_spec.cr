require "./spec_helper"

describe RepoGraph::Address do
  {
    "shpeckman/repo-map"                                => "https://github.com/shpeckman/repo-map",
    "github:shpeckman/repo-map"                         => "https://github.com/shpeckman/repo-map",
    "github.com/shpeckman/repo-map"                     => "https://github.com/shpeckman/repo-map",
    "https://www.github.com/a/b/tree/main/src?x=1#L3"   => "https://github.com/a/b",
    "gitlab:gitlab-org/cli"                             => "https://gitlab.com/gitlab-org/cli",
    "gitlab:group/deep/er/name"                         => "https://gitlab.com/group/deep/er/name",
    "https://gitlab.com/group/deep/name/-/tree/main"    => "https://gitlab.com/group/deep/name",
    "https://git.example.org/group/name/-/commits/main" => "https://git.example.org/group/name",
    "tangled.org/core"                                  => "https://tangled.org/tangled.org/core",
    "tangled:tangled.org/core"                          => "https://tangled.org/tangled.org/core",
    "https://tangled.org/@tangled.org/core/tree/master" => "https://tangled.org/tangled.org/core",
    "did:plc:j5hmlfdrwkvtxm7cjmu7j2is"                  => "https://tangled.org/did:plc:j5hmlfdrwkvtxm7cjmu7j2is",
    "codeberg:forgejo/forgejo"                          => "https://codeberg.org/forgejo/forgejo",
    "git.sr.ht/~rjarry/aerc"                            => "https://git.sr.ht/~rjarry/aerc",
    "ssh://git@example.org:2222/a/b.git"                => "ssh://git@example.org:2222/a/b.git",
    "git@github.com:a/b.git"                            => "git@github.com:a/b.git",
  }.each do |text, location|
    it "reads #{text}" do
      address = RepoGraph::Address.parse(text)
      address.location.should eq(location)
      address.remote?.should be_true
    end
  end

  %w[. .. ./a/b ../a /srv/git/a.git name].each do |text|
    it "takes #{text} for a path" do
      address = RepoGraph::Address.parse(text)
      address.location.should eq(File.expand_path(text))
      address.remote?.should be_false
    end
  end

  ["", "github:a", "github.com/a", "a/b/c"].each do |text|
    it "refuses #{text.inspect}" do
      expect_raises(RepoGraph::InvalidInputError) { RepoGraph::Address.parse(text) }
    end
  end

  it "does not show passwords" do
    address = RepoGraph::Address.parse("https://ann:secret@example.org/a/b")
    address.location.should contain("secret")
    address.to_s.should_not contain("secret")
  end
end
