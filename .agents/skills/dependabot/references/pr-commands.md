# Dependabot PR Comment Commands

Interact with Dependabot pull requests by commenting `@dependabot <command>`.

> **Deprecation Notice (January 27, 2026):** The following commands have been removed:
> `@dependabot merge`, `@dependabot squash and merge`, `@dependabot cancel merge`,
> `@dependabot close`, and `@dependabot reopen`.
> Use GitHub's native UI, CLI (`gh pr merge`), API, or auto-merge feature instead.

## Commands for Individual PRs

| Command | Description |
|---|---|
| `@dependabot rebase` | Rebase the PR against the target branch |
| `@dependabot recreate` | Recreate the PR from scratch, overwriting any manual edits |
| `@dependabot ignore this dependency` | Close the PR and stop all future updates for this dependency |
| `@dependabot ignore this major version` | Close and stop updates for this major version |
| `@dependabot ignore this minor version` | Close and stop updates for this minor version |
| `@dependabot ignore this patch version` | Close and stop updates for this patch version |
| `@dependabot show DEPENDENCY_NAME ignore conditions` | Display a table of all current ignore conditions |

## Commands for Grouped Updates

| Command | Description |
|---|---|
| `@dependabot ignore DEPENDENCY_NAME` | Close the PR and stop updating this dependency in the group |
| `@dependabot ignore DEPENDENCY_NAME major version` | Stop updating this dependency's major version |
| `@dependabot unignore *` | Clear ALL ignore conditions for ALL dependencies in the group |
| `@dependabot unignore DEPENDENCY_NAME` | Clear all ignores for a specific dependency |

## Usage Examples

### Enable Auto-Merge (Replaces deprecated `@dependabot merge`)

```bash
gh pr merge <PR_NUMBER> --auto --squash
```

GitHub will automatically merge the PR once all required CI checks pass.

### Ignore a Major Version Bump

```
@dependabot ignore this major version
```

### Check Active Ignore Conditions

```
@dependabot show rails ignore conditions
```

## Tips

- **Rebase vs Recreate**: Use `rebase` to resolve conflicts. Use `recreate` to start fresh.
- **Force push over extra commits**: Include `[dependabot skip]` in your commit message.
- **Persistent ignores**: Prefer `ignore` in `dependabot.yml` for team visibility over PR comments.
- **Merging**: Use GitHub's native auto-merge feature or `gh pr merge`. The old `@dependabot merge` command was deprecated in January 2026.
