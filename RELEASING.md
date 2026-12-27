Releasing Grape
===============

There are no particular rules about when to release Grape. Release bug fixes frequently, features not so frequently and breaking API changes rarely.

### One-Time Setup

Releases use [ruby-gem-release](https://github.com/dblock/ruby-gem-release) and RubyGems Trusted Publishing without a stored RubyGems API key. The release tooling lives in its own bundle, [gemfiles/release/Gemfile](gemfiles/release/Gemfile), which evaluates the main `Gemfile` and adds `ruby-gem-release` and `commonmarker`, so neither is installed for contributors or other CI jobs. The gem is pinned there and the reusable workflow is pinned by commit SHA in [release.yml](.github/workflows/release.yml). Both must be on the same version, so Dependabot moves both pins in one pull request. The trusted publisher names the workflow repository but not a ref, so verify that a pinned SHA is the commit of the matching `vVERSION` tag.

Create a GitHub environment named `release` in **Settings > Environments**. Configure required release-maintainer reviewers, prevent self-review where appropriate, and restrict deployments to `master` and the [stable branches](#release-a-patch-for-an-older-version). Creating an unprotected environment alone does not restrict publication: repository writers can dispatch the workflow, and required reviewers gate publication. The release job installs the release bundle, which includes the development and test bundle, without a lockfile and runs RuboCop and the full suite while holding `id-token: write` and `contents: write`, so any gem in that bundle could request a publishing token. Approval controls when the job runs, not what runs in it; review dependency changes on `master` before approving.

In the [grape trusted publishers settings](https://rubygems.org/gems/grape/trusted_publishers), configure these values:

| Field | Value |
| --- | --- |
| Repository owner | `ruby-grape` |
| Repository name | `grape` |
| Workflow filename | `release.yml` |
| Environment | `release` |
| Workflow repository owner | `dblock` |
| Workflow repository name | `ruby-gem-release` |

The workflow repository identifies the reusable workflow, not Grape's caller workflow. Ensure branch and tag rules permit `GITHUB_TOKEN` to push release commits to `master` and the stable branches, and to create `vVERSION` tags. If rules require PRs or checks that the release token cannot bypass, a repository administrator must establish an approved release policy before dispatching; the workflow does not change repository protections.

### Release

Run tests and check that all tests succeed locally:

```sh
bundle install
bundle exec rake
bundle exec rake build
BUNDLE_GEMFILE=gemfiles/release/Gemfile bundle install
BUNDLE_GEMFILE=gemfiles/release/Gemfile bundle exec rspec spec/integration/ruby_gem_release
```

The release specs run only in the release bundle, as their own CI job. They use `ruby-gem-release/rspec` to exercise the production workflow and README hooks in a disposable Git repository, replacing registry and hosted publication with the library's local adapters. They do not publish to RubyGems or GitHub.

Double-check that the [last build succeeded](https://github.com/ruby-grape/grape/actions) for all supported platforms. Point a Grape-based project at Grape HEAD and run its API tests to catch regressions:

```ruby
gem 'grape', github: 'ruby-grape/grape'
```

Review the next section of [CHANGELOG.md](CHANGELOG.md) and the version in [lib/grape/version.rb](lib/grape/version.rb). Keep one `* Your contribution here.` placeholder in each of Features and Fixes; ruby-gem-release preserves this two-section format. Actual release notes are required.

Dispatch **Release** from `master` in GitHub Actions, or run:

```sh
gh workflow run release.yml --repo ruby-grape/grape --ref master
```

To select a different release version without a separate version-bump commit, pass `-f version=4.2.0`. Dispatching authorizes publication once the `release` environment's approval requirements are satisfied; do not dispatch from PR CI. To check the `release` environment, trusted publisher, and push permissions without editing, pushing, or publishing anything, pass `-f dry-run=true`; required reviewers still approve the dry run.

The workflow validates release preconditions, dates the changelog and removes both contribution placeholders, updates the README to describe the stable release, and runs `bundle exec rake`. It builds and preserves the gem and recovery artifacts, publishes that exact gem to RubyGems, pushes the release commit and tag, and creates a GitHub Release. It then increments the minor version, as Grape does after every release, and pushes the next development iteration with both changelog sections and the README's stable-release link restored. No manual release edits are needed; `rake release` stops and points here instead of publishing.

### Release a Patch for an Older Version

Patches for an older minor version are released from a stable branch. [tasks/release.rb](tasks/release.rb) lists them in `STABLE_BRANCHES`: `3-3-stable` for 3.3.x, `4-0-stable` for 4.0.x, `4-1-stable` for 4.1.x, `4-2-stable` for 4.2.x and `4-3-stable` for 4.3.x. The workflow refuses any other branch.

A release from a stable branch works like one from `master`, with these differences:

* The release commit, the tag, and the next development iteration are pushed to the stable branch. `master` is not touched.
* The next version is the next patch, so 3.3.7 follows 3.3.6.
* The GitHub Release is not marked latest.

Create a stable branch once, from the last release tag of its line:

```sh
git switch -c 3-3-stable v3.3.5
git push upstream 3-3-stable
```

Then prepare it with a PR against the stable branch:

* Copy the release tooling from `master`: [.github/workflows/release.yml](.github/workflows/release.yml), [gemfiles/release/Gemfile](gemfiles/release/Gemfile), [tasks/release.rb](tasks/release.rb), [spec/integration/ruby_gem_release/release_spec.rb](spec/integration/ruby_gem_release/release_spec.rb), and the two release blocks in [Rakefile](Rakefile). The workflow runs the branch's own copy, so its `STABLE_BRANCHES` must list the branch.
* Run the release spec in the branch's `test.yml`, as `master` does.
* Start the next patch version: set [lib/grape/version.rb](lib/grape/version.rb) to `3.3.6`, add a `### 3.3.6 (Next)` section with the Features and Fixes placeholders to the top of [CHANGELOG.md](CHANGELOG.md), and change the README's Stable Release section to name the next release, as on `master`.

Allow the branch in the `release` environment's deployment branches, and make sure its branch rules let `GITHUB_TOKEN` push, as for `master`. The RubyGems trusted publisher needs no change.

Backport each fix with a PR against the stable branch, with its line in the Next section of that branch's changelog. Then dispatch **Release** from the stable branch:

```sh
gh workflow run release.yml --repo ruby-grape/grape --ref 3-3-stable
```

Pass `-f dry-run=true` first to check the environment and push permissions for that branch. After the release, copy its changelog section to `master` with a PR; the workflow does not do that.

To release patches for another line, add its branch to `STABLE_BRANCHES` on `master` and on the new branch.

### Recovery

Inspect the failed run and its `release-gem-*` artifact before retrying. It can contain the built gem, checksum manifest, and Git recovery bundle. RubyGems publication cannot be undone by resetting Git: if a version was uploaded, never publish different bytes under that version or move its tag. Follow the [ruby-gem-release recovery guide](https://github.com/dblock/ruby-gem-release/blob/master/RELEASING.md#verify-and-recover) to determine which steps completed and recover deliberately.

### Make an Announcement

Make an announcement on the [ruby-grape@googlegroups.com](mailto:ruby-grape@googlegroups.com) mailing list:

```text
Grape 4.2.0 has been released.

There were N contributors to this release, not counting documentation.

Please note the breaking API change in ...

[copy/paste CHANGELOG here]
```
