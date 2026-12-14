namespace Stack.Model

/-- A stack of naturals; the head of the list is the top. -/
abbrev Stack := List Nat

def push (s : Stack) (x : Nat) : Stack := x :: s

def pop : Stack → Option (Nat × Stack)
  | [] => none
  | x :: s => some (x, s)

end Stack.Model
