# frozen_string_literal: true

# Only gemfiles/release/Gemfile has the gem, and a plain `rspec` loads this file too.
return unless Gem.loaded_specs.key?('ruby-gem-release')

require 'ruby-gem-release/rspec'
require_relative '../../../tasks/release'

# CI runs this on the Ruby that releases, which records some of lib's branches at
# other positions than the Ruby whose results the coverage job combines this with.
SimpleCov.skip '/lib/'

describe GrapeRelease do
  include RubyGemRelease::RSpec

  # The checked-in version, so these specs also run on a stable branch.
  let(:current) { File.read(File.expand_path('../../../lib/grape/version.rb', __dir__))[/VERSION = '(\d+\.\d+\.\d+)'/, 1] }
  let(:release) { current.sub(/\d+\z/, '9') }
  let(:next_minor) { current.sub(/(\d+)\.\d+\z/) { "#{Regexp.last_match(1).to_i + 1}.0" } }

  it 'updates the README and CHANGELOG in the release and next development commits' do
    with_release_project do |project|
      configure_grape(project)
      project.commit!

      project.release!(version: release)

      readme = File.read(File.expand_path('../../../README.md', __dir__))
      section = /^## Stable Release\n.*?(?=^## |\z)/m
      stable = "You're reading the documentation for the stable release of Grape, #{release}."
      development = "You're reading the documentation for the next release of Grape, which should be #{next_minor}.\n" \
                    "The current stable release is [#{release}](https://github.com/ruby-grape/grape/blob/v#{release}/README.md)."
      expect(project.remote_file("v#{release}", 'README.md')).to eq(readme.sub(section, "## Stable Release\n\n#{stable}\n\n").strip)
      expect(project.remote_file('master', 'README.md')).to eq(readme.sub(section, "## Stable Release\n\n#{development}\n\n").strip)

      changelog = File.read(File.expand_path('../../../CHANGELOG.md', __dir__))
      # A release drops the placeholders, and a section left without notes.
      released = changelog.sub("### #{current} (Next)", "### #{release} (#{project.environment.fetch('RELEASE_DATE')})")
                          .gsub("* Your contribution here.\n", '').gsub(/^#### \w+\n\n(?=\n)\n/, '')
      development = "### #{next_minor} (Next)\n\n#### Features\n\n* Your contribution here.\n\n#### Fixes\n\n* Your contribution here.\n\n#{released}"
      expect(project.environment.fetch('RELEASE_DATE')).to match(/\A\d{4}-\d{2}-\d{2}\z/)
      expect(project.remote_file("v#{release}", 'CHANGELOG.md')).to eq(released.strip)
      expect(project.remote_file('master', 'CHANGELOG.md')).to eq(development.strip)
      expect(project.remote_file("v#{release}", 'lib/grape/version.rb')).to include("VERSION = '#{release}'")
      expect(project.remote_file('master', 'lib/grape/version.rb')).to include("VERSION = '#{next_minor}'")
      expect(project.git('status', '--porcelain')).to eq('')
    end
  end

  # The spec above releases Grape's own CHANGELOG, which leaves nothing to drop
  # once both sections have notes. This one has none in Fixes.
  it 'drops a section left without notes from the release' do
    with_release_project do |project|
      configure_grape(project, files: %w[README.md])
      project.write('CHANGELOG.md', <<~MARKDOWN)
        ### #{current} (Next)

        #### Features

        * [#2](https://github.com/ruby-grape/grape/pull/2): Add a feature - [@contributor](https://github.com/contributor).
        * Your contribution here.

        #### Fixes

        * Your contribution here.

        ### 1.0.0 (2010-01-01)

        #### Fixes

        * [#1](https://github.com/ruby-grape/grape/pull/1): Fix a bug - [@contributor](https://github.com/contributor).
      MARKDOWN
      project.commit!

      project.release!(version: release)

      expect(project.remote_file("v#{release}", 'CHANGELOG.md')).to eq(<<~MARKDOWN.strip)
        ### #{release} (#{project.environment.fetch('RELEASE_DATE')})

        #### Features

        * [#2](https://github.com/ruby-grape/grape/pull/2): Add a feature - [@contributor](https://github.com/contributor).

        ### 1.0.0 (2010-01-01)

        #### Fixes

        * [#1](https://github.com/ruby-grape/grape/pull/1): Fix a bug - [@contributor](https://github.com/contributor).
      MARKDOWN
    end
  end

  # As when rake loads the Rakefile under gemfiles/release/Gemfile outside the
  # Release workflow, which sets the ref the workflow reads.
  it 'installs its tasks where no release runs' do
    rake = Rake.application
    Rake.application = Rake::Application.new

    described_class.workflow(provider: RubyGemRelease::ExecutionProvider.new(environment: {})).install_tasks

    expect(Rake::Task.tasks.map(&:name)).to include('release:prepare', 'release:publish')
  ensure
    Rake.application = rake
  end

  # Copies Grape's files a release reads and changes into the project. Its
  # tasks/release.rb loads Grape's through release_coverage.rb, so what the
  # release's rake processes run of it counts towards coverage.
  def configure_grape(project, files: %w[README.md CHANGELOG.md])
    project.copy_files(path: File.expand_path('../../..', __dir__), files: ['grape.gemspec', 'lib/grape/version.rb', *files])
    project.write('tasks/release.rb', "require #{File.expand_path('release_coverage', __dir__).dump}\n")
    project.configure_workflow(require: 'tasks/release', builder: 'GrapeRelease.workflow')
    project.environment.merge!('RELEASE_SPEC_COMMAND_NAME' => SimpleCov.command_name, 'SIMPLECOV_RUN_ID' => SimpleCov.run_id)
  end

  def release_project(branch)
    with_release_project do |project|
      configure_grape(project)
      project.commit!
      project.git('switch', '--quiet', '-c', branch)
      project.git('push', '--quiet', '-u', 'origin', branch)
      project.environment['SOURCE_REF'] = "refs/heads/#{branch}"
      yield project
    end
  end

  {
    '3-3-stable' => %w[3.3.10 3.3.11],
    '4-0-stable' => %w[4.0.6 4.0.7],
    '4-1-stable' => %w[4.1.5 4.1.6],
    '4-2-stable' => %w[4.2.6 4.2.7],
    '4-3-stable' => %w[4.3.2 4.3.3]
  }.each do |branch, (version, next_version)|
    it "releases #{version} from #{branch} and starts #{next_version} there, leaving master alone" do
      release_project(branch) do |project|
        master = project.git('--git-dir', project.remote, 'rev-parse', 'master')

        project.release!(version:)

        expect(project.remote_file("v#{version}", 'lib/grape/version.rb')).to include("VERSION = '#{version}'")
        expect(project.remote_file("v#{version}", 'CHANGELOG.md')).to start_with("### #{version} (#{project.environment.fetch('RELEASE_DATE')})")
        expect(project.remote_file("v#{version}", 'README.md')).to include("the stable release of Grape, #{version}.")
        expect(project.remote_file(branch, 'lib/grape/version.rb')).to include("VERSION = '#{next_version}'")
        expect(project.remote_file(branch, 'CHANGELOG.md')).to start_with("### #{next_version} (Next)\n\n#### Features\n\n* Your contribution here.\n\n#### Fixes\n\n* Your contribution here.\n\n### #{version} (")
        expect(project.remote_file(branch, 'README.md')).to include("the next release of Grape, which should be #{next_version}.")
        expect(project.git('--git-dir', project.remote, 'merge-base', '--is-ancestor', "v#{version}", branch)).to eq('')
        expect(project.git('--git-dir', project.remote, 'rev-parse', 'master')).to eq(master)
        expect(project.git('status', '--porcelain')).to eq('')
      end
    end
  end

  it 'refuses to release from a branch that is not listed, before changing anything' do
    release_project('topic') do |project|
      refs = project.git('--git-dir', project.remote, 'show-ref')
      expect { project.release!(version: release) }.to raise_error(/Releases must run from an explicitly allowed branch/)
      expect(project.git('--git-dir', project.remote, 'show-ref')).to eq(refs)
      expect(project.git('status', '--porcelain')).to eq('')
    end
  end
end
