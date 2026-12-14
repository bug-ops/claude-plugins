#!/usr/bin/env python3
"""Traceability, approval, and audit logic of the lean-verify gate.

check-gate.sh runs Lake and Lean; this script decides what their output means. Only `audit`
writes proof events and only `approve` records a human decision: agents never write either.

Subcommands:
  check        validate trace.yaml, requirement links, declarations, imports, and events
  hash         print the statements digest (model and Spec files)
  fingerprint  print the inputs digest a gate event is bound to
  touched      read paths on stdin, print the traced requirements whose modules they touch
  gate-file    print the Lean file the gate compiles (type checks and #print axioms)
  audit        interpret a gate run, print the verdict, emit proof_checked or proof_failed
  approve      record a human statements_approved or statements_rejected event
  event        record an agent event (formal_candidates_marked, formal_model_drafted, ...)
"""

from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from dataclasses import dataclass, field
from pathlib import Path

LEVELS = ("L0", "L1", "L2")
KINDS = ("invariant", "policy", "algorithm")
AXIOM_WHITELIST = frozenset({"propext", "Classical.choice", "Quot.sound"})
NATIVE_AXIOMS = frozenset({"Lean.ofReduceBool", "Lean.trustCompiler"})
NATIVE_MARKER = "._native."
SORRY_AXIOM = "sorryAx"
REQ_ID = re.compile(r"^[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)*-[0-9]+$")
LEAN_NAME = re.compile(r"^[A-Za-z_][A-Za-z0-9_'!?]*(?:\.[A-Za-z_][A-Za-z0-9_'!?]*)*$")
SKIP_DIRS = {".lake", ".gate", "scripts", "events", ".git"}

AGENT_EVENTS = {
    "formal_candidates_marked": ("spec",),
    "formal_model_drafted": ("oracle_ops",),
    "formal_statements_proposed": ("statement_files",),
    "oracle_divergence_found": ("op", "input", "code_output", "model_output", "verdict"),
}
LIST_FIELDS = {"oracle_ops", "statement_files", "requirements"}
HUMAN_EVENTS = ("statements_approved", "statements_rejected")
GATE_EVENTS = ("proof_checked", "proof_failed", "formal_drift_detected")
COMMON_FIELDS = ("event", "id", "created", "package", "requirements", "statements_sha256", "commit", "produced_by")
DIVERGENCE_VERDICTS = ("code", "model", "undecided")
APPROVAL_METHODS = ("ask-user-question", "cli")

TRACE_KEYS = {"version", "package", "requirements", "exceptions"}
REQ_KEYS = {"source", "kind", "target", "modules", "oracle_ops", "statements", "witnesses", "unconditional"}
EXCEPTION_KEYS = {"native_decide", "implemented_by"}


class GateError(Exception):
    """A condition that stops the script before any verdict."""


# --- YAML --------------------------------------------------------------------------------------


def load_yaml(path: Path) -> object:
    text = path.read_text(encoding="utf-8")
    for module in ("fast_yaml", "yaml"):
        try:
            lib = __import__(module)
        except ImportError:
            continue
        return lib.safe_load(text)
    fy = shutil.which("fy")
    if fy:
        run = subprocess.run([fy, "convert", "json", str(path)], capture_output=True, text=True, check=False)
        if run.returncode == 0:
            return json.loads(run.stdout)
        raise GateError(f"{path}: fy cannot parse it: {run.stderr.strip()}")
    raise GateError("no YAML parser: install fast-yaml (`pip install fastyaml-rs`, or `cargo install fast-yaml-cli`)")


PLAIN = re.compile(r"^[A-Za-z_./][A-Za-z0-9_./+-]*$")
RESERVED = {"true", "false", "null", "yes", "no", "on", "off", "y", "n", "~"}


def scalar(value: object) -> str:
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, int):
        return str(value)
    text = str(value)
    if PLAIN.match(text) and text.lower() not in RESERVED:
        return text
    return json.dumps(text, ensure_ascii=False)


def dump_yaml(obj: dict, indent: int = 0) -> list[str]:
    pad = "  " * indent
    lines: list[str] = []
    for key, value in obj.items():
        if isinstance(value, dict):
            lines.append(f"{pad}{key}:" if value else f"{pad}{key}: {{}}")
            lines += dump_yaml(value, indent + 1)
        elif isinstance(value, list) and any(isinstance(item, dict) for item in value):
            lines.append(f"{pad}{key}:")
            for item in value:
                sub = dump_yaml(item, indent + 2)
                lines.append(f"{pad}  - {sub[0].lstrip()}")
                lines += sub[1:]
        elif isinstance(value, list):
            lines.append(f"{pad}{key}: [{', '.join(scalar(item) for item in value)}]")
        else:
            lines.append(f"{pad}{key}: {scalar(value)}")
    return lines


# --- Lean sources ------------------------------------------------------------------------------


def strip_lean(src: str) -> str:
    """Blanks comments, string and char literals, keeping every newline in place."""
    out: list[str] = []
    i, n, depth = 0, len(src), 0

    def blank(text: str) -> None:
        out.append("".join("\n" if c == "\n" else " " for c in text))

    while i < n:
        if depth:
            if src.startswith("/-", i):
                depth += 1
                blank(src[i : i + 2])
                i += 2
            elif src.startswith("-/", i):
                depth -= 1
                blank(src[i : i + 2])
                i += 2
            else:
                blank(src[i])
                i += 1
        elif src.startswith("/-", i):
            depth = 1
            blank(src[i : i + 2])
            i += 2
        elif src.startswith("--", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            blank(src[i:j])
            i = j
        elif src[i] == '"':
            j = i + 1
            while j < n and src[j] != '"':
                j += 2 if src[j] == "\\" else 1
            blank(src[i : j + 1])
            i = j + 1
        elif src[i] == "'" and (i == 0 or not (src[i - 1].isalnum() or src[i - 1] in "_'!?.")):
            m = re.match(r"'(?:\\.|[^\\'\n])'", src[i : i + 8])
            if m:
                blank(m.group(0))
                i += len(m.group(0))
            else:
                out.append(src[i])
                i += 1
        else:
            out.append(src[i])
            i += 1
    return "".join(out)


DECL = re.compile(
    r"^\s*((?:@\[[^\]]*\]\s*)*)((?:(?:private|protected|public|noncomputable|partial|unsafe|nonrec)\s+)*)"
    r"(theorem|lemma|def|abbrev|instance|opaque|axiom|structure|inductive|class)\s+([^\s(:{\[⦃]+)"
)
ATTR_ONLY = re.compile(r"^\s*((?:@\[[^\]]*\]\s*)+)$")
ATTRIBUTE_CMD = re.compile(r"^\s*attribute\s+\[([^\]]*)\]\s+(\S+)")
NAMESPACE = re.compile(r"^\s*namespace\s+(\S+)")
SECTION = re.compile(r"^\s*(?:@\[[^\]]*\]\s*)?(?:public\s+)?(?:noncomputable\s+)?section\b")
MUTUAL = re.compile(r"^\s*mutual\b")
END = re.compile(r"^\s*end\b\s*(\S*)")
IMPORT = re.compile(r"^\s*import\s+(.+)$")
SORRY = re.compile(r"\b(?:sorry|admit)\b")
SKIP_KERNEL = re.compile(r"\bdebug\.skipKernelTC\b")
FFI_ATTR = re.compile(r"\b(implemented_by|extern)\b")


@dataclass
class Decl:
    name: str
    kind: str
    file: str
    line: int
    private: bool


@dataclass
class LeanFile:
    rel: str
    module: str
    raw: str
    imports: list[str] = field(default_factory=list)
    decls: list[Decl] = field(default_factory=list)
    ffi: list[tuple[str, int]] = field(default_factory=list)
    axioms: list[int] = field(default_factory=list)
    sorries: list[int] = field(default_factory=list)
    skip_kernel: list[int] = field(default_factory=list)


def parse_lean(path: Path, rel: str) -> LeanFile:
    raw = path.read_text(encoding="utf-8")
    module = rel[: -len(".lean")].replace("/", ".")
    info = LeanFile(rel=rel, module=module, raw=raw)
    stack: list[tuple[str, str]] = []
    pending = ""
    for lineno, line in enumerate(strip_lean(raw).splitlines(), start=1):
        if m := IMPORT.match(line):
            info.imports += m.group(1).split()
            continue
        if SORRY.search(line):
            info.sorries.append(lineno)
        if SKIP_KERNEL.search(line):
            info.skip_kernel.append(lineno)
        if m := NAMESPACE.match(line):
            stack.append(("ns", m.group(1)))
        elif SECTION.match(line):
            stack.append(("sec", ""))
        elif MUTUAL.match(line):
            stack.append(("mutual", ""))
        elif END.match(line):
            if stack:
                stack.pop()
        ns = ".".join(name for kind, name in stack if kind == "ns")
        if m := ATTR_ONLY.match(line):
            pending += m.group(1)
            continue
        if m := ATTRIBUTE_CMD.match(line):
            if FFI_ATTR.search(m.group(1)):
                info.ffi.append((qualify(ns, m.group(2)), lineno))
        if m := DECL.match(line):
            attrs, kind = pending + m.group(1), m.group(3)
            name = qualify(ns, m.group(4))
            info.decls.append(Decl(name, kind, rel, lineno, "private" in m.group(2).split()))
            if kind == "axiom":
                info.axioms.append(lineno)
            if FFI_ATTR.search(attrs):
                info.ffi.append((name, lineno))
        if line.strip():
            pending = ""
    return info


def qualify(ns: str, name: str) -> str:
    if name.startswith("_root_."):
        return name[len("_root_.") :]
    return f"{ns}.{name}" if ns else name


# --- Trace -------------------------------------------------------------------------------------


@dataclass
class Statement:
    prop: str
    theorem: str


@dataclass
class Requirement:
    id: str
    source: str
    kind: str
    target: str
    modules: list[str]
    oracle_ops: list[str]
    statements: list[Statement]
    witnesses: list[str]
    unconditional: bool


@dataclass
class Project:
    formal: Path
    root: Path
    package: str
    requirements: list[Requirement]
    native_decide: set[str]
    implemented_by: set[str]
    files: dict[str, LeanFile]
    events: list[dict]
    problems: list[str]

    def hashed(self) -> list[str]:
        pkg = self.package
        return sorted(
            rel
            for rel in self.files
            if rel in (f"{pkg}/Model.lean", f"{pkg}/Spec.lean")
            or rel.startswith((f"{pkg}/Model/", f"{pkg}/Spec/"))
        )

    def decl_index(self) -> dict[str, Decl]:
        return {d.name: d for f in self.files.values() for d in f.decls}


def str_list(value: object, where: str, problems: list[str]) -> list[str]:
    if value is None:
        return []
    if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
        problems.append(f"{where}: expected a list of strings")
        return []
    return value


def repo_root(formal: Path) -> Path:
    run = subprocess.run(
        ["git", "-C", str(formal), "rev-parse", "--show-toplevel"], capture_output=True, text=True, check=False
    )
    return Path(run.stdout.strip()).resolve() if run.returncode == 0 else formal.resolve().parent


def load_project(formal: Path) -> Project:
    formal = formal.resolve()
    if not (formal / "trace.yaml").is_file():
        raise GateError(f"{formal}/trace.yaml not found: this repository has no formal package")
    problems: list[str] = []
    data = load_yaml(formal / "trace.yaml")
    if not isinstance(data, dict):
        raise GateError("trace.yaml: top level must be a mapping")
    for key in sorted(set(data) - TRACE_KEYS):
        problems.append(f"trace.yaml: unknown key '{key}'")
    if data.get("version") != 1:
        problems.append("trace.yaml: version must be 1")
    package = data.get("package")
    if not isinstance(package, str) or not LEAN_NAME.match(package) or "." in package:
        raise GateError("trace.yaml: package must be a Lean identifier without dots")

    exceptions = data.get("exceptions") or {}
    if not isinstance(exceptions, dict):
        problems.append("trace.yaml: exceptions must be a mapping")
        exceptions = {}
    for key in sorted(set(exceptions) - EXCEPTION_KEYS):
        problems.append(f"trace.yaml: unknown exception '{key}'")

    reqs_raw = data.get("requirements") or {}
    if not isinstance(reqs_raw, dict):
        raise GateError("trace.yaml: requirements must be a mapping from requirement id")
    requirements: list[Requirement] = []
    for rid, body in reqs_raw.items():
        where = f"trace.yaml: {rid}"
        if not isinstance(body, dict):
            problems.append(f"{where}: must be a mapping")
            continue
        for key in sorted(set(body) - REQ_KEYS):
            problems.append(f"{where}: unknown key '{key}'")
        statements = []
        for i, st in enumerate(body.get("statements") or []):
            if not isinstance(st, dict) or set(st) != {"prop", "theorem"}:
                problems.append(f"{where}: statements[{i}] must have exactly 'prop' and 'theorem'")
                continue
            statements.append(Statement(str(st["prop"]), str(st["theorem"])))
        requirements.append(
            Requirement(
                id=str(rid),
                source=str(body.get("source", "")),
                kind=str(body.get("kind", "")),
                target=str(body.get("target", "")),
                modules=str_list(body.get("modules"), f"{where}.modules", problems),
                oracle_ops=str_list(body.get("oracle_ops"), f"{where}.oracle_ops", problems),
                statements=statements,
                witnesses=str_list(body.get("witnesses"), f"{where}.witnesses", problems),
                unconditional=body.get("unconditional") is True,
            )
        )

    files: dict[str, LeanFile] = {}
    for path in sorted(formal.rglob("*.lean")):
        rel_parts = path.relative_to(formal).parts
        if SKIP_DIRS.intersection(rel_parts[:-1]):
            continue
        rel = "/".join(rel_parts)
        files[rel] = parse_lean(path, rel)

    events = []
    events_dir = formal / "events"
    if events_dir.is_dir():
        for path in sorted(events_dir.glob("*.yaml")):
            event = load_yaml(path)
            if not isinstance(event, dict):
                problems.append(f"events/{path.name}: not a mapping")
                continue
            event["_file"] = path.name
            events.append(event)

    return Project(
        formal=formal,
        root=repo_root(formal),
        package=package,
        requirements=requirements,
        native_decide=set(str_list(exceptions.get("native_decide"), "exceptions.native_decide", problems)),
        implemented_by=set(str_list(exceptions.get("implemented_by"), "exceptions.implemented_by", problems)),
        files=files,
        events=events,
        problems=problems,
    )


def effective(req: Requirement, cap: str | None) -> str:
    if req.target not in LEVELS:
        return "L0"
    return min(req.target, cap) if cap else req.target


def validate(p: Project, cap: str | None) -> None:
    pkg = p.package
    decls = p.decl_index()
    hashed = set(p.hashed())

    def declared(name: str, where: str, prefix: str, kinds: tuple[str, ...]) -> None:
        if not LEAN_NAME.match(name):
            p.problems.append(f"{where}: '{name}' is not an ASCII Lean name")
            return
        d = decls.get(name)
        if d is None:
            p.problems.append(f"{where}: '{name}' is not declared in formal/ (dangling link)")
        elif d.private:
            p.problems.append(f"{where}: '{name}' is private; traced declarations must be public")
        elif not d.file.startswith(prefix) and d.file != prefix.rstrip("/") + ".lean":
            p.problems.append(f"{where}: '{name}' is declared in {d.file}, expected under {prefix}")
        elif d.kind not in kinds:
            p.problems.append(f"{where}: '{name}' is a {d.kind}, expected {' or '.join(kinds)}")

    for req in p.requirements:
        where = f"trace.yaml: {req.id}"
        if not REQ_ID.match(req.id):
            p.problems.append(f"{where}: not a requirement id (FR-001, NFR-PERF-002)")
        if req.kind not in KINDS:
            p.problems.append(f"{where}: kind must be one of {', '.join(KINDS)}")
        if req.target == "L3":
            p.problems.append(f"{where}: target L3 is not supported yet (lean-verify v0 covers L0-L2)")
        elif req.target not in LEVELS:
            p.problems.append(f"{where}: target must be one of {', '.join(LEVELS)}")
        source = p.root / req.source
        if not req.source or not source.is_file():
            p.problems.append(f"{where}: source '{req.source}' does not exist (dangling link)")
        elif not re.search(rf"^#{{1,6}}\s+{re.escape(req.id)}\b", source.read_text(encoding="utf-8"), re.M):
            p.problems.append(f"{where}: {req.source} has no heading for {req.id} (dangling link)")
        for module in req.modules:
            if not (p.root / module).exists():
                p.problems.append(f"{where}: module '{module}' does not exist")
        oracle = p.files.get("Oracle.lean")
        for op in req.oracle_ops:
            if oracle is None or f'"{op}"' not in oracle.raw:
                p.problems.append(f"{where}: oracle op '{op}' is not handled in Oracle.lean")
        level = effective(req, cap)
        if level >= "L1":
            if not req.statements:
                p.problems.append(f"{where}: level {level} needs at least one statement")
            if not req.witnesses and not req.unconditional:
                p.problems.append(f"{where}: needs a witness for its premises, or 'unconditional: true'")
        for st in req.statements:
            declared(st.prop, where, f"{pkg}/Spec/", ("def", "abbrev"))
            declared(st.theorem, where, f"{pkg}/Proofs/", ("theorem", "lemma"))
        for w in req.witnesses:
            declared(w, where, f"{pkg}/Spec/", ("theorem", "lemma"))

    for name in sorted(p.native_decide):
        if name not in decls:
            p.problems.append(f"exceptions.native_decide: '{name}' is not declared (stale exception)")
    for name in sorted(p.implemented_by):
        if name not in decls:
            p.problems.append(f"exceptions.implemented_by: '{name}' is not declared (stale exception)")

    if f"{pkg}.lean" not in p.files:
        p.problems.append(f"{pkg}.lean (the library root) is missing")
    reachable = reachable_modules(p, pkg)
    for rel, f in sorted(p.files.items()):
        if rel.startswith(f"{pkg}/") and f.module not in reachable:
            p.problems.append(f"{rel}: not imported from {pkg}.lean, so lake build never checks it")
        for lineno in f.axioms:
            p.problems.append(f"{rel}:{lineno}: 'axiom' declaration; only the kernel's own axioms are allowed")
        for lineno in f.skip_kernel:
            p.problems.append(f"{rel}:{lineno}: debug.skipKernelTC bypasses the kernel")
        for name, lineno in f.ffi:
            if name not in p.implemented_by:
                p.problems.append(f"{rel}:{lineno}: '{name}' uses implemented_by/extern without an exception in trace.yaml")
        if rel in hashed or rel == "Oracle.lean":
            for lineno in f.sorries:
                p.problems.append(f"{rel}:{lineno}: sorry in the model or statements; only Proofs may hold sorry")
        if rel in hashed:
            for imp in f.imports:
                if imp.startswith(f"{pkg}.Proofs") or imp == "Oracle":
                    p.problems.append(f"{rel}: imports {imp}; model and statements must not depend on proofs")

    validate_events(p)


def reachable_modules(p: Project, pkg: str) -> set[str]:
    by_module = {f.module: f for f in p.files.values()}
    seen, todo = set(), [pkg]
    while todo:
        mod = todo.pop()
        if mod in seen or mod not in by_module:
            continue
        seen.add(mod)
        todo += by_module[mod].imports
    return seen


def validate_events(p: Project) -> None:
    known_ids = {str(r.id) for r in p.requirements}
    for e in p.events:
        name, kind = e["_file"], e.get("event")
        where = f"events/{name}"
        if kind in GATE_EVENTS:
            p.problems.append(f"{where}: {kind} is produced by the gate script and is never committed")
            continue
        if kind not in AGENT_EVENTS and kind not in HUMAN_EVENTS:
            p.problems.append(f"{where}: unknown event '{kind}'")
            continue
        if f"{e.get('id')}.yaml" != name:
            p.problems.append(f"{where}: id must equal the file name")
        missing = [k for k in COMMON_FIELDS if k not in e]
        missing += [k for k in AGENT_EVENTS.get(kind, ()) if k not in e]
        if kind in HUMAN_EVENTS:
            missing += [k for k in ("approved_by", "method") if k not in e]
        if kind == "statements_rejected" and not e.get("reason"):
            missing.append("reason")
        if missing:
            p.problems.append(f"{where}: missing fields {', '.join(missing)}")
        if kind == "oracle_divergence_found" and e.get("verdict") not in DIVERGENCE_VERDICTS:
            p.problems.append(f"{where}: verdict must be one of {', '.join(DIVERGENCE_VERDICTS)}")
        if kind in HUMAN_EVENTS and e.get("method") not in APPROVAL_METHODS:
            p.problems.append(f"{where}: method must be one of {', '.join(APPROVAL_METHODS)}")
        for rid in e.get("requirements") or []:
            if kind in HUMAN_EVENTS and rid not in known_ids:
                p.problems.append(f"{where}: requirement {rid} is not in trace.yaml")
    rel_events = os.path.relpath(p.formal / "events", p.root)
    history = git(p.root, "log", "--format=", "--diff-filter=MDR", "--name-only", "--", rel_events)
    status = git(p.root, "status", "--porcelain", "--", rel_events)
    changed = set(filter(None, history.splitlines()))
    changed |= {line[3:] for line in status.splitlines() if line[0] not in "A?" and set(line[:2]) & set("MDR")}
    for path in sorted(changed):
        p.problems.append(f"{path}: events are immutable; record a new event instead of changing or deleting one")


def git(root: Path, *args: str) -> str:
    run = subprocess.run(["git", "-C", str(root), *args], capture_output=True, text=True, check=False)
    return run.stdout if run.returncode == 0 else ""


# --- Digests and approval ----------------------------------------------------------------------


def digest(paths: list[tuple[str, Path]]) -> str:
    h = hashlib.sha256()
    for rel, path in sorted(paths):
        h.update(rel.encode() + b"\0")
        h.update(hashlib.sha256(path.read_bytes()).digest())
    return h.hexdigest()


def statements_sha(p: Project) -> str:
    return digest([(rel, p.formal / rel) for rel in p.hashed()])


def fingerprint(p: Project) -> str:
    items = [(f"formal/{rel}", p.formal / rel) for rel in p.files]
    for name in ("lakefile.toml", "lean-toolchain", "trace.yaml"):
        if (p.formal / name).is_file():
            items.append((f"formal/{name}", p.formal / name))
    items += [(f"formal/events/{e['_file']}", p.formal / "events" / e["_file"]) for e in p.events]
    scripts = p.formal / "scripts"
    if scripts.is_dir():
        items += [(f"formal/scripts/{f.name}", f) for f in sorted(scripts.iterdir()) if f.is_file()]
    for req in p.requirements:
        for module in req.modules:
            target = p.root / module
            found = [target] if target.is_file() else sorted(target.rglob("*")) if target.is_dir() else []
            for f in found:
                rel = f.relative_to(p.root)
                if f.is_file() and not any(part.startswith(".") or part in ("target", "node_modules") for part in rel.parts):
                    items.append((rel.as_posix(), f))
    return digest(sorted(set(items)))


def approval(p: Project, sha: str) -> dict | None:
    decisions = [e for e in p.events if e.get("event") in HUMAN_EVENTS and e.get("statements_sha256") == sha]
    if not decisions:
        return None
    latest = max(decisions, key=lambda e: str(e.get("created", "")))
    return latest if latest.get("event") == "statements_approved" else None


def check_approval(p: Project, cap: str | None) -> dict | None:
    needed = sorted(r.id for r in p.requirements if effective(r, cap) >= "L1")
    if not needed:
        return None
    sha = statements_sha(p)
    found = approval(p, sha)
    if found is None:
        p.problems.append(
            f"statements {sha[:12]} are not approved: a human reviews them (lean-verify statement-review.md) "
            "and the decision is recorded with `trace-check.py approve`"
        )
        return None
    missing = sorted(set(needed) - set(found.get("requirements") or []))
    if missing:
        p.problems.append(f"approval {found['id']} does not cover {', '.join(missing)}")
    return found


# --- Gate --------------------------------------------------------------------------------------


def gate_file(p: Project, cap: str | None) -> str:
    lines = [f"import {p.package}", ""]
    for req in p.requirements:
        if effective(req, cap) < "L1":
            continue
        lines.append(f"-- {req.id}")
        for st in req.statements:
            lines.append(f"example : {st.prop} := {st.theorem}")
            lines.append(f"#print axioms {st.theorem}")
        for w in req.witnesses:
            lines.append(f"#print axioms {w}")
        lines.append("")
    return "\n".join(lines)


AXIOMS_LINE = re.compile(r"(\S+) depends on axioms: \[([^\]]*)\]")
NO_AXIOMS_LINE = re.compile(r"(\S+) does not depend on any axioms")


def parse_axioms(output: str) -> dict[str, set[str]]:
    flat = re.sub(r"\s+", " ", output)
    result: dict[str, set[str]] = {}
    for m in AXIOMS_LINE.finditer(flat):
        result[clean_name(m.group(1))] = {clean_name(a) for a in m.group(2).split(",") if a.strip()}
    for m in NO_AXIOMS_LINE.finditer(flat):
        result[clean_name(m.group(1))] = set()
    return result


def is_native(axiom: str) -> bool:
    """Axioms that trust the compiler: one per `native_decide` use since Lean 4.2x, named globally before."""
    return axiom in NATIVE_AXIOMS or NATIVE_MARKER in axiom


def clean_name(name: str) -> str:
    return name.strip().strip("'").replace("«", "").replace("»", "")


def tail(path: str | None, lines: int = 40) -> str:
    if not path or not Path(path).is_file():
        return ""
    return "\n".join(Path(path).read_text(encoding="utf-8", errors="replace").splitlines()[-lines:])


def audit(p: Project, args: argparse.Namespace) -> int:
    cap = args.level
    if args.emit_dir and not args.require_approval:
        raise GateError("a run without the approval check never emits events")
    validate(p, cap)
    approved = check_approval(p, cap) if args.require_approval else None
    axioms_by_name: dict[str, set[str]] = {}
    if args.build != "ok":
        p.problems.append("lake build failed:\n" + tail(args.build_log))
    elif args.lean == "failed":
        p.problems.append("the gate file did not check (a theorem does not prove its traced statement, or a name is unknown):\n" + tail(args.lean_log))
    elif args.lean == "ok":
        axioms_by_name = parse_axioms(Path(args.lean_log).read_text(encoding="utf-8", errors="replace"))

    theorems, used = [], set()
    for req in p.requirements:
        level = effective(req, cap)
        if level < "L1":
            continue
        checks = [(st.theorem, "theorem") for st in req.statements] + [(w, "witness") for w in req.witnesses]
        for name, role in checks:
            status = "unchecked"
            if args.lean == "ok":
                axioms = axioms_by_name.get(name)
                if axioms is None:
                    status = "failed"
                    p.problems.append(f"{req.id}: no axiom report for {name}")
                else:
                    used |= axioms
                    extra = {
                        ax
                        for ax in axioms - AXIOM_WHITELIST - {SORRY_AXIOM}
                        if not (name in p.native_decide and is_native(ax))
                    }
                    if extra:
                        status = "failed"
                        p.problems.append(f"{req.id}: {name} depends on {', '.join(sorted(extra))}")
                    elif SORRY_AXIOM in axioms:
                        status = "stated"
                        if role == "witness":
                            p.problems.append(f"{req.id}: witness {name} uses sorry; a witness must be proved")
                        elif level == "L2":
                            p.problems.append(f"{req.id}: {name} still depends on sorry (target L2)")
                    else:
                        status = "proved"
            theorems.append({"name": name, "requirement": req.id, "role": role, "level": level, "status": status})

    passed = not p.problems
    sorry_count = sum(len(f.sorries) for f in p.files.values())
    levels = [effective(r, cap) for r in p.requirements]
    event = {
        "event": "proof_checked" if passed else "proof_failed",
        "level": max(levels) if levels else (cap or "L0"),
        "requirements": sorted(r.id for r in p.requirements),
        "statements_sha256": statements_sha(p),
        "approved_by_event": approved["id"] if approved else None,
        "inputs_sha256": fingerprint(p),
        "lean_toolchain": read_text(p.formal / "lean-toolchain"),
        "theorems": theorems,
        "axioms": sorted(used),
        "sorry_count": sorry_count,
    }
    if not passed:
        event["failures"] = [problem.splitlines()[0] for problem in p.problems]

    for problem in p.problems:
        print(f"FAIL {problem}", file=sys.stderr)
    proved = sum(1 for t in theorems if t["status"] == "proved")
    print(f"{event['event']}: {len(p.requirements)} requirements, {len(theorems)} checks, {proved} proved, sorry_count {sorry_count}")
    if args.emit_dir:
        producer = "check-gate.sh"
        if os.environ.get("GITHUB_ACTIONS") == "true":
            producer = f"ci/{os.environ.get('GITHUB_WORKFLOW', 'workflow')}/{os.environ.get('GITHUB_JOB', 'job')}"
        path = write_event(Path(args.emit_dir), p, event["event"], event, producer)
        print(f"event: {path}")
    return 0 if passed else 1


def read_text(path: Path) -> str | None:
    return path.read_text(encoding="utf-8").strip() if path.is_file() else None


def write_event(directory: Path, p: Project, kind: str, body: dict, producer: str) -> Path:
    now = dt.datetime.now(dt.timezone.utc)
    stamp = now.strftime("%Y-%m-%dT%H-%M-%SZ")
    directory.mkdir(parents=True, exist_ok=True)
    eid, n = f"evt-{stamp}-{kind}", 2
    while (directory / f"{eid}.yaml").exists():
        eid, n = f"evt-{stamp}-{kind}-{n}", n + 1
    head = git(p.root, "rev-parse", "HEAD").strip() or None
    dirty = bool(git(p.root, "status", "--porcelain", "--untracked-files=no").strip())
    event = {
        "event": kind,
        "id": eid,
        "created": now.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "package": p.package,
        "commit": head,
        "dirty": dirty,
        "produced_by": producer,
    }
    event.update({k: v for k, v in body.items() if k != "event"})
    event.setdefault("requirements", [])
    event.setdefault("statements_sha256", statements_sha(p))
    path = directory / f"{eid}.yaml"
    path.write_text("\n".join(dump_yaml(event)) + "\n", encoding="utf-8")
    return path


# --- Commands ----------------------------------------------------------------------------------


def split_csv(value: str | None) -> list[str]:
    return [v.strip() for v in (value or "").split(",") if v.strip()]


def cmd_check(p: Project, args: argparse.Namespace) -> int:
    validate(p, args.level)
    if args.require_approval:
        check_approval(p, args.level)
    for problem in p.problems:
        print(f"FAIL {problem}", file=sys.stderr)
    if not p.problems:
        print(f"trace ok: {len(p.requirements)} requirements, statements {statements_sha(p)}")
    return 1 if p.problems else 0


def cmd_touched(p: Project, _args: argparse.Namespace) -> int:
    paths = [line.strip() for line in sys.stdin if line.strip()]
    for req in p.requirements:
        for module in req.modules:
            prefix = module.rstrip("/")
            hits = [x for x in paths if x == prefix or x.startswith(prefix + "/")]
            for hit in hits:
                print(f"{req.id} {hit}")
    formal_rel = os.path.relpath(p.formal, p.root)
    for x in paths:
        if x.startswith(formal_rel + "/"):
            print(f"formal {x}")
    return 0


def cmd_approve(p: Project, args: argparse.Namespace) -> int:
    validate(p, None)
    if p.problems:
        for problem in p.problems:
            print(f"FAIL {problem}", file=sys.stderr)
        print("fix the trace before recording a decision", file=sys.stderr)
        return 1
    reqs = split_csv(args.requirements)
    unknown = sorted(set(reqs) - {r.id for r in p.requirements})
    if not reqs or unknown:
        print(f"--requirements must list traced ids; unknown: {', '.join(unknown) or 'none given'}", file=sys.stderr)
        return 1
    if args.decision == "rejected" and not args.reason:
        print("a rejection needs --reason", file=sys.stderr)
        return 1
    by = args.by or git(p.root, "config", "user.name").strip()
    if not by:
        print("--by is required (no git user.name)", file=sys.stderr)
        return 1
    previous = [e for e in p.events if e.get("event") == "statements_approved"]
    body = {
        "requirements": reqs,
        "approved_by": by,
        "method": args.method,
        "previous_approval": max(previous, key=lambda e: str(e.get("created", "")))["id"] if previous else None,
    }
    if args.reason:
        body["reason"] = args.reason
    kind = f"statements_{args.decision}"
    path = write_event(p.formal / "events", p, kind, body, by)
    print(f"{kind}: {path} (commit it with the statements)")
    return 0


def cmd_event(p: Project, args: argparse.Namespace) -> int:
    if args.type not in AGENT_EVENTS:
        allowed = ", ".join(AGENT_EVENTS)
        print(f"agents record only: {allowed}; approvals and gate results have their own writers", file=sys.stderr)
        return 1
    body: dict[str, object] = {"requirements": split_csv(args.requirements)}
    for item in args.field or []:
        key, sep, value = item.partition("=")
        if not sep or key in COMMON_FIELDS:
            print(f"--field {item}: expected key=value with a non-reserved key", file=sys.stderr)
            return 1
        body[key] = split_csv(value) if key in LIST_FIELDS else value
    missing = [k for k in AGENT_EVENTS[args.type] if k not in body]
    if missing:
        print(f"{args.type} needs --field for {', '.join(missing)}", file=sys.stderr)
        return 1
    if args.type == "oracle_divergence_found" and body.get("verdict") not in DIVERGENCE_VERDICTS:
        print(f"verdict must be one of {', '.join(DIVERGENCE_VERDICTS)}", file=sys.stderr)
        return 1
    path = write_event(p.formal / "events", p, args.type, body, args.by)
    print(f"{args.type}: {path}")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(prog="trace-check.py", description="Traceability, approval, and audit logic of the lean-verify gate.")
    parser.add_argument("--formal-dir", default="formal", type=Path)
    sub = parser.add_subparsers(dest="cmd", required=True)

    def with_level(sp: argparse.ArgumentParser) -> None:
        sp.add_argument("--level", choices=LEVELS, help="cap every requirement's target at this level")

    c = sub.add_parser("check")
    with_level(c)
    c.add_argument("--require-approval", action="store_true")
    sub.add_parser("hash")
    sub.add_parser("fingerprint")
    sub.add_parser("touched")
    g = sub.add_parser("gate-file")
    with_level(g)
    a = sub.add_parser("audit")
    with_level(a)
    a.add_argument("--require-approval", action="store_true")
    a.add_argument("--build", choices=("ok", "failed"), required=True)
    a.add_argument("--build-log")
    a.add_argument("--lean", choices=("ok", "failed", "skipped"), required=True)
    a.add_argument("--lean-log")
    a.add_argument("--emit-dir")
    ap = sub.add_parser("approve")
    ap.add_argument("--decision", choices=("approved", "rejected"), required=True)
    ap.add_argument("--requirements", required=True)
    ap.add_argument("--method", choices=APPROVAL_METHODS, required=True)
    ap.add_argument("--by")
    ap.add_argument("--reason")
    ev = sub.add_parser("event")
    ev.add_argument("type")
    ev.add_argument("--requirements", default="")
    ev.add_argument("--by", required=True, help="the agent name, e.g. sdd-orchestrator")
    ev.add_argument("--field", action="append", help="key=value; list fields take comma-separated values")

    args = parser.parse_args(argv)
    try:
        p = load_project(args.formal_dir)
        if args.cmd == "check":
            return cmd_check(p, args)
        if args.cmd == "hash":
            print(statements_sha(p))
            return 0
        if args.cmd == "fingerprint":
            print(fingerprint(p))
            return 0
        if args.cmd == "touched":
            return cmd_touched(p, args)
        if args.cmd == "gate-file":
            print(gate_file(p, args.level))
            return 0
        if args.cmd == "audit":
            return audit(p, args)
        if args.cmd == "approve":
            return cmd_approve(p, args)
        return cmd_event(p, args)
    except GateError as err:
        print(f"FAIL {err}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
