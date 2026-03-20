---
name: architecture-blueprint-generator
description: 'Comprehensive project architecture blueprint generator that analyzes codebases to create detailed architectural documentation. Automatically detects technology stacks and architectural patterns, generates visual diagrams, documents implementation patterns, and provides extensible blueprints for maintaining architectural consistency and guiding new development.'
---

# Comprehensive Project Architecture Blueprint Generator

## Configuration Variables

- `PROJECT_TYPE` - Auto-detect | .NET | Java | React | Angular | Python | Ruby | Node.js | Other
- `ARCHITECTURE_PATTERN` - Auto-detect | Clean Architecture | Layered | MVVM | MVC | Hexagonal | Monolithic | Other
- `DIAGRAM_TYPE` - C4 | UML | Flow | Component | None
- `DETAIL_LEVEL` - High-level | Detailed | Comprehensive | Implementation-Ready
- `INCLUDES_CODE_EXAMPLES` - true | false
- `INCLUDES_IMPLEMENTATION_PATTERNS` - true | false
- `INCLUDES_DECISION_RECORDS` - true | false
- `FOCUS_ON_EXTENSIBILITY` - true | false

## Generated Prompt

Create a comprehensive `Project_Architecture_Blueprint.md` document that thoroughly analyzes the architectural patterns in the codebase to serve as a definitive reference for maintaining architectural consistency. Use the following approach:

### 1. Architecture Detection and Analysis

Analyze the project structure to identify all technology stacks and frameworks in use by examining:
- Project and configuration files
- Package dependencies and import statements
- Framework-specific patterns and conventions
- Build and deployment configurations

Determine the architectural pattern(s) by analyzing:
- Folder organization and namespacing
- Dependency flow and component boundaries
- Interface segregation and abstraction patterns
- Communication mechanisms between components

### 2. Architectural Overview

- Provide a clear, concise explanation of the overall architectural approach
- Document the guiding principles evident in the architectural choices
- Identify architectural boundaries and how they're enforced
- Note any hybrid architectural patterns or adaptations of standard patterns

### 3. Architecture Visualization

Create diagrams at multiple levels of abstraction:
- High-level architectural overview showing major subsystems
- Component interaction diagrams showing relationships and dependencies
- Data flow diagrams showing how information moves through the system
- Ensure diagrams accurately reflect the actual implementation

### 4. Core Architectural Components

For each architectural component discovered in the codebase document:

- **Purpose and Responsibility**: Primary function within the architecture, business domains or technical concerns addressed, boundaries and scope limitations
- **Internal Structure**: Organization of classes/modules, key abstractions and their implementations, design patterns utilized
- **Interaction Patterns**: How the component communicates with others, interfaces exposed and consumed, dependency injection patterns
- **Evolution Patterns**: How the component can be extended, variation points and plugin mechanisms

### 5. Architectural Layers and Dependencies

- Map the layer structure as implemented in the codebase
- Document the dependency rules between layers
- Identify abstraction mechanisms that enable layer separation
- Document dependency injection patterns used to maintain separation

### 6. Data Architecture

- Document domain model structure and organization
- Map entity relationships and aggregation patterns
- Identify data access patterns (repositories, data mappers, etc.)
- Document data transformation and mapping approaches
- Note caching strategies and implementations

### 7. Cross-Cutting Concerns Implementation

Document implementation patterns for:

- **Error Handling & Resilience**: Exception handling patterns, retry strategies, error reporting
- **Logging & Monitoring**: Instrumentation patterns, observability implementation
- **Validation**: Input validation strategies, business rule validation
- **Configuration Management**: Configuration source patterns, environment-specific strategies

### 8. Testing Architecture

- Document testing strategies aligned with the architecture
- Identify test boundary patterns (unit, integration, system)
- Map test doubles and mocking approaches
- Document test data strategies

### 9. Extension and Evolution Patterns

Provide guidance for extending the architecture:

- **Feature Addition Patterns**: How to add new features while preserving architectural integrity, where to place new components by type
- **Modification Patterns**: How to safely modify existing components, strategies for maintaining backward compatibility
- **Integration Patterns**: How to integrate new external systems, adapter implementation patterns

### 10. Blueprint for New Development

Create a clear architectural guide for implementing new features:

- **Development Workflow**: Starting points for different feature types, component creation sequence, integration steps
- **Implementation Templates**: Base class/interface templates for key components, standard file organization, dependency declaration patterns
- **Common Pitfalls**: Architecture violations to avoid, common architectural mistakes, testing blind spots

Include information about when this blueprint was generated and recommendations for keeping it updated as the architecture evolves.
