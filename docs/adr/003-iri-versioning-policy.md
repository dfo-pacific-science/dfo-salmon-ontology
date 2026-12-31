# ADR-003: IRI and Versioning Policy

**Date:** 2025-01-07  
**Status:** Accepted  
**Context:** Need for stable, persistent identifiers and clear versioning strategy.

## Decision

We will use:

- **Base IRI**: `https://w3id.org/gcdfo/salmon#`
- **Versioning**: Semantic versioning with `owl:versionInfo` and `owl:versionIRI`
- **Dereferenceability**: W3ID redirects resolve version IRIs to immutable GitHub Pages snapshots (an immutable snapshot is a versioned copy that never changes)
- **Stability**: No breaking changes to existing IRIs
- **Between releases** (added 2026-12-24): `owl:versionInfo` is the next version with `-dev`, a Semantic Versioning pre-release, and there is no `owl:versionIRI`, because a version IRI resolves to an immutable snapshot and `docs/gcdfo.ttl` on `main` is not one
- **Order** (added 2026-12-25): a new version is higher than every version in `docs/releases/`. That includes `0.0.999`, an abandoned numbering of January 2026 that stays published, so the release after `0.0.9` is `0.1.0`. Its `owl:priorVersion` is `0.0.9`, the release before it in time

## Rationale

1. **Persistence**: W3ID provides stable, resolvable identifiers
2. **Versioning**: Clear versioning enables proper dependency management
3. **Stability**: Prevents breaking changes for existing users
4. **Standards Compliance**: Follows OBO Foundry and W3C best practices

## Alternatives Considered

1. **GitHub-based IRIs**: Using GitHub raw URLs as identifiers
   - **Rejected**: GitHub URLs can change with repository moves, less stable than W3ID
   
2. **Local IRIs**: Using local identifiers without resolvable URLs
   - **Rejected**: Would prevent external systems from resolving and understanding our terms
   
3. **DOI-based IRIs**: Using Digital Object Identifiers for versioning
   - **Rejected**: DOIs are better for publications than ontology terms; W3ID is more appropriate for semantic web resources
   
4. **No Versioning**: Using only base IRIs without version information
   - **Rejected**: Would make it impossible to track changes and maintain backward compatibility

## Consequences

**Positive:**

- Stable identifiers for long-term use
- Clear versioning enables proper dependency management
- W3ID provides reliable resolution
- Follows established community practices

**Negative:**

- Requires careful management of versioning
- W3ID setup and maintenance overhead
- Need to maintain backward compatibility

## Implementation

- Base IRI: `https://w3id.org/gcdfo/salmon#`
- Version IRIs: `https://w3id.org/gcdfo/salmon/0.0.9` (example)
- GitHub releases with semantic versioning
- W3ID redirect configuration for stable resolution (content negotiation means serving HTML vs RDF based on the HTTP `Accept` header)
- GitHub Pages release snapshots at `https://dfo-pacific-science.github.io/dfo-salmon-ontology/releases/<version>/`
