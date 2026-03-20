# Dependabot YAML Options Reference

Complete reference for all configuration options in `.github/dependabot.yml`.

## File Structure

```yaml
version: 2                    # Required, always 2

registries:                   # Optional: private registry access
  REGISTRY_NAME:
    type: "..."
    url: "..."

multi-ecosystem-groups:       # Optional: cross-ecosystem grouping
  GROUP_NAME:
    schedule:
      interval: "..."

updates:                      # Required: list of ecosystem configurations
  - package-ecosystem: "..."  # Required
    directory: "/"            # Required (or directories)
    schedule:                 # Required
      interval: "..."
```

## Required Keys

### `package-ecosystem`

| Package Manager | YAML Value | Manifest Files |
|---|---|---|
| Bundler (Ruby) | `bundler` | `Gemfile`, `Gemfile.lock` |
| Cargo (Rust) | `cargo` | `Cargo.toml`, `Cargo.lock` |
| Composer (PHP) | `composer` | `composer.json`, `composer.lock` |
| Docker | `docker` | `Dockerfile` |
| GitHub Actions | `github-actions` | `.github/workflows/*.yml` |
| Go Modules | `gomod` | `go.mod`, `go.sum` |
| Gradle | `gradle` | `build.gradle` |
| Helm | `helm` | `Chart.yaml` |
| Hex (Elixir) | `mix` | `mix.exs`, `mix.lock` |
| Maven | `maven` | `pom.xml` |
| npm/pnpm/yarn | `npm` | `package.json`, lockfiles |
| NuGet (.NET) | `nuget` | `*.csproj`, `packages.config` |
| pip/pipenv/poetry | `pip` | `requirements.txt`, `Pipfile`, `pyproject.toml` |
| Swift | `swift` | `Package.swift` |
| Terraform | `terraform` | `*.tf` |

### `directory` / `directories`

- `directory` - single path (no glob support)
- `directories` - list of paths (supports `*` and `**` globs)

### `schedule`

| Parameter | Values |
|---|---|
| `interval` | `daily`, `weekly`, `monthly`, `quarterly`, `semiannually`, `yearly`, `cron` |
| `day` | `monday` to `sunday` (weekly only) |
| `time` | `HH:MM` (UTC by default) |
| `timezone` | IANA timezone string |
| `cronjob` | Cron expression (when interval is `cron`) |

## Grouping Options

### `groups`

| Parameter | Purpose | Values |
|---|---|---|
| `applies-to` | Update type | `version-updates` (default), `security-updates` |
| `dependency-type` | Filter by type | `development`, `production` |
| `patterns` | Include matching names | List with `*` wildcard |
| `exclude-patterns` | Exclude matching names | List with `*` wildcard |
| `update-types` | SemVer filter | `major`, `minor`, `patch` |
| `group-by` | Cross-directory grouping | `dependency-name` |

## Filtering Options

### `ignore`

```yaml
ignore:
  - dependency-name: "rails"
    update-types: ["version-update:semver-major"]
  - dependency-name: "rack"
    versions: ["3.x"]
```

### `allow`

```yaml
allow:
  - dependency-type: "production"
```

Rule: if a dependency matches both `allow` and `ignore`, it is **ignored**.

## Advanced Options

### `versioning-strategy`

Supported by: `bundler`, `cargo`, `composer`, `mix`, `npm`, `pip`.

| Value | Behavior |
|---|---|
| `auto` | Default: increase for apps, widen for libraries |
| `increase` | Always increase minimum version |
| `increase-if-necessary` | Only change if current range excludes new version |
| `lockfile-only` | Only update lockfiles |
| `widen` | Widen range to include old and new versions |

### `vendor`

Supported by `bundler`, `gomod`. Set `vendor: true` to maintain vendored dependencies.

### `open-pull-requests-limit`

Default: 5 for version updates. Set to `0` to disable version updates entirely.

### `cooldown`

```yaml
cooldown:
  default-days: 5
  semver-major-days: 30
  semver-minor-days: 7
  semver-patch-days: 3
  include: ["*"]
```

### `rebase-strategy`

```yaml
rebase-strategy: "disabled"  # stop auto-rebasing
```
