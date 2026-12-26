# frozen_string_literal: true

# Orchestrator: runs benchmark/version_throughput/bench.rb for each route
# shape against each Grape version listed below in a clean subprocess (one
# bundle per version under tmp/), parses the RESULT lines, and writes Markdown
# tables to benchmark/version_throughput/RESULTS.md.
#
# A released gem's numbers don't move between runs, so every measurement is
# kept in tmp/bench-versions/results.json, per Ruby. A run benches master —
# the working tree — plus any version with no numbers yet for the running
# Ruby, and carries every other row over from that file.
#
# Each route shape is benched once per JIT mode the running Ruby supports: the
# plain interpreter, `--yjit` and `--zjit`. Each pass reports throughput plus
# two deltas — against the previous benched version and against the first one
# — so every table reads as improvement over time, and each JIT pass also
# reports its speedup over the interpreter on the same version.
#
# Usage:
#   ruby benchmark/version_throughput/run.rb
#
# To bench exactly these versions again, released ones included:
#   GRAPE_VERSIONS="3.3.9,4.3.1,master" ruby benchmark/version_throughput/run.rb
#
# To bench selected route shapes:
#   GRAPE_SCENARIOS="static,parameterized" ruby benchmark/version_throughput/run.rb
#
# Either way the report covers every version and route shape with numbers,
# benched on this run or an earlier one.
#
# To run a JIT-enabled Ruby that isn't the project default:
#   RBENV_VERSION=4.0.7 ruby benchmark/version_throughput/run.rb

require 'fileutils'
require 'json'
require 'open3'
require 'rbconfig'

ROOT = File.expand_path('../..', __dir__)
HERE = __dir__
TMP  = File.join(ROOT, 'tmp', 'bench-versions')
STORE_PATH = File.join(TMP, 'results.json')

DEFAULT_VERSIONS = %w[3.3.9 4.0.5 4.1.4 4.2.5 4.3.1 master].freeze
requested_versions = ENV.fetch('GRAPE_VERSIONS', '').split(',').map(&:strip).reject(&:empty?)
# Oldest to newest, master last: the delta columns compare each row against
# the one above it and against the first row.
versions = (DEFAULT_VERSIONS | requested_versions).sort_by do |version|
  version == 'master' ? [1] : [0, Gem::Version.new(version)]
end.freeze

# One pass per JIT mode, in report column order. +flag+ is what `ruby` is
# invoked with (none for the interpreter), +key+ is where the pass is recorded
# in +results+, and +jit+ is what bench.rb reports back once it is running, so
# a flag that was accepted but did nothing can be caught rather than published
# as a JIT column that merely repeats the interpreter's number.
JIT_MODES = [
  { key: :none, flag: nil, label: 'No JIT', jit: 'none' },
  { key: :yjit, flag: '--yjit', label: 'YJIT', jit: 'yjit' },
  { key: :zjit, flag: '--zjit', label: 'ZJIT', jit: 'zjit' }
].freeze

SCENARIO_DEFINITIONS = [
  {
    key: 'static',
    label: 'Static route',
    description: '`GET /api/v1/hello` against one literal, path-versioned route.'
  }.freeze,
  {
    key: 'parameterized',
    label: 'Parameterized route',
    description: '`GET /api/v1/hello/42` against a path-versioned `get \'/hello/:id\'` route.'
  }.freeze,
  {
    key: 'many_static',
    label: 'Many static routes',
    description: '`GET /api/v1/resource199`, the last of 200 literal, path-versioned routes.'
  }.freeze,
  {
    key: 'many_parameterized',
    label: 'Many parameterized routes',
    description: '`GET /api/v1/resource199/42`, the last of 200 path-versioned `get \'/resourceN/:id\'` routes.'
  }.freeze
].freeze

requested_scenarios = ENV.fetch('GRAPE_SCENARIOS', '').split(',').map(&:strip).reject(&:empty?)
scenario_keys = SCENARIO_DEFINITIONS.map { |scenario| scenario.fetch(:key) }
unknown_scenarios = requested_scenarios - scenario_keys
abort "unknown scenarios: #{unknown_scenarios.join(', ')}" unless unknown_scenarios.empty?

benched_scenarios = if requested_scenarios.empty?
                      SCENARIO_DEFINITIONS
                    else
                      SCENARIO_DEFINITIONS.select { |scenario| requested_scenarios.include?(scenario.fetch(:key)) }
                    end

def gemfile_for(version)
  if version == 'master'
    <<~G
      source 'https://rubygems.org'
      gemspec path: '#{ROOT}'
      gem 'benchmark-ips'
    G
  else
    <<~G
      source 'https://rubygems.org'
      gem 'grape', '#{version}'
      gem 'benchmark-ips'
      gem 'rack'
    G
  end
end

def prepare(version)
  dir = File.join(TMP, version)
  FileUtils.mkdir_p(dir)
  File.write(File.join(dir, 'Gemfile'), gemfile_for(version))
  dir
end

def run_bundle_install(dir)
  Open3.capture2e({ 'BUNDLE_GEMFILE' => File.join(dir, 'Gemfile') }, 'bundle', 'install', '--quiet', chdir: dir)
end

def run_bench(dir, flag, scenario)
  args = ['bundle', 'exec', 'ruby']
  args << flag if flag
  args << File.join(HERE, 'bench.rb')
  args << scenario.fetch(:key)
  Open3.capture2e({ 'BUNDLE_GEMFILE' => File.join(dir, 'Gemfile') }, *args)
end

def parse_result(stdout, scenario)
  line = stdout.lines.reverse.find { |l| l.start_with?('RESULT,') }
  return nil unless line

  _, scenario_key, ips, us, stddev, jit = line.strip.split(',')
  return nil unless scenario_key == scenario.fetch(:key)

  {
    ips: ips.to_f, us: us.to_f, stddev: stddev.to_f, jit: jit,
    deps: parse_pairs(stdout, 'DEPS,'), config: parse_pairs(stdout, 'CONFIG,')
  }
end

# A `<prefix><name>=<value>,...` line bench.rb printed, as { name => value }:
# the gems it ran against for DEPS, Grape.config for CONFIG.
def parse_pairs(stdout, prefix)
  line = stdout.lines.reverse.find { |l| l.start_with?(prefix) }
  return {} unless line

  line.strip.delete_prefix(prefix).split(',').to_h { |pair| pair.split('=', 2) }
end

# The interpreter is always available; a JIT is only usable if the flag both
# boots and leaves the JIT actually enabled. Checking `enabled?` rather than
# the constant matters: RubyVM::YJIT and RubyVM::ZJIT are defined on a build
# that supports them whether or not the flag was given.
def jit_available?(mode)
  return true unless mode[:flag]

  _, status = Open3.capture2e('ruby', mode[:flag], '-e', "exit(RubyVM.const_get(:#{mode[:jit].upcase}).enabled? ? 0 : 1)")
  status.success?
end

# Every pass that produced a number, as { scenario => { version => { mode =>
# pass } } } under the running Ruby's description: a row benched under
# another Ruby is no reference for this one's.
def load_store
  return {} unless File.exist?(STORE_PATH)

  JSON.parse(File.read(STORE_PATH))
end

modes = JIT_MODES.select { |mode| jit_available?(mode) }
jit_modes = modes.reject { |mode| mode[:key] == :none }
puts "JIT modes available in current Ruby: #{jit_modes.map { |mode| mode[:label] }.join(', ').then { |l| l.empty? ? 'none' : l }}"

ruby_desc = `ruby -e 'puts RUBY_DESCRIPTION'`.strip
store = load_store
results = SCENARIO_DEFINITIONS.to_h do |scenario|
  rows = store.dig(ruby_desc, scenario.fetch(:key)) || {}
  [scenario.fetch(:key), rows.transform_values { |passes| passes.to_h { |mode, pass| [mode.to_sym, pass.transform_keys(&:to_sym)] } }]
end

# GRAPE_VERSIONS names exactly what to bench. Without it, master is benched on
# every run and a released version only while it lacks a pass.
due = lambda do |version, scenario|
  next requested_versions.include?(version) unless requested_versions.empty?

  version == 'master' || modes.any? { |mode| !results.dig(scenario.fetch(:key), version, mode[:key], :ips) }
end

versions.each do |version|
  due_scenarios = benched_scenarios.select { |scenario| due.call(version, scenario) }
  next if due_scenarios.empty?

  print "[#{version}] preparing... "
  dir = prepare(version)
  install_out, install_status = run_bundle_install(dir)
  unless install_status.success?
    puts "FAILED (bundle install)\n#{install_out}"
    due_scenarios.each do |scenario|
      results.fetch(scenario.fetch(:key))[version] = { error: 'bundle install failed' }
    end
    next
  end

  puts 'done'
  due_scenarios.each do |scenario|
    scenario_results = results.fetch(scenario.fetch(:key))
    scenario_results[version] = {}
    print "[#{version}] #{scenario.fetch(:label)}: "

    modes.each do |mode|
      print "#{mode[:label]}... "
      bench_out, bench_status = run_bench(dir, mode[:flag], scenario)
      parsed = parse_result(bench_out, scenario) if bench_status.success?

      if parsed.nil?
        print 'FAILED  '
        scenario_results[version][mode[:key]] = { error: bench_status.success? ? 'no RESULT line' : 'bench failed', stdout: bench_out }
      elsif parsed[:jit] != mode[:jit]
        print "MISMATCH (ran under #{parsed[:jit]})  "
        scenario_results[version][mode[:key]] = { error: "expected #{mode[:jit]}, ran under #{parsed[:jit]}" }
      else
        scenario_results[version][mode[:key]] = parsed
        printf('%.0f i/s  ', parsed[:ips])
      end
    end
    puts
  end
end

# Keep the passes that produced a number. A failed one is dropped rather than
# stored, so the next run benches its version again.
stored = results.transform_values do |rows|
  rows.filter_map do |version, passes|
    kept = passes.select { |_mode, pass| pass.is_a?(Hash) && pass[:ips] }
    [version, kept] unless kept.empty?
  end.to_h
end
FileUtils.mkdir_p(TMP)
File.write(STORE_PATH, JSON.pretty_generate(store.merge(ruby_desc => stored)))

# Write Markdown report
host_desc = `uname -mrs 2>/dev/null`.strip
report_path = File.join(HERE, 'RESULTS.md')

format_ips = ->(n) { n.round.to_s.reverse.scan(/\d{1,3}/).join(',').reverse }
ips_cell    = ->(pass) { pass&.dig(:ips)    ? format_ips.call(pass[:ips]) : 'err' }
us_cell     = ->(pass) { pass&.dig(:us)     ? format('%.2f', pass[:us]) : '' }
stddev_cell = ->(pass) { pass&.dig(:stddev) ? format('±%.2f%%', pass[:stddev]) : '' }

percent = lambda do |current, reference|
  return '—' unless current && reference&.positive?

  format('%+.1f%%', (current - reference) / reference * 100.0)
end

File.open(report_path, 'w') do |f|
  row = ->(cells) { f.puts("| #{cells.join(' | ')} |") }

  f.puts "# Grape route throughput by version\n\n"
  f.puts "Generated: #{Time.now.strftime('%Y-%m-%d %H:%M:%S %Z')}  "
  f.puts "Ruby: #{ruby_desc}  "
  f.puts "Host: #{host_desc}  "
  f.puts "JIT modes benched: #{modes.map { |mode| mode[:label] }.join(', ')}\n\n"
  f.puts 'Single-threaded `Benchmark.ips`, 2s warmup + 5s measure. Each route shape has an independent table, ' \
         'so a static-route fast path cannot be mistaken for general request throughput. ' \
         'Released versions are benched once per Ruby and carried over; each run benches `master` again. ' \
         'Reproduce with `ruby benchmark/version_throughput/run.rb`.'

  SCENARIO_DEFINITIONS.each do |scenario|
    scenario_results = results.fetch(scenario.fetch(:key))
    table_versions = versions.select { |version| scenario_results.key?(version) }
    next if table_versions.empty?

    ips_of = ->(version, pass) { scenario_results.dig(version, pass, :ips) }
    previous_of = lambda do |version, pass|
      table_versions[0...table_versions.index(version)].reverse_each.find { |v| ips_of.call(v, pass) }
    end
    baseline_of = ->(pass) { table_versions.find { |v| ips_of.call(v, pass) } }
    deltas_of = lambda do |version, pass|
      current = ips_of.call(version, pass)
      previous = previous_of.call(version, pass)
      baseline = baseline_of.call(pass)
      [
        previous ? percent.call(current, ips_of.call(previous, pass)) : '—',
        baseline && baseline != version ? percent.call(current, ips_of.call(baseline, pass)) : '—'
      ]
    end
    first_version = modes.filter_map { |mode| baseline_of.call(mode[:key]) }.first || table_versions.first
    last_version = table_versions.reverse_each.find { |v| modes.any? { |mode| ips_of.call(v, mode[:key]) } }
    headers =
      if jit_modes.empty?
        ['Version', 'Throughput (i/s)', 'μs/req', '± stddev', 'vs prev', "vs #{first_version}"]
      else
        ['Version', 'No JIT (i/s)', 'μs/req', 'vs prev', "vs #{first_version}"] +
          jit_modes.flat_map do |mode|
            ["#{mode[:label]} (i/s)", 'μs/req', 'vs prev', "vs #{first_version}", "#{mode[:label]} speedup"]
          end
      end
    row_for = lambda do |version|
      route_results = scenario_results.fetch(version)
      return [version, "error: #{route_results[:error]}"] + Array.new(headers.size - 2, '') if route_results[:error]

      base = route_results[:none]
      head = [version, ips_cell.call(base), us_cell.call(base)]
      return head + [stddev_cell.call(base)] + deltas_of.call(version, :none) if jit_modes.empty?

      head + deltas_of.call(version, :none) +
        jit_modes.flat_map do |mode|
          pass = route_results[mode[:key]]
          [ips_cell.call(pass), us_cell.call(pass)] + deltas_of.call(version, mode[:key]) +
            [percent.call(pass&.dig(:ips), base&.dig(:ips))]
        end
    end
    overall = modes.filter_map do |mode|
      current = ips_of.call(last_version, mode[:key])
      reference = ips_of.call(first_version, mode[:key])
      next unless current && reference && last_version != first_version

      "**#{percent.call(current, reference)}** #{mode[:key] == :none ? 'without a JIT' : "with #{mode[:label]}"}"
    end

    f.puts "\n## #{scenario.fetch(:label)}\n\n#{scenario.fetch(:description)}\n\n"
    row.call(headers)
    row.call(['---'] + Array.new(headers.size - 1, '---:'))
    table_versions.each { |version| row.call(row_for.call(version)) }
    f.puts "\nOver time, #{first_version} → #{last_version}: #{overall.join(', ')}." unless overall.empty?
  end

  # Every value a pass recorded under +field+, per Grape version, as
  # { version => { name => [value, ...] } }: one value, unless the version's
  # passes were benched on different runs that recorded different ones.
  recorded_of = lambda do |field|
    versions.to_h do |version|
      # A version that failed to install is stored as { error: '...' }, whose
      # value is no pass.
      passes = results.values.filter_map { |rows| rows[version] }.flat_map(&:values).grep(Hash)
      seen = {}
      passes.each { |pass| pass[field]&.each { |name, value| (seen[name] ||= []) << value } }
      [version, seen.transform_values { |values| values.uniq.sort }]
    end
  end

  # One row per name, one column per version that recorded any. A cell in
  # bold differs from master's; a name a version lacks shows a dash.
  recorded_table = lambda do |heading, recorded, names, &cell_of|
    columns = versions.reject { |version| recorded[version].empty? }
    reference = recorded.fetch('master', {})
    row.call([heading] + columns)
    row.call(Array.new(columns.size + 1, '---'))
    names.each do |name|
      cells = columns.map do |version|
        seen = recorded[version][name]
        next '—' unless seen

        cell = cell_of.call(seen)
        reference.key?(name) && reference[name] != seen ? "**#{cell}**" : cell
      end
      row.call([name] + cells)
    end
  end

  config_of = recorded_of.call(:config)
  unless config_of.values.all?(&:empty?)
    f.puts "\n## Configuration\n\n"
    f.puts '`Grape.config` as `bench.rb` read it on every pass, after `app.rb` turned `lint` and `instrumentation` off. ' \
           'A version benched before the configuration was recorded shows none.'
    f.puts
    # In the order master declares them, then any setting master no longer has.
    settings = versions.reverse.flat_map { |version| config_of[version].keys }.uniq
    recorded_table.call('Setting', config_of, settings) { |values| values.map { |value| "`#{value}`" }.join(' / ') }
    f.puts
    f.puts '**Notifications.** Nothing in the benchmark subscribes to Grape\'s notifications. ' \
           'A version with the `instrumentation` setting, from 4.2.0, runs with it off and publishes none. ' \
           'A version without it, every release before 4.2.0, still asks ActiveSupport whether anyone listens ' \
           'before each one, and that question is part of its row\'s time.'
  end

  deps_of = recorded_of.call(:deps)
  unless deps_of.values.all?(&:empty?)
    f.puts "\n## Dependencies\n\n"
    f.puts 'The gems each version ran against, recorded by `bench.rb` on every pass. ' \
           'A version in bold differs from `master`\'s; a newer json or rack moves throughput too, ' \
           'so check this table before reading a delta as Grape\'s. A version benched before gems were recorded shows none.'
    f.puts
    gems = versions.flat_map { |version| deps_of[version].keys }.uniq.sort
    recorded_table.call('Gem', deps_of, gems) { |gem_versions| gem_versions.sort_by { |v| Gem::Version.new(v) }.join(' / ') }
  end

  f.puts "\n## Notes"
  f.puts '- All versions exercise the same route-shape APIs, kept stable in `app.rb`.'
  f.puts '- `vs prev` compares throughput against the previous benched version and `vs <first>` against the oldest one ' \
         'in the same table; read those columns for improvement over time.'
  f.puts '- Compare a route shape across versions, not i/s across route shapes: a change that speeds up one shape, ' \
         'such as a lookup for literal paths, need not move the others.'
  f.puts '- Results are noisy at this scale (±5-8%); rerun if a number looks off.'
  unless jit_modes.empty?
    f.puts '- `<JIT> speedup` is that JIT\'s throughput against the No JIT pass on the same row.'
    f.puts "- JIT passes use #{jit_modes.map { |mode| "`ruby #{mode[:flag]}`" }.join(' and ')}; " \
           'every pass shares the same Ruby binary. Only one JIT can be enabled at a time, so each gets its own pass.'
  end
end

puts "\nWritten: #{report_path}"
