# repo-graph

Draws the commit graph of any git repository in the terminal: a local one, or one on GitHub, GitLab, Tangled or any other host git can read. Remote repositories need no clone. The look follows [gitgraph.nvim](https://github.com/isakbm/gitgraph.nvim).

```
○    5d018c2e    1h  shpeckman [main]
├─╮  feat: add Crystal SDK for Tangled
│ ●  df471db1    1h  shpeckman
│ │  fix nsid clash, add oauth scope, cover all api
│ ●  c6d54e35    3h  shpeckman
├─╯  vendor lexicons
●    b1630e6c    3h  shpeckman
     chore: initial commit of tangled-sdk-cr
```

`●` is a commit and `○` a merge. A line that crosses another without joining it leaves that line whole: `├─│─╮`.

## Install

On x86_64 Linux, this installs the latest release to `~/.local/bin/repo-graph`:

```sh
curl -fsSL https://github.com/shpeckman/repo-graph/releases/latest/download/install.sh | sh
```

To update, run it with `--force`, which replaces the installed version:

```sh
curl -fsSL https://github.com/shpeckman/repo-graph/releases/latest/download/install.sh | sh -s -- --force
```

It needs the `git` program at run time.

## Build

```sh
shards build --release
bin/repo-graph crystal-lang/crystal
```

It needs no other shards. Only Linux has been tested. `packager build` makes the release archives, with a program that runs on any distribution with glibc 2.17 or newer.

## Use

```sh
repo-graph                                       # the repository in the current directory
repo-graph rust-lang/rust                        # GitHub
repo-graph gitlab:gitlab-org/cli                 # GitLab
repo-graph tangled.org/core                      # Tangled
repo-graph https://git.example.org/some/repo     # any other host
repo-graph --ref master --ref v1.0 OWNER/NAME    # only these branches, tags or commits
repo-graph --all --limit 500 OWNER/NAME          # every branch, more commits
repo-graph --color always OWNER/NAME | less -R   # page it
```

The repository is one of:

| Form                            | Meaning                                                           |
|---------------------------------|-------------------------------------------------------------------|
| nothing, `./DIR`, `/DIR`, `DIR` | a local repository                                                |
| `OWNER/NAME`                    | on GitHub, or on Tangled if the owner is a domain name or DID     |
| `FORGE:OWNER/NAME`              | on `github`, `gitlab`, `tangled`, `codeberg` or `bitbucket`       |
| `HOST/PATH`                     | on any host, over https                                           |
| a URL, `git@HOST:PATH`          | anything git can read; links to pages of the hosts above work too |

`OWNER/NAME` never means a directory. Write `./OWNER/NAME` for that.

- `--ref NAME`: start at this branch, tag or commit ID; repeatable. `HEAD` is the default branch. Remote repositories need the full commit ID.
- `--branches N`: number of recent branches beside the default one (20).
- `--all`: start at every branch.
- `--limit N`: number of commits (200).
- `--ascii`: draw with ASCII characters.
- `--color WHEN`: `auto`, `always` or `never`. `auto` colors on a terminal, unless `NO_COLOR` is set.

A line that runs off the bottom leads to a commit beyond the limit.

Private repositories work if git can already read them, through ssh keys or a credential helper. repo-graph never asks for a password, but ssh itself may ask for a passphrase or about an unknown host.

## Use as a library

```crystal
require "repo-graph"

history = RepoGraph::History.read("gitlab:gitlab-org/cli", RepoGraph::Scope.new(limit: 50))
RepoGraph::Renderer.new(color: true).render(history, STDOUT)
```

`RepoGraph::Layout` turns commits into rows of cells without drawing them, for other kinds of output.

## Limits

- A remote repository is read through a temporary clone that holds only commits, no files. It is removed at the end.
- A shallow local repository is drawn as far as it goes.

## Test

```sh
crystal spec
REPO_GRAPH_LIVE=1 crystal spec    # also reads GitHub, GitLab and Tangled
```

## License

MIT. The layout specs use scenarios from gitgraph.nvim, under its own MIT notice in `spec/layout_spec.cr`.
