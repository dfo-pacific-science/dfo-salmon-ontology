## Description
Brief description of changes made.

## Type of Change
- [ ] Bug fix (non-breaking change which fixes an issue)
- [ ] New feature (non-breaking change which adds functionality)
- [ ] Breaking change (fix or feature that would cause existing functionality to not work as expected)
- [ ] Documentation update
- [ ] Refactoring (no functional changes)

## Related Issues
Fixes #(issue number)

## Checklist
- [ ] My code follows the project's style guidelines
- [ ] I have performed a self-review of my own code
- [ ] I have commented my code, particularly in hard-to-understand areas
- [ ] I have made corresponding changes to the documentation
- [ ] My changes generate no new warnings
- [ ] I have added tests that prove my fix is effective or that my feature works
- [ ] New and existing unit tests pass locally with my changes

## Ontology-Specific Checklist
- [ ] All new terms have labels and definitions
- [ ] All terms follow naming conventions (PascalCase for classes, lowerCamelCase for properties)
- [ ] A new property has a domain or range only if it is always true, also outside DFO (`docs/CONVENTIONS.md`, 2.3.2)
- [ ] Terms fit existing patterns (Measurement, Hierarchy, Event)
- [ ] No instance data added to `dfo-salmon.ttl`
- [ ] External alignments use valid IRIs
- [ ] ROBOT validation passes
- [ ] SHACL validation passes
- [ ] SPARQL tests updated (if applicable)
- [ ] Changelog updated
- [ ] The description names each changed check and each new exception, and no agent approves a term, a mapping or a check that it wrote (`AGENTS.md`, "Pull requests")

## Testing
Describe the tests you ran to verify your changes:
- [ ] `make term-kinds` (no IRI is two kinds of term)
- [ ] `make observed-target` (no class is both an observed value and a target or limit)
- [ ] ROBOT validation
- [ ] SHACL validation
- [ ] SPARQL competency question tests
- [ ] Manual testing with sample data

## Additional Notes
Add any additional notes or context about the changes.
