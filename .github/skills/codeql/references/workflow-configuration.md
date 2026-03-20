# CodeQL Workflow Configuration Reference

## Trigger Configuration

```yaml
on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
  schedule:
    - cron: '30 6 * * 1'
  merge_group:  # add if using merge queues
```

### Path Filtering

```yaml
on:
  pull_request:
    paths-ignore:
      - '**/*.md'
      - 'docs/**'
```

## Runner Configuration

```yaml
runs-on: ubuntu-latest    # recommended for most languages
# runs-on: macos-latest  # required for Swift
# runs-on: windows-latest # required for some C/C++ and C# projects
```

## Language and Build Mode Matrix

```yaml
strategy:
  fail-fast: false
  matrix:
    include:
      - language: ruby
        build-mode: none
      - language: javascript-typescript
        build-mode: none
      - language: python
        build-mode: none
```

## Query Suites and Packs

```yaml
- uses: github/codeql-action/init@v4
  with:
    queries: security-extended  # or security-and-quality
    packs: |
      codeql/ruby-queries:AlertSuppression.ql
```

## Monorepo Configuration

Use the `category` parameter to separate SARIF results:

```yaml
- uses: github/codeql-action/analyze@v4
  with:
    category: "/language:${{ matrix.language }}/component:lib"
```

Restrict analysis to specific directories:

```yaml
# .github/codeql/codeql-config.yml
paths:
  - lib/
  - app/
paths-ignore:
  - vendor/
  - '**/test/**'
```

Reference it in the workflow:

```yaml
- uses: github/codeql-action/init@v4
  with:
    config-file: .github/codeql/codeql-config.yml
```

## Dependency Caching

```yaml
- uses: github/codeql-action/init@v4
  with:
    dependency-caching: true  # restore and store caches
```

## Concurrency Control

```yaml
concurrency:
  group: codeql-${{ github.ref }}
  cancel-in-progress: true
```

## Complete Example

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

concurrency:
  group: codeql-${{ github.ref }}
  cancel-in-progress: true

jobs:
  analyze:
    name: Analyze (${{ matrix.language }})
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
