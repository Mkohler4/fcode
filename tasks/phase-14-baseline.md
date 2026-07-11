# Phase 14 — Baseline funnels (T-14.0)

Capture the "before" snapshot for the Module Architect phase: how today's
engine behaves on three kinds of repo, so the later fixes (T-14.2 … T-14.8) are
measurable instead of vibes. Read every funnel as
`files → edges → hypotheses → modules → accepted`; where it collapses to 0 is
where the engine gives up.

## Setup

- [ ] Get the engine trace tooling running locally
  In `gunk/engine`, confirm you can run a full trace and digest it:
  `bun run src/index.ts <REPO> --provider openai --model gpt-4.1-mini --db /tmp/p14.db --gunk-home /tmp/p14 --json --trace`,
  then `bun run trace --gunk-home /tmp/p14`. You need this working before any
  baseline can be captured, since every task below depends on producing the
  one-screen funnel.

## Capture baselines

- [ ] Capture the SaaS / app funnel and write its reading
  Pick a SaaS-style app repo, run the engine against it with `--trace`, and
  paste the full funnel plus SURVEY / REFINE / QUALITY GATES / RESULT /
  WARNINGS into section 1 of the baseline doc. Then write one paragraph:
  where does the funnel collapse, which real capabilities were missed, and
  which non-capability got wrongly surfaced — this is where we expect the
  ThemeProvider-style false positive (a cross-cutting file surfaced only
  because everything imports it).

- [ ] Capture the library / SDK funnel and write its reading
  Run the engine against a library/SDK repo and record the funnel in section 2.
  Expect poor recall here: tooling/library capabilities (scanners, parsers,
  redactors, extractors) tend to be rejected as "utilities" or "no surface."
  Name the capabilities that should have been found but were not.

- [ ] Capture the gunk/engine funnel and write its reading
  Run the engine against `/Users/markkohler/Documents/new-idea/gunk/engine`,
  the canonical library/tool case this phase exists to fix, and record it in
  section 3. This is the headline false negative: expect hypotheses to survive
  survey but die at the quality gate (self-containment / lowCohesion /
  missingSurface) for 0 accepted. List the real capabilities the engine should
  have found in itself (Repo Scanner, Symbol Extractor, Import Resolver,
  Capability Fingerprinter, Trace Digest, Secret Redactor) and which gate
  reason killed each. Cite the earlier Swift-app run (accepted 0 · rejected 16)
  as the same false negative on the app side.

## Synthesis

- [ ] Fill the cross-repo comparison table
  Populate the measuring-stick table with files / edges / hypotheses / modules
  / accepted and the "collapses at" column for all three repo kinds, so the
  before/after is a single glance.

- [ ] Write the one-paragraph gap summary
  Tie it together: the SaaS app surfaces a cross-cutting file it shouldn't
  (false positive) while the library and gunk itself surface nothing they
  should (false negatives), both stemming from a SaaS-feature-shaped rubric
  plus a "surface" proxy that rejects utilities. Frame this as the "before"
  that T-14.2 (seed suppression) and T-14.4–T-14.6 (repo-kind + ontology-aware
  prompts) will fix.
