# Phase 14 — Module Architect (engine v2)

Turn the Module Architect design into running code in `gunk-engine`, one small
PR at a time. It fixes two reproducible failures: gunk finds no modules in its
own library/tool repo (false negative), and a high-fan-in `ThemeProvider` gets
surfaced as a standalone module (false positive). Principle: graphs discover
dependency pressure, AI discovers product boundaries, verification proves
extractability.

Ritual per task: watch it fail (`cd engine && bun run watch`), read the
post-mortem (`bun run trace`), make one small change, prove it
(`bun test` + `bun run eval` stay green), keep docs honest. Gotcha: editing a
survey/refine prompt invalidates the replay tapes, so re-record the affected
`engine/test/fixtures/*/recorded-trace.json`.

## Grounding

- [ ] T-14.0 — Baseline: capture today's behavior on three repo kinds
  Goal: write a short baseline of how today's engine behaves on a SaaS app, a library, and gunk itself, so every later task has a before/after.
  Why: you cannot feel progress without a measuring stick; this produces the evidence that motivates the phase.
  Prerequisites: none.
  Files:
    - docs/tasks/phase-14-baseline.md — captured funnels + notes (new)
  Commands:
    - cd engine && bun run watch
    - cd engine && bun run trace --gunk-home /tmp/p14
  Steps:
    - [ ] Pick three local repos: one SaaS/app, one library/SDK, and gunk itself.
    - [ ] For each, run the engine with --trace against a /tmp/p14 db + gunk-home. → `cd engine && bun run trace --gunk-home /tmp/p14`
    - [ ] Create the baseline doc and paste each funnel + summary into it. → docs/tasks/phase-14-baseline.md
    - [ ] Note per repo where the funnel collapses (survey? refine? gates?) and what was missed or wrongly surfaced. → docs/tasks/phase-14-baseline.md
  Done when:
    - [ ] phase-14-baseline.md has three funnels + a one-paragraph reading each
    - [ ] a CHANGELOG line is added under Unreleased / engine

- [ ] T-14.1 — Fixtures that define "done": library-positive + ThemeProvider-negative
  Goal: add two eval fixtures encoding the target — a small library/tooling repo that SHOULD yield modules, and an app whose ThemeProvider should NOT.
  Why: turns the phase goals into red tests; the foundation every later task is measured against.
  Prerequisites: T-14.0.
  Files:
    - engine/test/fixtures/library-tooling — scanner, manifest parser, redactor, shared types.ts kernel (new)
    - engine/test/fixtures/app-themeprovider — app where a ThemeProvider is imported by many unrelated features (new)
    - engine/src/eval/runEval.ts — register fixtures, quarantined floor of 0
    - engine/test/evalGate.test.ts — assert today's pipeline fails the library fixture
  Commands:
    - cd engine && bun test
    - cd engine && bun run eval
  Steps:
    - [ ] Author the two fixture trees mirroring existing fixtures.
    - [ ] expected.json: library expects >=3 modules; app expects the ThemeProvider absent from accepted modules.
    - [ ] Record tapes via one live run per fixture (--trace); copy trace.json to recorded-trace.json.
    - [ ] Register both quarantined; comment-link the tasks that raise the floor (T-14.2, T-14.6).
  Done when:
    - [ ] both fixtures + expected.json + tapes committed
    - [ ] eval registers them quarantined and CI is green
    - [ ] CHANGELOG + design doc note added

## Core fixes

- [ ] T-14.2 — High fan-in is suspicious, not attractive (seed suppression)
  Goal: present a high-fan-in file to the survey LLM as shared infrastructure so a cross-cutting ThemeProvider stops being proposed as a standalone module.
  Why: smallest change that fixes a real failure. The survey LLM picks seedFiles from the repo-map text, so this changes presentation + prompt, not a seeding if.
  Prerequisites: T-14.1.
  Files:
    - engine/src/analyze/graphClustering.ts — add classifyHighFanInFile
    - engine/src/ingest/repoMap.ts — relabel bridge_files to shared_infra_do_not_seed
    - engine/src/ingest/contextBuilder.ts — pass role through
    - engine/src/decompose/survey.ts — drop/qualify the cluster anchor; add a do-not-seed rubric line
    - engine/test/graphClustering.test.ts — node classification tests
  Commands:
    - cd engine && bun test
    - cd engine && bun run eval
  Steps:
    - [ ] Add classifyHighFanInFile using inboundEdges + the heuristic. → engine/src/analyze/graphClustering.ts
    - [ ] Thread the role into contextBuilder so the map separates do-not-seed from entrypoints. → engine/src/ingest/contextBuilder.ts
    - [ ] Relabel the bridge_files rendering in repoMap.ts. → engine/src/ingest/repoMap.ts
    - [ ] Edit the survey prompt (anchor list + new rubric line). → engine/src/decompose/survey.ts
    - [ ] Re-record every affected fixture tape, then run the gate. → engine/test/fixtures/*/recorded-trace.json, `cd engine && bun test && bun run eval`
  Done when:
    - [ ] ThemeProvider node (inbound >=5, no route) classifies as shared_infrastructure
    - [ ] app-themeprovider yields 0 accepted modules owning the ThemeProvider (floor enforced)
    - [ ] no SaaS fixture regression; tapes re-recorded
    - [ ] CHANGELOG + design doc annotated

- [ ] T-14.3 — Dependency resolution classification (advisory)
  Goal: replace the binary "self-contained or reject" verdict with a per-dependency DependencyResolution recorded in the trace (advisory — the gate stays lenient this task).
  Why: a good capability may depend on shared types/store/logging; that should inform a boundary plan, not auto-kill it.
  Prerequisites: T-14.2.
  Files:
    - engine/src/decompose/selfContainment.ts — emit DependencyResolution[] per dangling import
    - engine/src/models.ts — the DependencyResolution type
    - engine/src/trace/trace.ts — record under verification.selfContainment[]
    - engine/test/selfContainment.test.ts — classifier tests
  Commands:
    - cd engine && bun test
  Steps:
    - [ ] Add the discriminated-union type and a classifier using graph + manifest evidence.
    - [ ] Record resolutions in the trace; do NOT change accept/reject yet.
    - [ ] Surface labels in bun run trace.
  Done when:
    - [ ] a symbolExtractor-style file importing a broad models.ts yields generate_local_type, not reject
    - [ ] a store import yields adapter_port
    - [ ] trace shows resolutions; CHANGELOG + design doc §9 updated

## Recall (fix the gunk blind spot)

- [ ] T-14.4 — Repo-kind classifier
  Goal: add a deterministic + LLM-assisted classifier that labels a repo before discovery (saas_app, library, cli_tool, compiler_or_analyzer, …).
  Why: the rubric must change before discovery; this is the lever that fixes the gunk blind spot.
  Prerequisites: T-14.1.
  Files:
    - engine/src/analyze/repoKind.ts — classifier from manifests, entrypoints, routes, dependency mix, naming (new)
    - engine/src/decompose/pipeline.ts — run after fingerprints; pass label into survey; record in trace
    - engine/test/repoKind.test.ts — evidence-based classification tests (new)
  Commands:
    - cd engine && bun test
  Steps:
    - [ ] Implement evidence-based scoring with an LLM tiebreak for ambiguous repos.
    - [ ] Thread repoKind into the survey context and the trace.
  Done when:
    - [ ] gunk-like evidence classifies as cli_tool/compiler_or_analyzer/library
    - [ ] Express+Stripe classifies as saas_app/backend_service
    - [ ] trace shows repo kind; CHANGELOG + design doc §4 updated

- [ ] T-14.5 — Capability ontology registry (soft priors)
  Goal: add a configurable registry of CapabilityShapes that contributes weighted evidence to candidates — never an allow-list.
  Why: the recall fix for non-SaaS repos, with the guardrail that matching a shape adds evidence and not matching never rejects.
  Prerequisites: T-14.4.
  Files:
    - engine/src/analyze/capabilityOntology.ts — CapabilityShape, scoreOntologyPrior(), matchShapes() (new)
    - engine/src/analyze/capabilityLexicon.ts — keep dependency->label hints under the ontology
    - engine/test/capabilityOntology.test.ts — matching-as-evidence tests (new)
  Commands:
    - cd engine && bun test
  Steps:
    - [ ] Encode the shapes as data (id, labels, repoKinds, signals, common APIs, boundary recipe, examples).
    - [ ] Expose matching as evidence with strength, never a boolean gate.
    - [ ] Include three-level CapabilityRecognition so unmatched-but-cohesive candidates survive.
  Done when:
    - [ ] an extractSymbols-named file matches symbol_extractor with positive strength
    - [ ] a capability matching no shape still scores > 0 (proves it is not a gate)
    - [ ] CHANGELOG + design doc §12 marked implemented

- [ ] T-14.6 — Repo-kind- and ontology-aware survey/refine prompts
  Goal: rewrite survey and refine prompts to be repo-kind-specific, present the ontology as examples not constraints, and let refine propose a boundary transformation rather than only accept/reject.
  Why: the prompt is where the SaaS bias actually lives; this is the task that should make the library-tooling fixture produce modules.
  Prerequisites: T-14.4, T-14.5.
  Files:
    - engine/src/decompose/survey.ts — repo-kind rubric + "examples, not exhaustive" wording
    - engine/src/decompose/refiner.ts — third option: reject / accept / propose boundary transformation
    - engine/test/decompose.test.ts — prompt + floor assertions
  Commands:
    - cd engine && bun test
    - cd engine && bun run eval
  Steps:
    - [ ] Update the two system prompts (keep them deterministic, temperature 0).
    - [ ] Re-record ALL fixture tapes and verify the eval gate.
    - [ ] Raise the library-tooling fixture floor to its expected.json target.
  Done when:
    - [ ] survey prompt contains the "examples, not constraints" clause + repo-kind rubric
    - [ ] library-tooling meets its module floor (scanner/manifest parser/redactor accepted)
    - [ ] existing SaaS fixtures hold; tapes re-recorded; design doc §23 updated

## Scoring and gate

- [ ] T-14.7 — Dual scoring: capability value vs extractability
  Goal: score candidates on independent axes (capabilityValue, extractability, cohesion, publicApiClarity, couplingRisk, testability, reusePotential, falsePositiveRisk) instead of conflating "easy to extract" with "real capability."
  Why: prevents easy-but-trivial files from beating valuable-but-coupled modules.
  Prerequisites: T-14.5.
  Files:
    - engine/src/decompose/moduleScore.ts — the score vector + computation (new)
    - engine/src/decompose/qualityGate.ts — consume the scores
    - engine/test/moduleScore.test.ts — per-axis assertions (new)
  Commands:
    - cd engine && bun test
  Steps:
    - [ ] Define the score vector and its computation from graph + ontology evidence.
    - [ ] Feed scores into the quality gate and record them in the trace.
  Done when:
    - [ ] secretRedactor-like scores high value + high extractability
    - [ ] cross-cutting provider scores low value + high falsePositiveRisk
    - [ ] scores recorded in trace; CHANGELOG + design doc §16 updated

- [ ] T-14.8 — "Can be productized" gate
  Goal: replace binary reject reasons with an architectural gate: clear purpose -> stable contract -> coherent behavior -> boundary synthesizable -> (later) verification proof.
  Why: the gate must judge productizability, not pre-existing cleanliness.
  Prerequisites: T-14.3, T-14.7.
  Files:
    - engine/src/decompose/qualityGate.ts — new decision flow using scores (T-14.7) + dependency resolutions (T-14.3)
    - engine/test/decompose.test.ts — gate decision tests
  Commands:
    - cd engine && bun test
    - cd engine && bun run eval
  Steps:
    - [ ] Implement the new decision flow over scores + dependency resolutions.
    - [ ] Keep all existing fixtures green.
  Done when:
    - [ ] a coupled-but-valuable capability with a synthesizable boundary is accepted/needsApproval, not rejected
    - [ ] a random folder with no clear purpose is rejected
    - [ ] all fixtures hold; CHANGELOG + design doc §17 updated

## Creation (sketch — detail later)

- [ ] T-14.9 — Boundary synthesis service (semantic slicing)
  Goal: replace BFS-closure boundaries with a nucleus-first solver that classifies every dependency into a resolution and emits a BoundaryPlan.
  Why: a correct boundary is the deliverable; the advisory classification from T-14.3 becomes load-bearing here.
  Prerequisites: T-14.8.
  Notes: larger than one PR — split into (a) capability nucleus extraction, (b) the weighted boundary solver, (c) shared-kernel/type extraction, (d) port/adapter generation. Detail into T-14.9.1..T-14.9.4 once T-14.8 merges.
  Steps:
    - [ ] After T-14.8 merges, split this into T-14.9.1..T-14.9.4 and detail each.

- [ ] T-14.10 — Materialization + verification loop
  Goal: generate real module packages (facade, README, tests, migration patch) and prove them with a scratch compile/test/behavioral-comparison loop, feeding failures back into boundary synthesis.
  Why: extractability is only proven by building and running the module.
  Prerequisites: T-14.9.
  Files:
    - engine/src/extract/buildVerify.ts — make verification gate-enforcing for accepted
  Notes: split into (a) scratch workspace + typecheck, (b) generated tests, (c) behavioral comparison, (d) the boundary iteration loop. Detail after T-14.9.
  Steps:
    - [ ] After T-14.9, split this into sub-tasks (a)–(d) and detail each.
