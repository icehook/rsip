---
name: codeql
description: Comprehensive guide for setting up and configuring CodeQL code scanning via GitHub Actions workflows and the CodeQL CLI. This skill should be used when users need help with code scanning configuration, CodeQL workflow files, CodeQL CLI commands, SARIF output, security analysis setup, or troubleshooting CodeQL analysis.
---

# CodeQL Code Scanning

This skill provides procedural guidance for configuring and running CodeQL code scanning -- both through GitHub Actions workflows and the standalone CodeQL CLI.

## When to Use This Skill

Use this skill when the request involves:

- Creating or customizing a `codeql.yml` GitHub Actions workflow
- Choosing between default setup and advanced setup for code scanning
- Configuring CodeQL language matrix, build modes, or query suites
- Running CodeQL CLI locally (`codeql database create`, `database analyze`, `github upload-results`)
- Understanding or interpreting SARIF output from CodeQL
- Troubleshooting CodeQL analysis failures
- Setting up CodeQL for monorepos with per-component scanning
- Configuring dependency caching, custom query packs, or model packs

## Supported Languages

CodeQL supports the following language identifiers:

| Language | Identifier |
|---|---|
| C/C++ | `c-cpp` |
| C# | `csharp` |
| Go | `go` |
| Java/Kotlin | `java-kotlin` |
| JavaScript/TypeScript | `javascript-typescript` |
| Python | `python` |
| Ruby | `ruby` |
| Rust | `rust` |
| Swift | `swift` |
| GitHub Actions | `actions` |

## Core Workflow -- GitHub Actions

### Step 1: Choose Setup Type

- **Default setup** -- Enable from repository Settings -> Advanced Security -> CodeQL analysis.
- **Advanced setup** -- Create a `.github/workflows/codeql.yml` file for full control.

### Step 2: Configure Workflow Triggers

```yaml
on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
  schedule:
    - cron: '30 6 * * 1'  # Weekly Monday 6:30 UTC
```

### Step 3: Configure Permissions

```yaml
permissions:
  security-events: write
  contents: read
  actions: read
```

### Step 4: Configure Language Matrix

```yaml
jobs:
  analyze:
    name: Analyze (${{ matrix.language }})
    runs-on: ubuntu-latest
    strategy:
      fail-fast: false
      matrix:
        include:
          - language: ruby
            build-mode: none
```

### Step 5: Configure CodeQL Init and Analysis

```yaml
steps:
  - name: Checkout repository
    uses: actions/checkout@v4

  - name: Initialize CodeQL
    uses: github/codeql-action/init@v4
    with:
      languages: ${{ matrix.language }}
      build-mode: ${{ matrix.build-mode }}
      queries: security-extended
      dependency-caching: true

  - name: Perform CodeQL Analysis
    uses: github/codeql-action/analyze@v4
    with:
      category: "/language:${{ matrix.language }}"
```

**Query suite options:**
- `security-extended` -- default security queries plus additional coverage
- `security-and-quality` -- security plus code quality queries

### Complete Ruby Workflow Example

```yaml
name: "CodeQL Analysis"

on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
  schedule:
    - cron: '30 6 * * 1'

permissions:
  security-events: write
  contents: read
  actions: read

jobs:
  analyze:
    name: Analyze (ruby)
    runs-on: ubuntu-latest
    timeout-minutes: 120
    strategy:
      fail-fast: false
      matrix:
        include:
          - language: ruby
            build-mode: none

    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Initialize CodeQL
        uses: github/codeql-action/init@v4
        with:
          languages: ${{ matrix.language }}
          build-mode: ${{ matrix.build-mode }}
          queries: security-extended
          dependency-caching: true

      - name: Perform CodeQL Analysis
        uses: github/codeql-action/analyze@v4
        with:
          category: "/language:${{ matrix.language }}"
```

## Build Mode Reference

| Language | `none` | `autobuild` | `manual` |
|---|:---:|:---:|:---:|
| Ruby | yes | no | no |
| Python | yes | no | no |
| JavaScript/TypeScript | yes | no | no |
| Go | no | yes | yes |
| Java | yes | yes | yes |
| C/C++ | yes | yes | yes |
| C# | yes | yes | yes |
| Rust | yes | yes | yes |
| Swift | no | yes | yes |

## Core Workflow -- CodeQL CLI

```bash
# Install: download bundle from github/codeql-action/releases
export PATH="$HOME/codeql:$PATH"

# Create database
codeql database create codeql-db \
  --language=ruby \
  --source-root=lib

# Analyze
codeql database analyze codeql-db \
  ruby-code-scanning.qls \
  --format=sarif-latest \
  --output=results.sarif

# Upload to GitHub
codeql github upload-results \
  --repository=owner/repo \
  --ref=refs/heads/main \
  --commit=<sha> \
  --sarif=results.sarif
```

## Troubleshooting

| Problem | Solution |
|---|---|
| `Resource not accessible` error | Add `security-events: write` permission |
| No source code seen | Verify `--source-root` and language identifier |
| SARIF upload fails | Ensure token has `security-events: write` |
| Two CodeQL workflows conflict | Disable default setup if using advanced setup |
| Slow analysis | Enable `dependency-caching: true`; reduce query suite scope |

## Reference Files

- `references/alert-management.md` -- Alert severity, triage, Copilot Autofix, and dismissal
- `references/workflow-configuration.md` -- Full workflow trigger, runner, and configuration options
