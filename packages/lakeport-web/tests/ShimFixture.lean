/-
Isolated ABI3 host-glue fixture, not the renderer Session or application port.
The deliberately short and over-cap responses violate the production Lean-entry
contract to exercise C's defensive branches with real Lean allocation/release.
-/
namespace LakeportShimFixture

structure State where
  count : Nat

def frame (count : Nat) : ByteArray :=
  let frameHead : List UInt8 :=
    [76, 80, 82, 84, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0,
     0, 1, 0, 0, 16, 0, 0, 0, 2, 0, 0, 0]
  (frameHead ++ List.replicate 63 0 ++ [count.toUInt8]).foldl
    (fun b x => b.push x) ByteArray.empty

def step (s : State) (req : ByteArray) (cap : UInt32) : State × ByteArray :=
  let opcode := req.get! 0
  match opcode with
  | 0 => (⟨s.count + 1⟩, frame (s.count + 1))
  | 1 => (s, ByteArray.empty)                  -- internal fault sentinel
  | 2 => (s, ByteArray.empty.push 42)          -- nonempty short fault
  | 3 => (⟨s.count + 1⟩, (frame (s.count + 1)).push 7) -- deliberate >92
  | 4 => (s, frame s.count)                    -- malformed request, 92 bytes
  | 5 => if cap.toNat < 93 then (s, frame s.count)
         else (⟨s.count + 1⟩, frame (s.count + 1)) -- fixture overflow rollback
  | _ => (s, frame s.count)                    -- inspect count at final byte

@[export lp_fixture_init_state]
def exportInitState (_ : Unit) : State := ⟨0⟩

@[export lp_fixture_step]
def exportStep (s : State) (req : ByteArray) (cap : UInt32) : State × ByteArray :=
  step s req cap

end LakeportShimFixture
