# Lean — Architect Rules

Lean's type system can state almost any invariant, and the kernel checks every proof of it — but only for the declarations that do not opt out. The escape hatches (`sorry`, `axiom`, `native_decide`, `partial`, `unsafe`, `implemented_by`/`@[extern]`, `!`-accessors, `autoImplicit`) are listed in the [Type Safety Policy](toolchain.md#type-safety-policy); a design is complete only when it builds with `lake build --wfail` under the [Lakefile Baseline](init.md#lakefile-baseline) and its public theorems pass the axiom audit. Design against the pinned toolchain: no tactic, lemma, or API that `#check` does not find in it ([Project Facts](toolchain.md#project-facts)). In a formal package (`trace.yaml` next to the lakefile) the `lean-verify` skill decides the layout and the levels; these rules only shape the Lean inside it.

## Type-Level Toolkit

| Invariant | Lean construct |
|-----------|----------------|
| Distinct ids with no invariant of their own (`UserId` vs `OrderId`) | One-field `structure` (`structure UserId where val : String deriving DecidableEq, Hashable, Repr`); never an `abbrev`, which unfolds to the raw type |
| Domain value with a checkable invariant (bounded number, non-empty name) | `structure` with a proof field (`val : Nat`, `le_100 : val ≤ 100`) or a subtype `{n : Nat // n ≤ 100}`; the checking constructor returns `Option` or `Except` and passes the proof it obtained from `if h : ...` |
| Domain value whose invariant is a parser's verdict (email, URL) | `structure` with `private mk ::`: outside its file, `⟨...⟩`, `{ ... }`, and `.mk` are rejected, so the parser is the only way in |
| Closed set of alternatives | `inductive` matched exhaustively; the elaborator rejects a missing case (`Missing cases:`), so no wildcard arm stands in for a constructor |
| Index or size known to be in range | `Fin n`, `Vector α n`, or an index with a bound proof in scope (`xs[i]` with `h : i < xs.size`) |
| State-machine correctness | Typestate by index: `structure Message (stage : Stage)`, transitions typed `Message .draft → IO (Message .sent)`; passing a sent message does not elaborate |
| Data whose shape depends on a value | Inductive family (`inductive Vec (α : Type) : Nat → Type`); `Vec.head : Vec α (n + 1) → α` needs neither `Option` nor a panic |
| Capability many types provide | `class` with its laws as fields or as a separate `Lawful…` class; instances derived where possible |
| Behaviour chosen by the caller | Explicit argument or structure parameter; an instance only when it is canonical for the type (one sensible instance) |
| Instance that is not canonical | `local instance` or `scoped instance` in a namespace the caller opens; never a global instance that competes with the canonical one |
| Optional value | `Option α`; never a sentinel (`0`, `""`, `default`) |
| Recoverable failure | `Except ε α` with `ε` an `inductive` error type; `ExceptT ε IO α` in effectful code |
| Wire data of known shape | Wire `structure` with `deriving Lean.FromJson, Lean.ToJson`, then the checking constructor of the domain type ([Type Safety Policy](toolchain.md#type-safety-policy)) |

```lean
/-!
# Billing

Payment states and the email addresses they notify.
-/

namespace Billing

/-- Reasons a raw string is not an accepted email address. -/
inductive EmailError where
  /-- Longer than `Email.maxLength` characters. -/
  | tooLong (length : Nat)
  /-- No `@` separates the local part from the domain. -/
  | missingAt
  deriving Repr, DecidableEq

/-- An address that passed `Email.parse`; no other file can build one. -/
structure Email where
  private mk ::
  /-- The normalized address. -/
  addr : String
  deriving Repr, DecidableEq, Hashable

/-- The longest address accepted, in characters. -/
def Email.maxLength : Nat := 254

/-- Parses `raw`; the only way to obtain an `Email`. -/
def Email.parse (raw : String) : Except EmailError Email :=
  if raw.length > Email.maxLength then .error (.tooLong raw.length)
  else if raw.contains '@' then .ok ⟨raw⟩
  else .error .missingAt

/-- A percentage; the bound travels with the value. -/
structure Percent where
  /-- The value, at most 100. -/
  val : Nat
  /-- Proof of the bound. -/
  le_100 : val ≤ 100

/-- `some` exactly when `n ≤ 100`. -/
def Percent.ofNat? (n : Nat) : Option Percent :=
  if h : n ≤ 100 then some ⟨n, h⟩ else none

/-- The closed set of payment states. -/
inductive PaymentState where
  /-- Not yet confirmed. -/
  | pending
  /-- Confirmed, with its receipt. -/
  | paid (receipt : String)
  deriving Repr, DecidableEq

/-- The text shown for a state. -/
def PaymentState.label : PaymentState → String
  | .pending => "Awaiting payment"
  | .paid receipt => s!"Paid ({receipt})"

end Billing
```

A new constructor of `PaymentState` fails elaboration at every match that lists the constructors, until it is handled. `private mk ::` keeps the constructor in this file while the field projection `Email.addr` stays public. `Percent` carries its proof, so code that receives one never re-checks the bound, and theorems about it can use `le_100`. External data is decoded into a wire structure and handed to the checking constructor; no `isValid` function on a built value.

Typestate and inductive families:

```lean
/-- Lifecycle of a message. -/
inductive Stage where
  /-- Not sent yet. -/
  | draft
  /-- Accepted by the transport. -/
  | sent
  deriving DecidableEq, Repr

/-- A message whose stage is part of its type. -/
structure Message (stage : Stage) where
  /-- Recipient. -/
  to : Email
  /-- Body text. -/
  body : String

/-- Sends a draft; a sent message cannot be passed here. -/
def Message.send (m : Message .draft) : IO (Message .sent) :=
  pure { to := m.to, body := m.body }

/-- Lists whose length is part of the type. -/
inductive Vec (α : Type) : Nat → Type where
  /-- Empty. -/
  | nil : Vec α 0
  /-- Cons. -/
  | cons {n : Nat} : α → Vec α n → Vec α (n + 1)

/-- The head of a non-empty vector; no `Option`, no panic. -/
def Vec.head {α : Type} {n : Nat} : Vec α (n + 1) → α
  | .cons a _ => a
```

Use indices where the index is cheap to compute and stable; an index that callers must prove equalities about (`Vec α (n + m)` vs `Vec α (m + n)`) moves work into every caller — prefer `Vector α n` from core, which already has the lemmas.

Failure model: pick per module and document it.

- **`Option`** when absence is the only failure and callers need no reason.
- **`Except ε`** with an `inductive ε` whose constructors carry the data a caller acts on; one error type per module boundary, translated at the boundary.
- **`IO` errors** (`IO.userError`, `throw`) only at the program edge; `main` maps them to a message and an exit code.
- **Proof obligations instead of failures**: when the caller can always establish the precondition, take a proof argument (`(h : i < xs.size)`) rather than returning `Option`.
- `panic!` only for states a correct program cannot reach, never for input — it continues with `default` in compiled code ([Type Safety Policy](toolchain.md#type-safety-policy)).

## API Naming

Lean core and Mathlib share one convention; follow it so `exact?`, `simp?`, and readers find your names.

- **Types, structures, classes, inductives, and `Prop`-valued definitions**: `UpperCamelCase` (`Email`, `PaymentState`, `IsSorted`); namespaces too (`Billing`).
- **Functions and other terms**: `lowerCamelCase` (`parse`, `toList`, `maxLength`), placed in the namespace of the type they act on so dot notation works (`Email.parse`, `e.addr`).
- **Theorems**: `snake_case` built from the statement, in the namespace of the head symbol: `List.length_append` for `(as ++ bs).length = as.length + bs.length`, `Nat.succ_le_of_lt` for `n < m → n.succ ≤ m`. `_of_` introduces a hypothesis, `_iff_` an equivalence, `_left`/`_right` the side; a `lowerCamelCase` name inside a theorem name keeps its case (`Email.parse_eq_ok_iff`).
- **Variants**: `?` suffix for an `Option`-returning version (`ofNat?`), `!` for a panicking one (avoid in domain code), `'` for a close variant of an existing lemma — rename it once it is public API.
- **Predicates** read as properties (`IsValid`, `Sorted`); their `Decidable` instance makes them usable in `if`.
- **Instances** are named when other code refers to them (`instance instLawfulBEqEmail : ...`); auto-generated names are not API.
- Acronyms are words: `HttpClient`, `parseUrl`.

## Scale-Appropriate Layout

| Scale | Package strategy | Type complexity |
|-------|------------------|-----------------|
| MVP/Prototype | One package, one `lean_lib` (plus `lean_exe` for a program) | One-field structures for ids, `Except` with an error inductive |
| Small | One package, library plus a test library as `testDriver` | + Private constructors, structures with proof fields, exhaustive inductives |
| Medium | One package, several namespaces mirroring module paths, the module system on | + Typestate by index, theorems about the core functions, lawful instances |
| Large | Several packages as Lake path or Git dependencies, a published library with toolchain tags | Full specification as theorems; `simp` sets and the public lemma surface treated as API |

**MVP / Small**:
```
my-project/
├── lakefile.toml
├── lake-manifest.json
├── lean-toolchain
├── MyProject.lean            # library root: imports every module below
├── MyProject/{Basic, Parse, Billing}.lean
├── MyProjectTest/{Parse, Billing}.lean   # #guard_msgs / #guard checks (testDriver)
└── Main.lean                 # lean_exe root: argument parsing and IO only
```

**Medium / Large**:
```
my-project/
├── lakefile.toml             # requires ./core and ./cli as path dependencies, or separate repos
├── lean-toolchain            # one toolchain for every package
├── core/{lakefile.toml, Core.lean, Core/...}   # domain and theorems; no IO
├── cli/{lakefile.toml, Main.lean, Cli/...}     # IO edge
├── .local/handoff/
└── docs/
```

Module `MyProject/Billing/Email.lean` declares into `namespace MyProject.Billing` (or `MyProject.Billing.Email` for a type of that name): the path and the namespace match, so a reader finds a declaration from its name. A library root module imports its submodules and holds no declarations. Split into packages only when parts release or depend on different dependencies independently; a package boundary costs a lakefile, a manifest, and toolchain coordination.

## Workspace and Package Conventions

Defaults — follow the project's existing convention when one exists:

1. **One toolchain**: every package in the workspace builds with the root `lean-toolchain` (a dependency's own file is ignored), so pin each dependency to the tag made for that release.
2. **Dependency direction**: the domain and its theorems import no `IO` modules; the executable imports the domain; FFI bindings live in their own module that only the edge imports.
3. **Pinned dependencies**: `rev` is a tag or commit, never a moving branch, in a released package; `lake-manifest.json` is committed ([Project Facts](toolchain.md#project-facts)).
4. **Imports are explicit and minimal**: import the module that defines what you use, never `import Mathlib` in a library (it pulls the whole library into every importer's build); on a module-system package `lake shake` reports unused imports after a full `lake build`.
5. **Options in the lakefile, not in files**: `leanOptions` of the [Lakefile Baseline](init.md#lakefile-baseline) apply to every module; a file-level `set_option` that loosens them is a finding.
6. **Mathlib mode**: keep Mathlib's `rev` on the tag matching `lean-toolchain`; design against Mathlib's naming and `simp`-normal forms, since a lemma that fights them is rewritten away.

## Public API Surface

- **Visibility**: without the module system every non-`private` declaration of a file is public and its body is visible to importers. `private` hides a declaration (or a constructor, `private mk ::`) outside its file; `protected` keeps a name out of `open` (`Email.toString` stays `Email.toString`, so it does not shadow the global `toString`).
- **Module system**: a file that starts with `module` makes its declarations private by default. `public def` exports the signature only — a `module` importer cannot unfold it (`rfl` and `decide` fail on it); `@[expose] public def` exports the body as well. Expose a body only when callers must compute with it or prove by unfolding; an unexposed body can change without breaking them. A `module` cannot import a non-`module` file, so a package migrates bottom-up; Mathlib requires the module system and warns when a non-`module` file imports it.
- **Theorems are API**: the statement and the name of every public theorem, and which lemmas carry `@[simp]`, are part of the interface. Changing a `simp` lemma's direction or removing `@[simp]` breaks downstream proofs as surely as a signature change.
- **Definitions are API through their unfolding**: callers that prove things by `rfl`, `unfold`, or `simp [f]` depend on the body. State the characterising lemmas (`f_nil`, `f_cons`, or `f.eq_def`) and keep proofs downstream on them, so the body can change.
- **Instances are global**: a new global instance changes elaboration for every importer; publish only canonical, lawful instances.
- **Breaking changes**: removing or renaming a public declaration, changing a statement or signature, adding a constructor to a public inductive (every exhaustive match outside breaks), adding a field without a default to a public structure, changing `@[simp]` or `@[expose]`, bumping `lean-toolchain`.
- **Deprecation**: `@[deprecated newName (since := "YYYY-MM-DD")]` on the old name, kept for at least one release; the warning tells callers the replacement ([Documentation Conventions](toolchain.md#documentation-conventions)).
- A library has no `initialize` side effects, reads no environment variables, and prints nothing; configuration is an argument.

## Runtime Targets

- `lean_exe` targets compile through C with the toolchain's bundled `clang`; the binary links the Lean runtime. Build on the platform you ship to — do not assume cross-compilation works.
- The pinned toolchain is the runtime: a Lean upgrade changes the compiler and runtime together, so it is a release of its own.
- `def main : IO Unit` or `def main (args : List String) : IO UInt32`; the exit code comes from the `UInt32` or `IO.Process.exit`. Argument parsing and `IO` live in `Main.lean` and the edge modules only.
- FFI: `@[extern "c_symbol"] opaque f : ...` binds a C function; `@[export sym]` exposes a Lean function to C. The C side is built by a custom `target` and linked with `moreLinkObjs`/`moreLinkLibs` (`extern_lib` is deprecated) — `lakefile.lean` only. Each binding has the reference behaviour as a Lean definition and a test that compares the two ([Type Safety Policy](toolchain.md#type-safety-policy)).
- `supportInterpreter = true` only for executables that elaborate Lean at runtime (tools built on the Lean frontend); it grows the binary.
- Global state through `initialize ref : IO.Ref α ← IO.mkRef init` is process-wide and runs at start-up; prefer passing state explicitly.

## Concurrency Patterns

| Pattern | Use Case | Primitive |
|---------|----------|-----------|
| Pure parallel computation | Independent CPU work | `Task.spawn fun _ => ...` and `Task.get` |
| Effectful background job, joined later | Parallel `IO` | `IO.asTask act` → `Task (Except IO.Error α)`, then `IO.wait`; the error is in the result — read it |
| First of several | Racing replicas, timeouts | `IO.waitAny` on tasks, then `IO.cancel` the rest |
| Structured async I/O | Servers, sockets, timers | `Std.Async`: `Async` actions, `Async.concurrently`, `Async.concurrentlyAll`, `Async.race`, `background`; run from `IO` with `.block` |
| Cancellation | Long loops in tasks | `IO.checkCanceled` polled in the loop; `Std.Async.ContextAsync` carries a cancellation context |
| Shared mutable state | Caches, counters | `IO.Ref` owned by one task, or `Std.Mutex` (`import Std.Sync.Mutex`) around it; never a global ref written from several tasks without a lock |

Every task has an owner that waits for it; the exception of a task nobody waits for is lost. Bound the number of tasks over user-sized input. Pure code needs no locks: parallelism over immutable data is safe, and `Array` updates stay in place only while the array is unshared ([performance.md](performance.md)).

## Checklist Additions

- [ ] Mode decided (core, Mathlib, formal package) and the toolchain pin agreed; dependencies pinned to tags for that toolchain
- [ ] Lakefile baseline adopted (`autoImplicit` off, `linter.missingDocs`, `--wfail`, test and lint drivers)
- [ ] Trust boundaries identified, each parsing into a wire structure and a checking constructor
- [ ] Invariants in types: private constructors, proof fields or subtypes, `Fin`/`Vector`, exhaustive inductives
- [ ] Failure model (`Option`, `Except` with an error inductive, proof arguments) chosen per module
- [ ] Public surface minimal: `private`/`protected`, or the module system with `@[expose]` only where callers unfold
- [ ] Theorems that state the guarantees named, and their axioms limited to `propext`, `Classical.choice`, `Quot.sound`
- [ ] `IO`, FFI, and `partial` confined to the edge modules; every task has an owner
- [ ] Libraries and bindings give post-quantum key establishment and signatures where the design uses them ([toolchain.md](toolchain.md#post-quantum-cryptography))

## Tools

Beyond `toolchain.md` (build, test, lint, axiom audit):

```bash
rg -n '^(public )?import ' --glob '*.lean' <Lib>/              # import graph by hand (core mode)
lake exe graph                                                   # import graph (Mathlib mode; importGraph is a Mathlib dependency)
lake shake --explain                                             # which constants need each import (module-system packages, after lake build)
lake lean .local/Check.lean                                      # #check / #print / #print axioms on the designed API
```

## Anti-Patterns

- `String` or `Nat` as an id; an `abbrev` used as if it made a new type
- A structure with an invariant and a public constructor; an `isValid` function callers must remember
- `Option`, a sentinel, or `default` where a proof argument or a typed error says more; `String` as an error type
- A wildcard match arm in place of the constructors it covers; an `other : String → T` catch-all constructor
- `partial def` in the domain; a function that is total only because of `!`-accessors
- A non-canonical global instance; a hand-written `BEq`/`Hashable` that is not lawful
- `import Mathlib` in a library; a library module that imports `IO` edges
- Exposing every body (`@[expose]` on all of them) or none of the characterising lemmas
- A `@[simp]` lemma that rewrites toward a more complex form or loops
- Global `initialize` refs used as configuration; `IO.asTask` results nobody waits for
