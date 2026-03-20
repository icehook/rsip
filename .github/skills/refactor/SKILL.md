---
name: refactor
description: 'Surgical code refactoring to improve maintainability without changing behavior. Covers extracting functions, renaming variables, breaking down god functions, improving type safety, eliminating code smells, and applying design patterns. Less drastic than repo-rebuilder; use for gradual improvements.'
license: MIT
---

# Refactor

## Overview

Improve code structure and readability without changing external behavior. Refactoring is gradual evolution, not revolution. Use this for improving existing code, not rewriting from scratch.

## When to Use

Use this skill when:

- Code is hard to understand or maintain
- Functions/classes are too large
- Code smells need addressing
- Adding features is difficult due to code structure
- User asks "clean up this code", "refactor this", "improve this"

---

## Refactoring Principles

### The Golden Rules

1. **Behavior is preserved** - Refactoring doesn't change what the code does, only how
2. **Small steps** - Make tiny changes, test after each
3. **Version control is your friend** - Commit before and after each safe state
4. **Tests are essential** - Without tests, you're not refactoring, you're editing
5. **One thing at a time** - Don't mix refactoring with feature changes

### When NOT to Refactor

```
- Code that works and won't change again (if it ain't broke...)
- Critical production code without tests (add tests first)
- When you're under a tight deadline
- "Just because" - need a clear purpose
```

---

## Common Code Smells & Fixes

### 1. Long Method/Function

Break large methods into focused, single-purpose helpers. A method doing 6 things should be split into 6 methods orchestrated by one coordinator.

### 2. Duplicated Code

Extract common logic into a shared helper method or module. Two methods with identical conditional logic should call a shared `get_rate(membership)` method.

### 3. Large Class/Module

Apply Single Responsibility Principle. A class doing user management, email sending, payment processing, and report generation should be split into separate classes.

### 4. Long Parameter List

Group related parameters into a value object or options hash. A method taking 8 positional arguments should accept a structured hash or named keywords.

### 5. Feature Envy

Move logic to the object that owns the data. If an `Order` method reaches deeply into `user.membership_level`, that logic belongs on `User`.

### 6. Magic Numbers/Strings

Replace inline literals with named constants:
```ruby
# Bad
if user.status == 2

# Good
INACTIVE = 2
if user.status == INACTIVE
```

### 7. Nested Conditionals

Use guard clauses and early returns to flatten arrow code:
```ruby
# Bad - deeply nested
def process(order)
  if order
    if order.user
      if order.user.active?
        do_work(order)
      end
    end
  end
end

# Good - guard clauses
def process(order)
  return unless order
  return unless order.user
  return unless order.user.active?
  do_work(order)
end
```

### 8. Dead Code

Remove unused methods, commented-out code, and unreachable branches. Git history preserves anything you might need later.

---

## Extract Method Refactoring

Before extracting, identify:
- A block of code with a single, clear purpose
- Code that can be named with a verb phrase
- Any local variables that become parameters

After extracting:
- The new method name should explain **what** the code does, not **how**
- Keep the extracted method small (ideally under 10 lines)
- Run tests after each extraction

---

## Refactoring Steps

### Safe Refactoring Process

```
1. PREPARE
   - Ensure tests exist (write them if missing)
   - Commit current state
   - Create feature branch

2. IDENTIFY
   - Find the code smell to address
   - Understand what the code does
   - Plan the refactoring

3. REFACTOR (small steps)
   - Make one small change
   - Run tests
   - Commit if tests pass
   - Repeat

4. VERIFY
   - All tests pass
   - Manual testing if needed
   - Performance unchanged or improved

5. CLEAN UP
   - Update comments
   - Update documentation
   - Final commit
```

---

## Refactoring Checklist

### Code Quality

- [ ] Functions are small (< 50 lines)
- [ ] Functions do one thing
- [ ] No duplicated code
- [ ] Descriptive names (variables, functions, classes)
- [ ] No magic numbers/strings
- [ ] Dead code removed

### Structure

- [ ] Related code is together
- [ ] Clear module boundaries
- [ ] Dependencies flow in one direction
- [ ] No circular dependencies

### Testing

- [ ] Refactored code is tested
- [ ] Tests cover edge cases
- [ ] All tests pass

---

## Common Refactoring Operations

| Operation | Description |
|---|---|
| Extract Method | Turn code fragment into method |
| Extract Class | Move behavior to new class |
| Extract Module | Move shared behavior to a mixin |
| Inline Method | Move method body back to caller |
| Pull Up Method | Move method to superclass |
| Push Down Method | Move method to subclass |
| Rename Method/Variable | Improve clarity |
| Introduce Parameter Object | Group related parameters |
| Replace Conditional with Polymorphism | Use polymorphism instead of case/if |
| Replace Magic Number with Constant | Named constants |
| Decompose Conditional | Break complex conditions |
| Replace Nested Conditional with Guard Clauses | Early returns |
| Replace Inheritance with Delegation | Composition over inheritance |
