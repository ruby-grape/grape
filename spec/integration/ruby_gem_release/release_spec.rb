# frozen_string_literal: true

require 'ruby-gem-release/rspec'
require_relative '../../../tasks/release'

describe GrapeRelease do
  include RubyGemRelease::RSpec

  # The checked-in version, so these specs also run on a stable branch.
  let(:current) { File.read(File.expand_path('../../../lib/grape/version.rb', __dir__))[/VERSION = '(\d+\.\d+\.\d+)'/, 1] }
  let(:release) { current.sub(/\d+\z/, '9') }
  let(:next_minor) { current.sub(/(\d+)\.\d+\z/) { "#{Regexp.last_match(1).to_i + 1}.0" } }

  it 'updates the README and CHANGELOG in the release and next development commits' do
    with_grape_project do |project|
      project.release!(version: release)

      stable = "You're reading the documentation for the stable release of Grape, #{release}."
      development = "You're reading the documentation for the next release of Grape, which should be #{next_minor}.\n" \
                    "The current stable release is [#{release}](https://github.com/ruby-grape/grape/blob/v#{release}/README.md)."
      expect(project.remote_file("v#{release}", 'README.md')).to eq(readme_with_stable_release(stable))
      expect(project.remote_file('master', 'README.md')).to eq(readme_with_stable_release(development))

      released = released_changelog(project.environment.fetch('RELEASE_DATE'))
      expect(project.environment.fetch('RELEASE_DATE')).to match(/\A\d{4}-\d{2}-\d{2}\z/)
      expect(project.remote_file("v#{release}", 'CHANGELOG.md')).to eq(released.strip)
      expect(project.remote_file('master', 'CHANGELOG.md')).to eq("### #{next_minor} (Next)\n\n#### Features\n\n* Your contribution here.\n\n#### Fixes\n\n* Your contribution here.\n\n#{released}".strip)
      expect(project.remote_file("v#{release}", 'lib/grape/version.rb')).to include("VERSION = '#{release}'")
      expect(project.remote_file('master', 'lib/grape/version.rb')).to include("VERSION = '#{next_minor}'")
      expect(project.git('status', '--porcelain')).to eq('')
    end
  end

  # The checked-in README, with +text+ as its Stable Release section.
  def readme_with_stable_release(text)
    File.read(File.expand_path('../../../README.md', __dir__)).sub(/^## Stable Release\n.*?(?=^## |\z)/m, "## Stable Release\n\n#{text}\n\n").strip
  end

  # The checked-in CHANGELOG as released on +date+. A release drops the
  # placeholders, and a section left without notes.
  def released_changelog(date)
    File.read(File.expand_path('../../../CHANGELOG.md', __dir__))
        .sub("### #{current} (Next)", "### #{release} (#{date})")
        .gsub("* Your contribution here.\n", '').gsub(/^#### \w+\n\n(?=\n)\n/, '')
  end

  def with_grape_project
    with_release_project do |project|
      project.copy_files(path: File.expand_path('../../..', __dir__), files: %w[tasks/release.rb grape.gemspec lib/grape/version.rb README.md CHANGELOG.md])
      project.configure_workflow(require: 'tasks/release', builder: 'GrapeRelease.workflow')
      project.commit!
      yield project
    end
  end

  def release_project(branch)
    with_grape_project do |project|
      project.git('switch', '--quiet', '-c', branch)
      project.git('push', '--quiet', '-u', 'origin', branch)
      project.environment['SOURCE_REF'] = "refs/heads/#{branch}"
      yield project
    end
  end

  { '3-3-stable' => %w[3.3.8 3.3.9], '4-0-stable' => %w[4.0.4 4.0.5], '4-1-stable' => %w[4.1.3 4.1.4] }.each do |branch, (version, next_version)|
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
