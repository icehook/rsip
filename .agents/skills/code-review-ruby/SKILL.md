---
description: "Review Ruby gem code against icehook's coding standards, style, Ruby best practices, and security. Use for PRs, diffs, lib code, gemspecs, Rakefiles, and tests."
applyTo: '**'
excludeAgent: ["coding-agent"]
---

# Code Review Skill

## Overview

This skill reviews Ruby gem code changes against icehook's coding standards, focusing on style, Ruby best practices, and security. It is designed for Ruby gem development with no web framework dependency. For Rails or web framework code, use a Rails-specific review skill.

## Review Priorities

When performing a code review, prioritize issues in this order:

### [CRITICAL] (Block merge) - maps to severity `error`
- **Security**: Injection vulnerabilities, insecure deserialization, command injection, file traversal
- **Correctness**: Logic errors, data corruption, race conditions, state leaks
- **Breaking Changes**: Public API contract changes without versioning
- **Data Loss**: Risk of data loss or corruption

### [IMPORTANT] (Requires discussion) - maps to severity `warning`
- **Code Quality**: Severe SOLID violations, excessive duplication, god objects
- **Test Coverage**: Missing tests for critical paths or new functionality
- **Performance**: Obvious bottlenecks (loops in hot paths, unnecessary allocations)
- **Architecture**: Significant deviations from established patterns

### [SUGGESTION] (Non-blocking improvements) - maps to severity `info`
- **Readability**: Poor naming, complex logic that could be simplified
- **Optimization**: Performance improvements without functional impact
- **Best Practices**: Minor deviations from conventions
- **Documentation**: Missing or incomplete comments/documentation

## General Review Principles

1. **Be specific**: Reference exact lines, files, and provide concrete examples
2. **Provide context**: Explain WHY something is an issue and the potential impact
3. **Suggest solutions**: Show corrected code when applicable, not just what's wrong
4. **Be constructive**: Focus on improving the code, not criticizing the author
5. **Recognize good practices**: Acknowledge well-written code and smart solutions
6. **Be pragmatic**: Not every suggestion needs immediate implementation
7. **Group related comments**: Avoid multiple comments about the same topic

## Procedure

1. **Determine context before reviewing**:
   - If running in a repository workspace, inspect changed files or diffs directly.
   - If the user gave a specific directory, scope review to that directory only.
   - If running from a home-directory shell without a clear target, ask for the project path.
   - If in web chat without file-system access, ask for pasted code, a diff, or explicit snippets.

2. **Validate scope**: If code is not Ruby, politely decline and suggest the user ask for a language-specific code review skill.

3. **Gather required context**: If context is missing (e.g., no diff provided), ask for it before making file-specific claims.

4. **Apply Ruby Style Checks**: Read the Ruby Style Guide (see inlined reference below) and apply every rule listed there.

5. **Check Security Concerns**:
   - No unsafe shell execution (avoid `\`...\``, `system` with interpolated strings, `exec` with user input)
   - No insecure deserialization (avoid `Marshal.load` on untrusted data, `YAML.load` without whitelist)
   - No file traversal (validate `File.join` with user input, avoid `Dir.glob` on tainted paths)
   - No command injection (use `Open3.capture3` with args array, not string interpolation)
   - No hardcoded secrets, API keys, or credentials
   - No unsafe `eval`, `instance_eval`, `class_eval`, `send` with user-controlled method names
   - `frozen_string_literal: true` present in every file

6. **Check Gem Packaging**:
   - Verify `.gemspec` follows conventions: summary vs description, proper license, correct files list
   - Verify version complies with Semantic Versioning
   - Verify dependency constraints are pessimistic (`~>`) not open-ended (`>=`)
   - Verify runtime vs development dependency separation
   - Verify no `require "rubygems"` in library code
   - Verify no `$LOAD_PATH` manipulation

7. **Provide findings**: Output findings as a markdown table (see output format below) with one row per issue. Issues should be ordered by severity (error > warning > info). If no issues are found, state `No issues detected in the reviewed code.`

8. **No formatting decorations**: No ascii art, emojis, emdashes, or endashes. Use hyphens (-) instead.

## Review Modes

Choose a review mode based on PR size and risk:

### Fast Check Mode (small, low-risk PRs)

Use when the change is focused and under roughly 200 lines.

1. Security sweep: unsafe shell/exec/eval, hardcoded secrets, input validation.
2. Ruby conventions sweep: naming, method length, `frozen_string_literal`, style.
3. Test adequacy sweep: changed behavior has coverage; no brittle implementation-detail assertions.
4. Gem/dependency sweep: gemspec correctness, unnecessary dependencies, version constraints.

Output only the highest-impact findings.

Skip to Fast Check when all of these are true: under ~200 lines changed, single feature area, no public API or gemspec changes, no new dependencies. Use Full Review otherwise.

### Full Review Mode (default)

Use for medium/large PRs, API changes, breaking changes, new dependencies, or multi-file refactors. Run the full Procedure and all reference checks.

## Review Checklist

Systematically verify each area:

### Code Quality
- [ ] Code follows consistent style and conventions
- [ ] Names are descriptive and follow naming conventions
- [ ] Methods are small and focused (under 10 lines where possible)
- [ ] No code duplication
- [ ] Complex logic is broken into simpler parts
- [ ] Error handling is appropriate
- [ ] No commented-out code or TODO without tickets

### Security
- [ ] No unsafe shell execution or command injection
- [ ] No insecure deserialization
- [ ] No file traversal vulnerabilities
- [ ] No hardcoded secrets, API keys, or credentials
- [ ] No unsafe `eval`, `send`, or metaprogramming with untrusted input
- [ ] `frozen_string_literal: true` present in every `.rb` file

### Ruby Style
- [ ] Double-quoted strings throughout
- [ ] 2-space indentation, no tabs
- [ ] `snake_case` for methods/variables, `CamelCase` for classes/modules
- [ ] Predicate methods end with `?`, dangerous methods end with `!`
- [ ] No method longer than 10 lines where practical
- [ ] No class or module longer than 200 lines
- [ ] No more than 3 levels of block nesting
- [ ] Module/class structure follows conventions (extend, include, constants, macros, methods)

### Testing
- [ ] New code has appropriate test coverage
- [ ] Tests ship in the same commit as the code
- [ ] Test names are descriptive
- [ ] Tests assert observable behavior, not implementation details
- [ ] No mocks of domain logic
- [ ] Tests are independent and deterministic

### Performance
- [ ] No unnecessary allocations in hot paths
- [ ] No inefficient loops or collection operations
- [ ] Appropriate data structures for the use case
- [ ] No N+1 patterns (e.g., querying inside a loop)

### Architecture
- [ ] Clear separation of concerns between modules/classes
- [ ] No circular dependencies
- [ ] Dependencies flow in correct direction
- [ ] Public API is minimal and intentional
- [ ] No unnecessary gem dependencies

### Documentation
- [ ] Public APIs are documented (purpose, parameters, returns)
- [ ] Complex logic has explanatory comments
- [ ] README is updated if needed
- [ ] Breaking changes are documented

## Gem Packaging Checklist

When a `.gemspec` or `Gemfile` is changed, additionally verify:

- [ ] Version follows Semantic Versioning
- [ ] Dependency constraints use `~>` not open-ended `>=`
- [ ] Runtime vs development dependencies correctly separated
- [ ] `files` list in gemspec matches actual shipped files
- [ ] No `require "rubygems"` in library code
- [ ] No `$LOAD_PATH` manipulation in library code
- [ ] Gemspec summary is concise; description adds detail
- [ ] License specified and matches LICENSE file
- [ ] Required Ruby version constraint set

## Comment Format Template

For inline PR comments, use this format:

```markdown
**[SEVERITY] Category: Brief title**

Detailed description of the issue or suggestion.

**Why this matters:**
Explanation of the impact or reason for the suggestion.

**Suggested fix:**
[code example if applicable]

**Reference:** [link to relevant documentation or standard]
```

### Example Comment

```markdown
**[ERROR] Security: Command Injection**

The call to `Open3.capture3` on line 45 interpolates user input directly into the shell command string.

**Why this matters:**
An attacker could inject arbitrary shell commands through the user input parameter.

**Suggested fix:**
```ruby
# Instead of:
Open3.capture3("grep #{user_input} /var/log/app.log")

# Use:
Open3.capture3("grep", "-e", user_input, "/var/log/app.log")
```

**Reference:** OWASP Command Injection Prevention
```

## Output Format

Return findings as a markdown table with these columns:

|File|Line|Severity|Category|Issue|Suggestion|
|---|---|---|---|---|---|

Use one row per issue. Issues should be ordered by severity (error > warning > info) and category (Security > Style > Performance > Gems > Documentation). Category options: "Style", "Security", "Performance", "Gems", "Documentation". If no issues are found, state: `No issues detected in the reviewed code.`

## Context Detection and Fallback

- **Web chat** (claude.ai/chat): Request pasted Ruby code, a diff, or file snippets; review that text only.
- **Home directory context**: Ask for the target Ruby project directory before reading files.
- **Repository workspace**: Review Ruby repository changes directly.
- **Specific directory**: Limit review to the requested path; avoid assumptions outside scope.
- **Non-Ruby code**: Politely decline and suggest the user request a language-specific code review skill.

## Documentation Standards

When performing a code review, verify:

- **API Documentation**: Public methods, modules, and classes must be documented (purpose, parameters, returns)
- **Complex Logic**: Non-obvious logic should have explanatory comments
- **README Updates**: Update README when adding features or changing setup
- **Breaking Changes**: Document any breaking changes clearly in changelog
- **Examples**: Provide usage examples for complex features
- **Inline Annotations**: Use `TODO:`, `FIXME:`, `OPTIMIZE:`, `HACK:`, `REVIEW:` for tracked items

## References

- `ruby-style-guide.md` (see inlined reference below) -- Read when checking indentation, string literals, naming conventions, method/class length, whitespace, and the frozen_string_literal magic comment.

## Examples

### Input
A git diff or file path containing Ruby code to review.

### Output
A structured list of findings organized by severity and category:

|File|Line|Severity|Category|Issue|Suggestion|
|---|---|---|---|---|---|
|lib/rsip/message.rb|45|error|Security|Unsafe shell execution with user input|Use Open3.capture3 with args array instead of string interpolation|
|lib/rsip/parser.rb|12|warning|Style|Method longer than 10 lines|Extract token validation into a separate method|
|lib/rsip/header.rb|88|warning|Performance|Unnecessary array allocation in hot path|Use block form of Hash#fetch instead of Hash#[] with default|
|rsip.gemspec|7|info|Gems|Open-ended dependency constraint|Use `~> 2.0` instead of `>= 2.0`|

## Update Conditions

Review this skill when any of the following occur:

- The icehook RuboCop configuration changes (new rules, disabled rules, updated thresholds)
- A new major Ruby version changes syntax conventions or deprecates patterns covered here
- icehook security policy changes affect Ruby gem development guidance

## Project-Specific Customizations

Extend this skill with project-specific checks:

- **Domain-specific patterns**: e.g., "Verify SIP header parsing follows RFC 3261"
- **Build and release**: e.g., "Verify CI passes on all supported Ruby versions"
- **Business logic rules**: e.g., "Verify message validation catches all required header fields"
- **Team conventions**: e.g., "Verify commit messages follow conventional commits format"

## Additional Resources

- [GitHub Copilot Prompt Engineering](https://docs.github.com/en/copilot/concepts/prompting/prompt-engineering)
- [GitHub Code Review Guidelines](https://docs.github.com/en/pull-requests/collaborating-with-pull-requests/reviewing-changes-in-pull-requests)
- [Google Engineering Practices - Code Review](https://google.github.io/eng-practices/review/)
- [RuboCop Ruby Style Guide](https://github.com/rubocop/ruby-style-guide)
- [RubyGems Patterns Guide](https://guides.rubygems.org/patterns/)

## Prompt Engineering Tips

1. **Start General, Then Get Specific**: Begin with high-level architecture review, then drill into implementation details
2. **Give Examples**: Reference similar patterns in the codebase when suggesting changes
3. **Break Complex Tasks**: Review large PRs in logical chunks (security, tests, logic, style)
4. **Avoid Ambiguity**: Be specific about which file, line, and issue you're addressing
5. **Indicate Relevant Code**: Reference related code that might be affected by changes
6. **Experiment and Iterate**: If initial review misses something, review again with focused questions
---

<a id="ruby-style-guide"></a>
# Ruby Style Guide

This document defines the Ruby coding standards enforced by this skill, drawn from the [RuboCop community style guide](https://github.com/rubocop/ruby-style-guide) and [RubyGems best practices](https://guides.rubygems.org/patterns/).

## Source Code Layout

### Encoding and Line Endings

- Use UTF-8 as the source file encoding.
- Use Unix-style line endings (LF).
- End each file with a newline.
- Avoid trailing whitespace.

### Indentation

- Use 2-space indentation (no tabs).
- Align method arguments that span multiple lines with the opening parenthesis or use a 2-space indent from the method name.
- Indent `when` as deep as `case`.
- Do not use several empty lines in a row.

### Maximum Line Length

- Limit lines to 120 characters maximum. Prefer 80 where practical.
- Break long expressions before operators, keeping the operator on the new line.

### Whitespace

- Use spaces around operators, after commas, colons, and semicolons.
- No spaces after `(`, `[` or before `]`, `)`.
- Use spaces around `{` and before `}` in blocks and hash literals.
- No space after `!`.
- No space inside range literals (`1..3`, not `1 .. 3`).
- No space between a method name and its opening parenthesis.

### Line Continuation

- Avoid line continuation with `` where not required.
- For multi-line method chains, keep the `.` on the second line (leading dot style).

## String Literals

- Always use double quotes for strings: "hello" not 'hello'.
- Use single quotes only when the string contains double quotes and no interpolation.
- Prefer string interpolation over concatenation: "#{user.name} <#{user.email}>".
- Do not leave out `{}` around instance and global variables in interpolation.
- Do not call `to_s` on interpolated objects -- it is called automatically.
- Use `String#<<` for building strings in loops, not `String#+`.
- Use `String#sub` instead of `String#gsub` when replacing a single occurrence.
- Use `String#tr` instead of `String#gsub` for single-character replacements.
- Use squiggly heredocs (`<<~`) for multi-line strings.
- Use descriptive heredoc delimiters (`<<~SQL`, `<<~RUBY`, not `<<~END`).

## Frozen String Literal

Every Ruby file must begin with:

```ruby
# frozen_string_literal: true
```

Place this magic comment above all code and documentation (but below shebangs). Separate it from code with a blank line.

## Naming Conventions

- Use `snake_case` for methods, variables, symbols, file names, and directories.
- Use `CamelCase` for classes and modules. Keep acronyms like HTTP, XML uppercase.
- Use `SCREAMING_SNAKE_CASE` for constants.
- Prefix boolean methods with `?` (e.g., `valid?`, `persisted?`). Avoid `is_`, `does_`, `can_` prefixes on predicates.
- Suffix dangerous methods with `!` only when a safe counterpart exists.
- Prefix unused block parameters and local variables with `_`.
- Name identifiers in English.
- Do not separate numbers from letters in identifiers (`some_var1`, not `some_var_1`).
- Aim for one class/module per source file. Name the file after the class in `snake_case`.
- Use capitalized CamelCase for class and module names, even when they are acronyms (e.g., `HTTPClient`, not `HttpClient`).
- Use `snake_case` for method and variable names, including acronyms (e.g., `http_client`, not `HTTPClient`).
- Use double quotes for string literals, even when they do not contain interpolation or special characters (e.g., "Hello, world!" instead of 'Hello, world!').

## Method Design

- Keep methods under 10 lines where possible, ideally under 5. Empty lines do not count.
- Extract private helper methods to reduce length.
- Use `def` with parentheses when there are parameters. Omit parentheses when there are none.
- Omit parentheses for method calls with no arguments.
- Define optional arguments at the end of the parameter list.
- Put required keyword arguments before optional keyword arguments.
- Use keyword arguments instead of option hashes.
- Use keyword arguments when passing boolean values.
- Avoid parameter lists longer than three or four parameters.
- Use Ruby 2.7's arguments forwarding (`...`) when passing all args through.
- Avoid `return` where not required for flow of control.
- Avoid `self` where not required (only needed for write accessors and reserved words).
- Use `def self.method` to define class methods, not `def ClassName.method`.

## Classes and Modules

- Keep classes under 200 lines.
- Use modules and concerns to share behavior across classes.
- Use a consistent structure: extend/include/prepend, inner classes, constants, attribute macros, other macros, class methods, `initialize`, instance methods, protected, private.
- Split multiple mixins into separate `include` statements.
- Use `attr_reader`, `attr_writer`, `attr_accessor` instead of manual getters/setters. Do not prefix with `get_`/`set_`.
- Consider `Struct.new` or `Data.define` for simple value objects. Do not extend them.
- Define namespaced classes with explicit nesting, not `Utilities::Store`.
- Prefer modules to classes that have only class methods. Use `module_function`.
- Prefer duck-typing over inheritance.
- Avoid class variables (`@@`). Use class instance variables instead.
- Assign proper visibility (`private`, `protected`). Do not leave everything `public`.
- Add empty lines around access modifiers.
- Always supply a `to_s` method for domain objects.
- Conform to SOLID principles and the Liskov Substitution Principle.
- Don't require gems or external libraries in your class files. Use a separate file for that (e.g., `my_gem.rb` that requires all necessary files).

## Blocks, Procs, and Lambdas

- Use `{ }` for single-line blocks.
- Use `do...end` for multi-line blocks.
- Use proc call shorthand (`names.map(&:upcase)`) when a single method call is the only operation.
- Use the stabby lambda syntax (`->`) for single-line lambdas.
- Use `lambda` method for multi-line lambdas.
- Use `proc` over `Proc.new`.
- Use `proc.call()` over `proc[]` or `proc.()`.
- Do not define nested methods. Use lambdas instead.

## Flow of Control

- Prefer `unless` over `if` for negative conditions. Do not use `unless` with `else`.
- Use guard clauses to reduce nesting. Prefer `next` in loops over conditional blocks.
- Use modifier `if`/`unless` for single-line bodies.
- Avoid modifier `if`/`unless` at the end of non-trivial multi-line blocks.
- Avoid nested modifier conditionals. Use `&&`/`||` instead.
- Prefer ternary (`?:`) for simple conditionals. Do not nest ternary operators.
- Prefer `case` over `if-elsif` when comparing the same value.
- Leverage `if` and `case` as expressions that return values.
- Use `!` instead of `not`. Use `&&`/`||` in boolean expressions, not `and`/`or`.
- Use `Kernel#loop` for infinite loops. Use `loop` with `break` for post-loop tests.
- Do not use `for`. Use iterators instead.
- Do not use `then` in multi-line `if`/`unless`/`when`/`in`.
- Do not use parentheses around the condition of a control expression.

## Error Handling

- Prefer `raise` over `fail`.
- Do not specify `RuntimeError` explicitly in the two-argument `raise`.
- Prefer `raise SomeException, "message"` over `raise SomeException.new("message")`.
- Use implicit `begin` blocks in method bodies.
- Put more specific exceptions higher in the rescue chain.
- Do not rescue `Exception`. Rescue `StandardError` or more specific classes.
- Do not suppress exceptions silently. Always handle or document why.
- Avoid using `rescue` in modifier form.
- Do not use exceptions for flow of control.
- Do not return from an `ensure` block.
- Use contingency methods to reduce `begin` block proliferation.

## Collections

- Use literal `[]` and `{}` for arrays and hashes, not `Array.new` or `Hash.new`.
- Use `%w[]` for word arrays and `%i[]` for symbol arrays.
- Prefer symbols as hash keys. Use the Ruby 1.9 syntax (`{ key: value }`).
- Use Ruby 3.1 hash literal value shorthand (`{ one:, two: }`) when key matches variable.
- Do not mix symbol and hash-rocket syntax in the same literal.
- Use `Hash#fetch` for keys that should be present. Use `Hash#fetch` with a block for expensive defaults.
- Use `Hash#each_key` and `Hash#each_value` instead of `Hash#keys.each` / `Hash#values.each`.
- Use `Hash#key?` and `Hash#value?` instead of `has_key?` / `has_value?`.
- Prefer `transform_keys` / `transform_values` over manual hash construction.
- Prefer `map` over `collect`, `find` over `detect`, `select` over `find_all`, `reduce` over `inject`, `include?` over `member?`, `size` over `length`.
- Use `flat_map` instead of `map` + `flatten`.
- Use `reverse_each` instead of `reverse.each`.
- Use `Set` instead of `Array` for unique-element collections.
- Use `first` and `last` over `[0]` and `[-1]`.
- Do not modify a collection while traversing it.
- Use predicate methods (`any?`, `none?`, `one?`) instead of `count > 0` patterns.

## Numbers

- Add underscores to large numeric literals: `1_000_000`.
- Use lowercase prefixes: `0x`, `0o`, `0b`.
- Avoid float equality comparisons. Use epsilon-based comparison or `BigDecimal`.

## Regular Expressions

- Do not use regexps for plain text search. Use `String#include?` or `String#[]`.
- Use named captures (`(?<name>...)`) over numbered groups.
- Use non-capturing groups (`(?:...)` when you do not need the capture.
- Use `A` and `z` for string boundaries, not `^` and `$` (which match line boundaries).
- Use `x` modifier for complex regexps with comments.
- Avoid Perl-style `$~`, `` $` ``. Use `Regexp.last_match(:name)`.

## Files and Resources

- Use `File.read` / `File.write` for simple single-operation file I/O.
- Use block form of `File.open` for automatic resource cleanup.
- Release external resources in `ensure` blocks.
- Use atomic file operations (`FileUtils.mkdir_p`, `FileUtils.rm_f`) to avoid race conditions.
- Use `File::NULL` instead of hardcoded `/dev/null`.

## Comments and Annotations

- Write self-documenting code. Add comments only for the *why*, not the *what*.
- Write comments in English.
- Use one space after `#`.
- Keep existing comments up to date. Outdated comments are worse than none.
- Use annotations: `TODO:` for missing features, `FIXME:` for broken code, `OPTIMIZE:` for slow code, `HACK:` for code smells, `REVIEW:` for verification.
- Place annotations on the line above the relevant code, not inline.

## Metaprogramming

- Avoid needless metaprogramming. Prefer `attr_reader` over `define_method` loops.
- Do not monkey-patch core classes. Use refinements instead.
- Prefer `public_send` over `send`. Prefer `__send__` when `send` may conflict.
- Avoid `method_missing`. If unavoidable, also define `respond_to_missing?` and call `super`.

## Gem Patterns

### Naming and File Layout

- Name gems with lowercase hyphenated names. Use underscores only for namespacing (`my_gem-plugin` means `MyGem::Plugin`).
- Match the primary `require` name to the gem name: `require "hola"` for the `hola` gem.
- Keep gem files in `lib/<gem_name>/`. Do not pollute the top level of `lib/` with generic names that shadow standard library modules.
- Use `require_relative` for internal dependencies. Reserve `require` for external gems.
- Do not manipulate `$LOAD_PATH` manually. RubyGems handles this.

### Versioning

- Follow Semantic Versioning: MAJOR.MINOR.PATCH.
  - PATCH: bug fixes, no API changes.
  - MINOR: new features, backward-compatible.
  - MAJOR: breaking changes.
- Use the pessimistic version constraint (`~>`) for gem dependencies.
- Do not use `RUBY_VERSION` in gemspec conditionals.

### Dependencies

- Distinguish runtime vs development dependencies.
- Use `add_dependency` (not `add_runtime_dependency`).
- Do not call `gem` from within your gem code. Use gemspec dependencies.
- Do not `require "rubygems"` in gem code.

### Prerelease Gems

- Use a letter in the version for prereleases: `1.0.0.pre`, `2.0.0.rc1`, `1.5.0.beta.3`.

## Miscellaneous

- Use `OptionParser` for complex command-line parsing.
- Do not mutate method parameters unless that is the method's purpose.
- Avoid more than three levels of block nesting.
- Code in a functional way, avoiding mutation when it makes sense.
- Prefer `require_relative` over `require` for internal files.
- Write `ruby -w` safe code.
- Use `$stdout` / `$stderr` instead of `STDOUT` / `STDERR` constants.
- Use `warn` instead of `$stderr.puts`.
- Use `Array#join` instead of `Array#*` with a string argument.
- Use `Array()` for safe array coercion.
- Use ranges or `Comparable#between?` instead of complex comparison logic.
- Use predicate methods (`even?`, `odd?`, `nil?`, `zero?`) over `== 0` comparisons.
