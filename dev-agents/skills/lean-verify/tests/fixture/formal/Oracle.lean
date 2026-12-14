import Lean.Data.Json
import Stack.Model

open Lean

/-- Runs one model operation on its JSON input. Every op the trace lists is a case here. -/
def handle : String → Json → Except String Json
  | "ping", _ => pure (Json.str "pong")
  | "push", input => do
    let s ← input.getObjValAs? (List Nat) "stack"
    let x ← input.getObjValAs? Nat "x"
    return toJson (Stack.Model.push s x)
  | "pop", input => do
    let s ← input.getObjValAs? (List Nat) "stack"
    return toJson ((Stack.Model.pop s).map fun (x, rest) => Json.mkObj [("x", toJson x), ("stack", toJson rest)])
  | op, _ => throw s!"unknown op: {op}"

/-- Answers one request line `{"op": ..., "input": ...}` with `{"ok": ...}` or `{"error": ...}`. -/
def respond (line : String) : Json :=
  let result : Except String Json := do
    let req ← Json.parse line
    let op ← req.getObjValAs? String "op"
    handle op ((req.getObjVal? "input").toOption.getD Json.null)
  match result with
  | .ok out => Json.mkObj [("ok", out)]
  | .error err => Json.mkObj [("error", Json.str err)]

/-- Reads JSON Lines from stdin until EOF and writes one reply line per request. -/
partial def serve (stdin stdout : IO.FS.Stream) : IO Unit := do
  let line ← stdin.getLine
  if line.isEmpty then return
  stdout.putStrLn (respond line).compress
  stdout.flush
  serve stdin stdout

def main : IO Unit := do
  serve (← IO.getStdin) (← IO.getStdout)
