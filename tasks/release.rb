# frozen_string_literal: true

require 'ruby-gem-release/workflow/ruby_gem'
require 'ruby-gem-release/changelog'
require 'ruby-gem-release/markdown/section'

module GrapeRelease
  # The branches that release patches for an older minor version; see RELEASING.md.
  STABLE_BRANCHES = %w[3-3-stable 4-0-stable 4-1-stable 4-2-stable 4-3-stable].freeze

  # Grape starts the next minor version after every release from master, patch releases
  # included, and the next patch version after a release from a stable branch.
  # It drops an empty Features or Fixes section from a release.
  def self.workflow(provider: RubyGemRelease::ExecutionProvider.current, **)
    workflow = RubyGemRelease::Workflow::RubyGem.new(
      version: RubyGemRelease::Version::RubyConstant.new(path: 'lib/grape/version.rb', constant: 'VERSION'),
      changelog: RubyGemRelease::Changelog::Intridea.new(placeholder: '* Your contribution here.', date_format: '%Y-%m-%d', sections: %w[Features Fixes]),
      branches: ['master', *STABLE_BRANCHES],
      next_version: stable_branch?(provider) ? :patch : :minor,
      provider:,
      **
    )
    update_readme(workflow)
    workflow
  end

  def self.stable_branch?(provider)
    STABLE_BRANCHES.any? { |branch| provider.ref == "refs/heads/#{branch}" }
  rescue KeyError
    # (No ref outside a release, such as when rake loads these tasks locally.)
    false
  end

  def self.update_readme(workflow)
    readme = RubyGemRelease::Markdown::Section.new(path: 'README.md', heading: '## Stable Release')
    workflow.after(:prepare_release) do |ctx|
      readme.replace!("You're reading the documentation for the stable release of Grape, #{ctx.release.version}.")
    end
    workflow.after(:prepare_next) do |ctx|
      readme.replace!(
        "You're reading the documentation for the next release of Grape, which should be #{ctx.release.next_version}.\n" \
        "The current stable release is [#{ctx.release.version}](https://github.com/ruby-grape/grape/blob/v#{ctx.release.version}/README.md)."
      )
    end
  end
end
