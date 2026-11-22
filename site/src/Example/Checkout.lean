namespace Example.Checkout

structure Order where
  subtotal : Nat
  discount : Nat
  charges : Nat
  deriving DecidableEq, Inhabited

def Order.valid (o : Order) : Prop :=
  o.discount ≤ o.subtotal ∧ o.charges ≤ 1

inductive Action where
  | applyDiscount (amount : Nat)
  | charge
  deriving DecidableEq

def step (o : Order) : Action → Order
  | .applyDiscount amount =>
    if o.charges = 0 then
      { o with discount := min o.subtotal amount }
    else
      o
  | .charge =>
    if o.charges = 0 then { o with charges := 1 } else o

theorem step_preserves_valid (o : Order) (a : Action) (h : o.valid) :
    (step o a).valid := by
  cases a with
  | applyDiscount amount =>
    unfold step Order.valid at *
    by_cases hc : o.charges = 0
    · simp [hc, Nat.min_le_left]
    · simp [hc, h.1, h.2]
  | charge =>
    unfold step Order.valid at *
    by_cases hc : o.charges = 0
    · simp [hc, h.1]
    · simp [hc, h.1, h.2]

end Example.Checkout
