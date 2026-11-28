# American and Bermudan capability qualification (#120)

This is the source-bound engineering qualification of the American/Bermudan
capability delivered under Epic #107. It covers the delivered API, not every
finite input or every American model. It does not record an independent
reviewer's assessment, an owner's acceptance, a deployment SLA, a release or
a tag. Those decisions remain under #15, #16, #17 and Epic #27.

**Decision: qualified estimated-only engineering capability, with a proved
certified subset and the explicit limitations below.** No delivered estimate
inherits a European certificate. A refusal, unavailable output or unresolved
reference is reported as itself, never as a pass.

## Frozen identity

| Item | Identity |
| --- | --- |
| Qualified implementation | `feature/american-integration` head `4959ab4d1dff3c00f22a39bc5e0b92f1de2f6efc` (#148) |
| Qualification source | `1e3f37c863a9b3b03edb2cc0c0d5acd5d9a90d48`: adds the installed consumer, replay driver and controls; no `lib/` change |
| Library tree | `lib/` is identical at both commits; the retained #148 candidate binaries and the replayed binaries come from the same source |
| Toolchain | OCaml 5.3.0 Flambda (`ocaml-variants.5.3.0+options`), library `-O3`, C stubs `-O3 -ffp-contract=off -fno-fast-math` without tree vectorization; ocamlformat 0.27.0; Python 3.15.2 |
| Host | Apple M1 Pro, 10 cores, 16 GiB, macOS 27.2.1; shared developer host |
| Package | 0.3.0, unchanged; no dependency or lockfile change versus `main` |

The [evidence manifest](evidence/american-qualification/manifest.json) records
SHA-256 identities for every committed reference file the scorers and ordinary
tests read (American, cash, Bermudan, piecewise, Greek, inverse, certification
and terminal references). It also records the replayed binaries, the source
archive and the CI runs. References were **not** regenerated. Their
transitive provenance stays with the owning campaigns, for example QuantLib
`79f08f66bc7f42ab228f37d15ee0cb4f2d920e0c`, the pinned mpmath/Arb environments
and the quadrature/lattice adapters.

## Complete frozen corpus

[`scripts/qualify_american.py`](../scripts/qualify_american.py) runs every
frozen scorer setting with the qualification build. The settings are five
families × primary/loose criteria × initial/refined grids, plus the three
30-row inverse settings. It then requires complete runtime payloads to be
byte-identical to the retained #148 candidate outcomes. Scorers compare each
estimate with committed independent references. An unavailable result or an
unresolved reference is never counted as an accuracy pass.

The development and release profiles each reproduce the retained candidate
exactly, with zero mismatches:

| Family (rows) | Primary initial | Primary refined | Loose initial | Loose refined |
| --- | --- | --- | --- | --- |
| American (41) | 18 pass · 22 unavailable · 1 unresolved | 17 · 23 · 1 | 19 · 18 · 4 | 32 pass · 3 unavailable · 6 unresolved |
| Cash dividends (30) | 11 · 19 unavailable | 12 · 18 | 13 · 17 | 29 pass · 1 unavailable |
| Bermudan (32) | 14 · 18 unavailable | 16 · 16 | 18 · 14 | 26 pass · 5 reference too wide · 1 unavailable |
| Piecewise (40) | 14 · 26 unavailable | 14 · 26 | 17 · 23 | 36 pass · 4 reference too wide |
| Greeks (230 quantities) | 34 · 194 · 2 | 29 · 199 · 2 | 44 · 184 · 2 | 80 pass · 77 unavailable · 73 unresolved |

That is 572 price outcomes and 920 Greek rows. The inverse settings retain
26 accepted / 4 refused (initial, width 0.05, two expansions), 30/0 (refined)
and 30/0 (tight, width 0.005), with byte-identical logs. The loose criterion
is a separately frozen wider target (for American prices, 1% of max(S, K)).
Loose outputs do not establish the primary target, and a strict refusal is not
a scored failure.

The ordinary suite, run in both profiles, additionally executes:

- the 354-row certified-reduction corpus: 337 independent interval
  containments, 16 explicit unsupported refusals and one unresolved arithmetic
  refusal;
- the 80 terminal-cash cases (40 cases × American/Bermudan) in native and
  bytecode;
- the four negative-yield inverse contract checks;
- the default subset of each price/Greek campaign;
- all public controls, type-rejection witnesses and the European determinism
  digest.

The European digest is unchanged.

## Adversarial coverage

The table groups frozen rows by challenge. The counts are refined-grid
outcomes from the same replay; [the manifest](evidence/american-qualification/manifest.json)
names every row ID.

| Challenge | Rows | Loose refined | Primary refined |
| --- | ---: | --- | --- |
| Negative rates and yields (American, cash, Bermudan, piecewise sign changes) | 20 | 18 pass · 2 reference too wide | 7 pass · 13 unavailable |
| Two exercise boundaries (`negative-boundaries-{60,90,100,140}`, r < q < 0 puts) | 4 | 4 pass | 3 pass · 1 unavailable |
| Short maturity (`call-short`, `put-short`, Bermudan `put-short`, `short-irregular`) | 4 | 2 pass · 1 unavailable · 1 too wide | 4 unavailable |
| Zero or near-zero volatility (deterministic and low-vol rows) | 22 | 20 pass · 1 unresolved · 1 too wide | 16 pass · 6 unavailable |
| Sparse tails, moneyness, scaling, long/high volatility | 14 | 7 pass · 5 unresolved · 2 unavailable | 3 pass · 1 unresolved · 10 unavailable |
| Large dividends and joint cash sums | 6 | 5 pass · 1 unavailable (overflowing joint sum) | 4 pass · 2 unavailable |
| Coincident cash/exercise/coefficient events | 18 | 18 pass | 6 pass · 12 unavailable |

Refinement and resource exhaustion are exercised throughout: every unavailable
row carries a typed reason. On refined grids the primary criterion records
accuracy, arithmetic and nonconvergence failures. The loose criterion reduces
these to three American nonconvergences, one cash arithmetic refusal and one
Bermudan accuracy refusal. Greek refusals additionally name unqualified regimes,
for example a non-smooth stopping regime, an absorbing stock or zero strike, an
expiry parameter derivative, zero-volatility vega or a valuation cash jump. The
installed consumer below adds explicit step and workspace exhaustion,
cancellation and invalid-configuration controls.

### Retained unresolved rows and dispositions

These rows are **explicitly scoped out of every accuracy claim**. None of them
is evidence of model invalidity, and none was dropped.

| Rows | State at the qualified head | Disposition |
| --- | --- | --- |
| American `call-80`, `call-120`, `put-80`, `put-120`, `put-low-vol`, `probability-stress` | Loose refined estimates retain unresolved references; primary requests are refused (`probability-stress` is unresolved under both) | Estimated-only; reference resolution needs a stronger independent method |
| American `call-long-high-vol`, `put-long-high-vol`, `put-zero-rate-yield` | Typed nonconvergence (or residual roundoff) under both criteria | Unsupported at the configured resolution; never served as a price |
| Cash, primary criterion on loose refined outputs | 12 pass · 4 fail · 13 reference too wide · 1 unavailable (`unrepresentable-joint`) | Loose outputs are not primary-target evidence; strict failures are retained |
| Bermudan `put-irregular`, `put-dense`, `put-negative-rate`, `put-low-vol`, `cash-negative-rate` | Reference too wide under the loose criterion; refused under primary | Reference uncertainty is retained, not scored |
| Bermudan `put-short` | Runtime accuracy refusal under both criteria | Explicit unavailable |
| Piecewise `constant-redundant-splits`, `american-staggered`, `dense-bermudan-knots`, `short-irregular` | Reference too wide (loose); refused (primary) | Reference uncertainty is retained |
| Greek rows: 73 unresolved and 77 unavailable on loose refined (gamma 24, theta 23 and vega 19 unresolved) | As in the corpus table | Estimated-only; no continuum or differentiability guarantee |

Canonical-engine differences remain those recorded by their owners. Examples
are QuantLib Spot cash conventions and stock floors, coincident-payment
behavior and the date/endpoint exclusions. Excluded comparator rows stay
excluded and are not reclassified here.

## Assurance and availability

| Output | API | Assurance | Domain and explicit refusals |
| --- | --- | --- | --- |
| American/Bermudan price | `Early_exercise.Bsm.price`, `Piecewise.price`, `Batch.American`, `Planner.American` | **Estimated only**: empirical three-level refinement and arithmetic screens; the tolerance is a refinement target, not an error bound | Typed `Resource_limit`, `Cancelled`, `Arithmetic_unresolved`, `Unrepresentable`, `Nonconvergence`, `Accuracy_not_demonstrated` |
| Early-exercise premium | `?premium` diagnostic | Enclosed European comparison minus an estimated American price; no full-price bound | Cash requests report `Unavailable` (no model-matched cash-European comparison) |
| Exercise regions | `?exercise_regions` diagnostic | Estimated, with `Unresolved` regions | Diagnostic only |
| Certified price | `Bsm.Certified.price`, `Batch.American.Certified_price` | **Certified** finite value with outward error, accepted only within the explicit limit | Only constant coefficients with no cash: expiry, terminal-only American/Bermudan rights, and zero-yield calls with r ≥ 0. Every other case is refused with `Unsupported_capability` (`General_stopping` or `Cash_specification`, the latter even for an empty schedule) |
| Delta, gamma, vega, rho, theta | `greeks` (constant and piecewise) | **Estimated only**, with separate derivative and amplified-price diagnostics | Per-quantity `Greek_unavailable`, `Greek_failure`, `Greek_accuracy_not_demonstrated`; no certified Greek, higher Greek or bucketed risk |
| Implied volatility | `Implied_volatility.solve`, `Batch.American.Implied` | **Estimated interval**: endpoint indicators strictly bracket the quote; no exact-model containment, uniqueness or `Iv.Root` | No-cash calls/puts and liquidator cash calls; cash puts are refused (`Unsupported_cash_put`), as are piecewise inputs (distinct type); no-solution, non-identifiable, search-range, plateau, evaluation-limit and cancellation outcomes |

Coverage across call/put sides, continuous yield, cash dividends, Bermudan
schedules and piecewise rate/yield/volatility is the corpus above. Price
estimates and certificates remain different types throughout batches and
plans.

## Installed, cross-platform and mutation evidence

[`test/installed_american.ml`](../test/installed_american.ml) is a
public-package-only consumer. It covers:

- constant, negative-rate (two-boundary), short, zero- and near-zero-volatility,
  deep-tail, zero-spot and forward-start prices;
- cash, large-cash, zero-cash and valuation-date dividends;
- quarterly, coincident-cash and terminal-only Bermudan rights;
- piecewise curves;
- each certified reduction and refusal;
- all five Greeks and their perturbation prices;
- the inverse and its refusals;
- explicit resource, cancellation and admission failures;
- `Batch.American` mixed outputs, re-execution and limits;
- `Planner.American` rows, worker 1/2 identity, tile identity and the
  cancellation prefix.

It writes 117 records, with binary64 values as IEEE-754 words. The committed
[expected record](../test/installed_american.expected) is a replay/portability
control, **not** an accuracy reference.

- The ordinary suite checks the record in native and bytecode on Linux
  x86-64, Linux ARM64 and macOS ARM64 (PR #150 checks). Identical words across
  those platforms are the cross-platform reproducibility evidence for the
  exercised outcomes. Architectures outside those three platforms are not
  claimed.
- [`candidate_artifact.py`](../scripts/candidate_artifact.py) now builds a
  deterministic source archive, installs it into an isolated prefix, and
  requires both installed consumers to reproduce the record exactly, alongside
  the existing European/exchange contracts. At `1e3f37c` on the host above,
  this produced source archive SHA-256
  `48e97790e8bc31bb5d56f79c6f58ea3ce6af9579d305ec4fc5646c1c9d622e60`, matching
  native and bytecode American and 649-row exchange replays, and eleven
  installed notices identical to their sources.
- The full curated mutation catalog ran in its manual lane on `1e3f37c`
  ([run 46192070752](https://github.com/MorphIQ-Labs/morphiq-risk-ml/actions/runs/46192070752): clean baseline, 177 of 177 mutants killed as catalogued). Default PR CI is unchanged: five jobs and seven core
  mutants.

The first qualification commit (`85c534e`) is retained as a failed attempt in
the raw archive. Its development/release replays and local artifact passed,
and the development-profile record matched on Linux ARM64 and x86-64. Its
mutation-profile baseline failed on Linux: the new bytecode rule lacked the
stub-library path that every other bytecode test declares. `1e3f37c` adopts
the established rule. That is a test-harness defect with no numerical
consequence, and all local evidence above was re-executed at `1e3f37c`.

The three-platform source-artifact run is bound to an immutable commit on
`main`, so it follows the integration merge. Run `candidate.yml` on that merge
commit. Its result is recorded in the closing update for #120, not inferred
from this pre-merge evidence.

## Performance evidence

This qualification changes no runtime code and makes no new timing claim. The
retained, source-bound campaigns are authoritative for their scope:

- [workloads, workers and allocation](results-american-workloads.md) (245
  processes, including joined-worker allocation, first output and
  cancellation);
- [backend comparison](results-american-backends.md) (bounded native solving
  retained over LAPACK/OCaml alternatives);
- [native policy loops](results-american-native-policy.md);
- [enclosed exponential scratch](results-enclosure-exponential-scratch.md).

Material per-request cumulative allocation remains. Shared-host load is
recorded with each campaign. The cash-interpolation allocation candidate
(PR #149) was closed without merging after failing its predeclared latency
limits. No deployment latency or memory budget exists. #119 keeps its open
requirement to fix deployment requirements before any deployment acceptance
campaign (#17/#27).

## Compatibility

- **Additive public API:** `Morphiq_risk.Early_exercise`, `Batch.American` and
  `Planner.American`. New `Internal` modules (`Plan_encoding`,
  `American_residual`, `American_policy`) are unstable.
- **New foreign code:** `american_residual_stubs.c` and
  `american_policy_stubs.c`, with the same strict floating-point flags as the
  existing stub. Native and bytecode outcomes match.
- **Changed European behavior:** both European and American planners now reject
  overflowing total row counts even when no outputs are requested (#145, with
  before/after regressions). Shared enclosure allocation changes (#132, #148)
  keep European certified CHECK records, Fast kernels and the determinism
  digest unchanged.
- **Unchanged:** European served values, dependencies, the lockfile and the
  package version. Under [stability](stability.md), new models and quantities
  require a minor version increment in the next release; none is made here.

## Examples and reproduction

Runnable examples, all also part of the ordinary suite:
[`american_price.ml`](../examples/american_price.ml),
[`american_cash_price.ml`](../examples/american_cash_price.ml),
[`bermudan_price.ml`](../examples/bermudan_price.ml) and
[`american_batch.ml`](../examples/american_batch.ml).

```sh
dune build @install test/american_pricing.exe test/american_cash.exe \
  test/bermudan.exe test/american_piecewise.exe test/american_greeks.exe \
  test/american_iv.exe
python3 scripts/qualify_american.py --baseline RETAINED/qualification \
  --output NEW_DIRECTORY
python3 scripts/candidate_artifact.py --commit FULL_SHA --output NEW_DIRECTORY
```

`RETAINED` is the extracted `docs/evidence/american-remaining-allocation/exponential/raw.tar.gz`.
For the release profile, add `--profile release` to the build. Run the full
catalog with `dune exec scripts/mutation/mutation.exe` or `mutation-full.yml`.

## Pending obligations

- Three-platform immutable source-artifact validation on the `main` merge
  commit, with `candidate.yml`.
- Independent human numerical review (#15), representative-portfolio shadowing
  (#16), exact-candidate freeze and owner decisions (#17), and deployment
  requirements and acceptance (#27). The [review package](independent-review-package.md)
  and [acceptance handoff](acceptance-and-change-control.md) identify this
  candidate's scope for them.
- Resolution of the unresolved references and strict-target gaps above before
  any broader accuracy claim.
- Differentiated or one-sided Greek alternatives, which require a fresh
  derivation and independent kink/event evidence (#119); the full ALO text and
  reuse audit before any production ALO implementation.
