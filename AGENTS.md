# AI Agent Instructions

## Starting Work

Before creating a new branch, always sync and clean up:

```
git checkout master
git pull upstream master
git branch --merged master | grep -v '^\* \|^  master$' | xargs -r git branch -d
```

`upstream` is `ruby-grape/grape`, as CONTRIBUTING.md sets it up. In a direct clone of it, that remote is `origin`.

Check `git status` first. If the checkout holds changes that aren't yours, or a rebase in progress, leave its HEAD alone and work in a separate tree: `git worktree add --no-track -b <branch> <dir>/grape origin/master`. Copy in the ignored `Gemfile.lock` and `.ruby-version`. To read another ref, use `git show <ref>:<path>` rather than a checkout.

## After Making Code Changes

Always run before committing:

```
bundle exec rake
```

This runs RuboCop and the full RSpec suite. It leaves out `spec/integration/`, see [Multiple Gemfile Variants](#multiple-gemfile-variants). If RuboCop reports offenses, fix them with `bundle exec rubocop -a` then re-run.

For code you write, fix RuboCop offenses directly rather than adding them to `.rubocop_todo.yml`. If a fix is non-trivial, it is acceptable to run `bundle exec rubocop --auto-gen-config` to update the todo file instead. Don't raise a `Metrics` limit to fit a change: extract something cohesive.

RuboCop lints a file named on the command line even when `.rubocop.yml` excludes it, as it does `benchmark/`. Pass `--force-exclusion` to see what CI sees.

## Tests

- Tests live in `spec/grape/` and use RSpec.
- [fast_rspec](https://github.com/developerz-ai/fast_rspec) runs them, in place of the `rspec` and `simplecov` gems, on all cores. Set `FAST_RSPEC_WORKERS=1` to run them in one process. By default it runs a failed spec again alone and passes if that passes, which hides flaky specs, so CI and `rake` set `FAST_RSPEC_CONFIRM=0`. It needs a UTF-8 locale, such as `LANG=en_US.UTF-8`: without one, a run can exit 1 with no failures.
- Add tests for all new features and bug fixes in the appropriate `spec/grape/` subdirectory.
- Run a single spec file with `bundle exec rspec spec/path/to/file_spec.rb`.
- Run the full RSpec suite with `bundle exec rspec`.
- The test suite uses `rack-test` for HTTP-level specs. Include `Rack::Test::Methods` and define `app` in specs that need it.
- **Spec what a caller sees, not internals.** Don't pin an optimization with `instance_variable_get` or frozen-ivar assertions. Pick the cases it could get wrong and assert the answers, then check that each new spec fails without the change. Leave "the work was skipped" to a benchmark.
- **Read params with Symbols in specs**, as in `params[:id]` and `declared(params)[:bar]`. A Symbol finds the value under every params builder, while a String finds nothing under `build_with :hash`. Use String keys only in a spec about a builder, and there assert both: `params['a']` answers like `params[:a]` under `HashWithIndifferentAccess` and is `nil` under `:hash`.
- **Assert a response in one expectation** with `have_attributes`, as in `expect(last_response).to have_attributes(status: 400, body: include('foo is invalid'))`. For a JSON body, use `parse_json_body:` (from `spec/support/parse_json_body.rb`) instead of `JSON.parse(last_response.body)`, and compare it with what parsing returns, `parse_json_body: { 'id' => 1 }`, not with `body: { id: 1 }.to_json`. Give the status as a code, not a predicate like `be_bad_request`, and headers as `headers: include('Allow' => 'GET, HEAD')`. When the status is wrong, the failure still shows the body and headers that explain it, which a separate `expect(last_response.status)` or `be_bad_request` never reaches. Only a negated check or an absent header stays its own expectation.
- **I18n in specs.** Call `I18n.backend.translations(do_init: true)` before `store_translations` of a key `en.yml` also defines, or the lazy load overwrites it. Never call `I18n.backend.eager_load!` in a spec: every later `I18n.reload!` then reloads eagerly under whatever locales are set, which broke 21 CI jobs on #3059.
- **Notifications in specs.** The suite runs with `Grape.config.instrumentation` off. Tag a spec that subscribes to a Grape event with `:instrumentation`, or it receives nothing.
- **Keep 100% line and branch coverage.** CI's `coverage` job combines the test jobs' results, fails below 100% and annotates what never ran. Look for the branch, not only the line, and delete code that can't run rather than marking it `# simplecov:disable`. Don't go by Coveralls, which can show 100% when a branch never ran. A change can also uncover a branch it doesn't touch, when an existing spec stops reaching it.
- **Undo a mutation check from a copy.** To see a spec fail you break the code on purpose. `git checkout <file>` then drops your uncommitted work along with the mutation, so copy the file aside first, or commit.
- **A route needs no block.** Write `get :foo`, not `get(:foo) {}`, which `Lint/EmptyBlock` flags. `configure` does need its block: without one it returns the configuration.
- **Send a GET body with `Rack::MockRequest.env_for(path, method:, input:)`.** rack-test's `custom_request('GET', path, body)` puts the body in the query string.
- **Never `include Rack::Test::Methods` at the top level of a script.** It defines `get` and `post` on Object, where they win over Grape's DSL. Use `Rack::Test::Session.new(app)`.
- **Don't wait out a timeout.** An example that takes a round 0.5 s or 5 s is usually sleeping through one. The whole suite runs in a few seconds.

## Changelog

Update [CHANGELOG.md](CHANGELOG.md) for every user-facing change. Add a line under `#### Features` or `#### Fixes` in the current unreleased section at the top, in this format:

```
* [#PR](https://github.com/ruby-grape/grape/pull/PR): Description of change - [@username](https://github.com/username).
```

Docs-only and spec-only PRs get no entry. A new entry goes last in its section, just above the placeholder, which keeps the section in PR-number order.

Keep the entry to a single short line — one clause naming the change at a high level. Detail belongs in the PR description, not the changelog. Open the PR with no changelog entry first (or with a placeholder), then amend the commit with the real entry once the PR number is assigned. The "Your contribution here." line must remain last in each section.

## UPGRADING.md

Update [UPGRADING.md](UPGRADING.md) only when introducing a **contract break** — a change in documented behavior or public API that an upgrading user has to act on. Pure refactors, internal cleanups, performance work, and additive options do not need an UPGRADING entry. A deprecated or renamed public name does need one, showing the old form and the new, even while both work. Add a subsection under the current version heading (e.g. `### Upgrading to >= 3.2.0`), describing what changed and how to adapt. New entries go at the **top** of the version's section, unlike in the changelog.

## Code Style

- Ruby style is enforced via RuboCop (`.rubocop.yml`), with pinned gem versions in `Gemfile`.
- Run `bundle exec rubocop` to check and `bundle exec rubocop -a` to auto-fix.
- Frozen string literals are required in all files (`# frozen_string_literal: true`).
- Minimum Ruby version is 3.3.1.

Beyond what RuboCop enforces, prefer:

- **Guard clauses over trailing `if/else` (and over `if/elsif/elsif/else` ladders).** When a method ends in branching where one or more arms is a short special case, lift each special case to a `return … if …` / `return … unless …` so the main flow sits at top indentation. Reach for guards even when none of the branches are obviously "the special case" — three guards followed by a bare expression is usually clearer than a three-arm `if/elsif/else`.
- **Don't return from inside a `case/when`.** If a `when` branch should short-circuit the method, lift it to a guard clause above the `case`; the `when` arms then stay as plain expressions evaluating to a value.
- **Don't use `case/when` for class-identity dispatch.** `when SomeClass` matches with `===`, i.e. `value.is_a?(SomeClass)` — that's correct only when dispatching on an *instance*. When dispatching on a class *value* (e.g. `type` is the class itself), use `if type == X` or `[X, Y].include?(type)` instead.
- **No comments restating what the code does.** Reserve comments for *why* something non-obvious is happening (hidden constraint, surprising invariant, workaround) — well-named identifiers carry the *what*.
- **`blank?` / `present?` only on outside input.** Request data (params, headers, query values) and values a developer hands over (a body, `error!` headers or backtrace, `desc` options, translations, a class to register, whose `name` can be overridden) arrive loosely typed, and `blank?`'s leniency is the point there. A request String must be scrubbed first, though: `blank?`'s whitespace regexp raises on an invalid byte sequence. A value Grape built or has already normalized has a known type, so ask exactly what it can be: `empty?` for a collection that is never nil, `nil? || empty?` where nil is a real state, and truthiness for an object or nil. Prefer removing nil at the source (as `stacked` does with `EMPTY_STACK`) over guarding against it. This keeps every `blank?` a place to check for scrubbing.
- **`empty?`, not `== ''`.** Where a value can be of any type (coercers, validators, params), scope the check to Strings: `value.is_a?(String) && value.empty?`. A bare `empty?` raises on an Integer, and `respond_to?(:empty?)` would also turn `[]` and `{}` into nil.
- **Keep `unless x.empty?` on request paths.** `empty?` compiles to its own VM instruction on String, Array and Hash, while `any?` is a method call, and `any?` answers differently when every element is falsy (`[nil].any?` is false). Don't let a cop rewrite them.
- **Forward with `Forwardable`.** Use `extend Forwardable` and `def_delegator`, not hand-written one-line methods or ActiveSupport's `delegate`. The exception is a reader on the request path: a `def_delegator` method checks `defined?` on every call, so write it out with a comment saying why, as `Grape::Endpoint` does.
- **Declare settings with a class macro.** A family of same-bodied reader/writer pairs is declared with a private class macro (`inheritable_property :auth`), not an inline `define_method` loop. Inline loops stay for the DSL verb families already written that way.
- **Share state through an explicit `Data`.** When one object starts from another's state, hold that state in a `Data.define` naming exactly what is carried, and rebuild it with `with`. Don't copy instance variables through reflection with a deny-list, which silently carries any ivar added later.
- **Keep the smallest surface.** When replacing a class, keep only the methods something calls: grep for callers and run the suite without the rest. Anything a released version had gets an UPGRADING note when it goes.
- **Don't work around Rack's internals.** No `defined?(Rack::X)` load-time branches, `bind_call` bypasses of Rack methods, or Rack subclasses that memoize. When Rack is slow to answer, restructure Grape's own question: cheap env checks first, parse once and pass the result down, compare against Rack's public constants.
- **Worked examples in comments go on class docs and public methods**, not on private helpers.
- **Write the local out rather than using `tap`** in new code and specs.
- **Make constants and internals shareable without naming Ractor.** Freeze them all the way down (`[JSON].freeze`, not only the Hash around it) and use a module with `self.call` or a frozen `Data` object where a lambda would go: a frozen proc still isn't shareable.
- **Don't add compatibility surface nothing calls.** Ask in the PR instead.
- **YARD `@!method` directives.** Indent the docstring under the directive, and qualify every `(see …)` in full, as in `(see Grape::DSL::Parameters#requires)`. A bare `(see #requires)` resolves to nothing, without a warning.

## Pitfalls

- `Grape::RACK_ERRORS` is an Array of exception classes, for `rescue *Grape::RACK_ERRORS`. The `'rack.errors'` env key is `Rack::RACK_ERRORS`. Inside `Grape::`, an unqualified `RACK_ERRORS` resolves to the Array.
- On Rack 3, `Rack::CONTENT_LENGTH` is the response header name, `content-length`. The request's env key is the literal `'CONTENT_LENGTH'`.
- `Rack::Headers.new(hash)` returns an empty Hash whose *default value* is `hash`. Copy with `Rack::Headers.new.merge!(hash)`, which allocates once (`merge` allocates twice).
- Both mustermann requires in `lib/grape.rb` are needed: `mustermann/ast/pattern` alone raises `NameError` on `URI`. The suite stays green without the first one only because dry-types happens to load `uri` earlier.
- On a request path, never read an exception's `backtrace` eagerly, and never rescue just to re-raise. At request depth either one costs about 25 µs, against 1–3 µs for a plain `raise` and `rescue`. Pass `original_exception:` along, and match in the `rescue` clause with a module that defines `self.===`.
- In `lib/`, read a setting with `Grape.config[:name]`, never `Grape.config.name`. dry-configurable answers the reader from `method_missing`, which allocates three objects a read. Duel fails a benchmark whose allocation count rises even when its timing doesn't, so one reader call per endpoint failed every compile benchmark on #3151.
- `deep_dup` turns an uploaded Tempfile into a File, which the `File` type then rejects. Copy params and defaults with `Grape::Util::DeepCopyContainers`.
- Some setting readers, such as `content_types`, merge the enclosing scopes into a new Hash on every read. Read them once and pass the result down.
- A trailing Hash without braces is passed as keywords. Adding a keyword parameter to a method called that way silently breaks its callers.
- `rescue_from` picks the first class registered that matches, not the most specific, so a broad handler above a narrow one hides it (Grape warns). `rescue_from :all` also catches validation errors, which then answer the handler's status rather than 400; `rescue_from :grape_exceptions` keeps them.
- Wrap a response in one `Rack::Lint` only. Two of them break a middleware that calls `to_ary` on the body, as `Rack::ETag` does.
- In `test.yml`, `ruby_gem_release` must stay last in `--exclude-pattern={…}`. The shell expands the braces into several options and RSpec keeps only the last. That spec requires a gem the other jobs don't have; the other directories skip themselves.

## Architecture

- **Setup is recorded and replayed.** `Grape::API` records its DSL calls and replays them on every instance it is mounted as. A method that Grape itself calls on an API class, and that declares nothing, belongs in `Grape::API::NON_OVERRIDABLE`, or it is recorded as a setup step. One that only reads a setting belongs in `SETTING_READERS`.
- **Settings are positional, registrations are not.** `version`, `format`, `prefix` and the rest of `InheritableSetting::SETTING_KEYS` apply to what is declared below them. `use`, auth, callbacks, `rescue_from` and `helpers` reach their whole scope, routes above them included, so that auth fails closed. An endpoint reads the first from its point-in-time copy and the second from `@scope_setting`.
- **A scope can override an inherited setting with `nil`.** Resolve by whether the key is present, never with `||`.
- **Validators are built and frozen at definition time**, and shared by every request. `Endpoint#run_validators` is where a request runs them.
- **DSL keys and pipeline keys.** In `requires` and `optional`, a key only the DSL consumes (`as`) can be a keyword argument. One the validations read (`type`, `values`, `default`, `message`) must stay in the options Hash. Read either after `with_group_options`, or the options of an enclosing `with` are missed.
- **Names can be nil at compile time.** A remountable API that reads `configuration` for its param names or types compiles unmounted too, so compile-time code must not raise on nil.
- **Endpoints share their namespace with user code.** Route blocks, filters and helpers run on the endpoint, so its instance variables start with `@_`, and a new private method needs a specific name that no user helper would take.
- **An endpoint is copied for each request**, and the copy just fits an 80-byte slot. One more instance variable doubles it: fold new state into `@_state` or an existing variable.
- **Response header names are written in lowercase**, as Rack 3 requires.
- **grape-swagger reads internals**: `endpoint.inheritable_setting`, `Route#options` and the route readers. Run its integration spec when one of them changes.

## Deprecations

- Warn with `Grape.deprecator`, whose horizon is 5.0, and add an UPGRADING note. A removal waits for a major version.
- When a removal would make an option silently do nothing, raise `ArgumentError` instead. Dropping the positional options Hash or `presence:` would turn off a param's coercion or validation without a word.
- A positional Hash that has been broken since before 4.0 raises, as in `version 'v1', { using: :header }`. It doesn't get a deprecation.

## Performance

Benchmarks live in `benchmark/`. Read [benchmark/README.md](benchmark/README.md) before measuring a change: several traps there make an A/B look like a regression, or make a benchmark measure nothing.

- **Duel** compares each PR with its base and fails it for being slower, or for a single extra allocation. Run it locally with `RUBY_YJIT_ENABLE=1 BUNDLE_GEMFILE=gemfiles/duel.gemfile bundle exec duel --base origin/master --force`, and narrow it with `--filter 'params:|declared:'`. `duel clean` removes the worktree it leaves behind. Maintainers accept a deliberate regression with the `duel: accept` label, which reruns the job by itself.
- **Fewer objects isn't always faster.** `MatchData#begin` in place of `m[index]`, and one pass in place of `compact.symbolize_keys`, both lost. Measure bytes and throughput too.
- **No tables learned at request time.** They need bounds, locks and eviction. Add common exact strings to the frozen table instead, and look for a closed PR of the same shape before proposing a cache.

## Commits and PRs

- Never push directly to master — always work on a branch and open a PR targeting `ruby-grape/grape master`.
- **One commit per PR**, kept current by amending — don't stack follow-up "address review" or "fix CI" commits on the branch. After amending, force-push with `git push --force-with-lease` (never plain `--force`).
- Split changes by concern: one logical refactor / feature / fix per PR. When a working tree contains unrelated changes, leave them in place and open them separately rather than bundling.
- Name branches by intent: `fix/…`, `feature/…`, `refactor/…`, `perf/…`, `chore/…`, `spec/…`, `docs/…`.
- **Open a stacked PR against its parent's branch** (`gh pr create --base <parent branch>`), so that it shows only its own commit. Merging the parent deletes its branch and retargets the PR to master; check that it did before merging the next one.
- Before amending an approved PR, check that it hasn't been merged: `gh pr view N --json state,mergeable`.
- Suspected vulnerabilities go through [SECURITY.md](SECURITY.md). Don't open a public issue, PR or branch for one, and don't mention an unpublished advisory in one. A bug that drops auth on some routes counts.
- **Stage explicit paths**, as in `git add CHANGELOG.md lib/x.rb spec/x_spec.rb`. Never use `git add -A` or `git add .`: a working tree often carries files that aren't yours, such as a fresh `benchmark/version_throughput/RESULTS.md`. Don't `git stash pop` without checking `git stash list` first, since a `git stash push` that found nothing to save leaves someone else's entry on top.
- **No AI session links** in PR descriptions, commit messages or comments. The repository is public.
- PR titles and commit messages should be clear and imperative (e.g. "Fix UnknownAuthStrategy when subclassing Auth::Base").
- Reference the related issue in the commit message and PR description (e.g. `Fixes #1234`).

## Rebasing Open PRs

When `origin/master` advances and an open branch needs to catch up:

```
git fetch origin master
git checkout <branch>
git rebase origin/master
# resolve conflicts, run the touched specs
git push --force-with-lease origin <branch>
```

CHANGELOG conflicts are common when two open PRs both add entries at the bottom of `#### Features` / `#### Fixes` — resolve by keeping both entries in PR-number order (oldest first). Mixed conflicts in `lib/` should be resolved on their merits: preserve the master version's structural changes and re-apply the branch's intent on top, rather than reverting either side wholesale.

After every rebase, diff `CHANGELOG.md` and `UPGRADING.md` against `origin/master`, even when the rebase was clean:
- A rebase past a release can leave the PR's entries under the version just released.
- A clean rebase appends entries after master's latest, not in PR-number order.
- It can also drop the blank line before an UPGRADING `####` heading.
- The PR's UPGRADING entry lands below master's newest, not at the top of the section.

A PR that conflicts with master runs no `pull_request` workflow, so it can look green with few checks. Look for `mergeable` before you trust it.

Then run the full `bundle exec rake`: a textually clean rebase can still break the branch.

## Gem Dependencies

Core runtime dependencies are declared in `grape.gemspec`. Development and test dependencies are in `Gemfile`. Do not add new runtime dependencies without discussion; prefer what is already available (ActiveSupport, dry-types, Rack).

## Multiple Gemfile Variants

The `gemfiles/` directory contains alternate Gemfiles for testing against different Rack and Rails versions. CI runs against all of them. When fixing compatibility issues, test locally with:

```
BUNDLE_GEMFILE=gemfiles/rack_3_2.gemfile bundle exec rspec
```

`bundle exec rake` never runs `spec/integration/`. When you touch what one of those directories covers, run it under its own Gemfile, after a `bundle install` with the same `BUNDLE_GEMFILE`:

```
BUNDLE_GEMFILE=gemfiles/grape_swagger.gemfile bundle exec rspec spec/integration/grape_swagger
```

The directories and their Gemfiles are listed in [test.yml](.github/workflows/test.yml). `spec/integration/rails` runs under `gemfiles/rails_8_1.gemfile`. JRuby and TruffleRuby run only in the `edge` workflow, by hand, so no PR check covers them.

## Stable Branches and Releases

[RELEASING.md](RELEASING.md) has the steps. What it doesn't say:

- Release a patch from `master` only when `master` holds nothing but the fix since the last tag. Otherwise use the `X-Y-stable` branch cut from that tag.
- A push to a stable branch runs no CI except on `3-3-stable`; a PR to one does.
- After a release, that branch's `spec/integration/ruby_gem_release/release_spec.rb` still expects the version just released. The next PR into the branch has to move it on.
- After cherry-picking a fix onto a stable branch, check that `CHANGELOG.md` gained only that fix's line.
- Dispatch one release at a time. The workflow keeps one run waiting and cancels the others.
- Don't rerun a release that failed after it pushed the tag: preflight refuses, as the release commit is already on the branch. Create the GitHub Release from the published gem by hand, and open a PR for the next version.
