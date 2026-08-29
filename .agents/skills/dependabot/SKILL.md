---
name: dependabot
description: >-
  Comprehensive guide for configuring and managing GitHub Dependabot. Use this skill when
  users ask about creating or optimizing dependabot.yml files, managing Dependabot pull requests,
  configuring dependency update strategies, setting up grouped updates, monorepo patterns,
  multi-ecosystem groups, security update configuration, auto-triage rules, or any GitHub
  Advanced Security (GHAS) supply chain security topic related to Dependabot.
---

# Dependabot Configuration & Management

## Overview

Dependabot is GitHub's built-in dependency management tool with three core capabilities:

1. **Dependabot Alerts** - Notify when dependencies have known vulnerabilities (CVEs)
2. **Dependabot Security Updates** - Auto-create PRs to fix vulnerable dependencies
3. **Dependabot Version Updates** - Auto-create PRs to keep dependencies current

All configuration lives in a **single file**: `.github/dependabot.yml` on the default branch.

## Configuration Workflow

### Step 1: Detect All Ecosystems

Scan the repository for dependency manifests:

| Ecosystem | YAML Value | Manifest Files |
|---|---|---|
| Bundler (Ruby) | `bundler` | `Gemfile`, `Gemfile.lock` |
| npm/pnpm/yarn | `npm` | `package.json`, lockfiles |
| pip/pipenv/poetry/uv | `pip` | `requirements.txt`, `pyproject.toml` |
| Docker | `docker` | `Dockerfile` |
| GitHub Actions | `github-actions` | `.github/workflows/*.yml` |
| Go modules | `gomod` | `go.mod` |
| Cargo (Rust) | `cargo` | `Cargo.toml` |
| NuGet (.NET) | `nuget` | `*.csproj` |
| Maven | `maven` | `pom.xml` |
| Gradle | `gradle` | `build.gradle` |
| Terraform | `terraform` | `*.tf` |
| Composer (PHP) | `composer` | `composer.json` |
| Hex (Elixir) | `mix` | `mix.exs` |
| Swift | `swift` | `Package.swift` |

### Step 2: Map Directory Locations

```yaml
# Single directory
directory: "/"

# Multiple directories with globs (monorepos)
directories:
  - "/"
  - "/apps/*"
  - "/packages/*"
```

### Step 3: Minimal Configuration

```yaml
version: 2
updates:
  - package-ecosystem: "bundler"
    directory: "/"
    schedule:
      interval: "weekly"
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "weekly"
```

### Step 4: Optimize with Grouping and Scheduling

## Dependency Grouping

```yaml
groups:
  dev-dependencies:
    dependency-type: "development"
    update-types: ["minor", "patch"]
  production-dependencies:
    dependency-type: "production"
    update-types: ["minor", "patch"]
  security-patches:
    applies-to: security-updates
    patterns: ["*"]
    update-types: ["patch", "minor"]
```

## Schedule Options

```yaml
schedule:
  interval: "weekly"   # daily, weekly, monthly, quarterly
  day: "monday"
  time: "09:00"
  timezone: "America/New_York"
```

## PR Customization

```yaml
labels:
  - "dependencies"
  - "bundler"
commit-message:
  prefix: "deps"
  include: "scope"
assignees: ["maintainer-username"]
```

## Ignore and Allow Rules

```yaml
ignore:
  - dependency-name: "rails"
    update-types: ["version-update:semver-major"]
allow:
  - dependency-type: "production"
```

## Cooldown Periods

Delay updates for newly released versions:

```yaml
cooldown:
  default-days: 5
  semver-major-days: 30
  semver-minor-days: 7
  semver-patch-days: 3
  include: ["*"]
```

## PR Comment Commands

| Command | Effect |
|---|---|
| `@dependabot rebase` | Rebase the PR |
| `@dependabot recreate` | Recreate the PR from scratch |
| `@dependabot ignore this dependency` | Stop all updates for this dependency |
| `@dependabot ignore this major version` | Ignore this major version |
| `@dependabot ignore this minor version` | Ignore this minor version |
| `@dependabot ignore this patch version` | Ignore this patch version |

> Note: `@dependabot merge`, `@dependabot close`, and `@dependabot reopen` were deprecated January 2026. Use `gh pr merge` or the GitHub UI instead.

## FAQ

**How do I disable version updates (security only)?**
Set `open-pull-requests-limit: 0`.

**How do I handle vendored dependencies (Bundler)?**
Add `vendor: true` to the bundler ecosystem entry.

**How do I set versioning strategy?**
Use `versioning-strategy: "increase"` (or `widen`, `lockfile-only`, `increase-if-necessary`).

## Resources

- `references/dependabot-yml-reference.md` - Complete YAML options reference
- `references/pr-commands.md` - Full PR comment commands reference
- `references/example-configs.md` - Real-world configuration examples
