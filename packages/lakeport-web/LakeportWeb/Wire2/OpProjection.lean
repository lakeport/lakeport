import LakeportWeb.Wire2.ModelLaws
namespace Lakeport.Web.Wire2.Model
open Lakeport Host

/-- Closed serial description of an operation. It carries no allocation authority
    and does not manufacture a private NodeId from an arbitrary word. -/
inductive OpView where
  | create (id : Nat) (props : Props)
  | remove (id : Nat)
  | place (id : Nat) (parent : Option Nat) (index : Nat)
  | setText (id : Nat) (value : String)
  | setElement (id : Nat) (props : ViewApi.ElementProps Unit Unit) (policy : ViewApi.ValueWrite)
  deriving Repr, DecidableEq

def opView : Host.Op → OpView
  | .create id props => .create id.serial props
  | .remove id => .remove id.serial
  | .place id parent index => .place id.serial (parent.map NodeId.serial) index
  | .setText id value => .setText id.serial value
  | .setElement id props policy => .setElement id.serial props policy

def wideOp : Reply2.Structural.Op → OpView
  | .createText id value => .create id.toNat (.text value)
  | .createElement id props => .create id.toNat (.element props)
  | .setElement id props policy => .setElement id.toNat props policy
  | .remove id => .remove id.toNat
  | .place id parent index => .place id.toNat (parent.map UInt32.toNat) index.toNat
  | .setText id value => .setText id.toNat value

theorem node_serial_eq (left right : NodeId) : left.serial = right.serial ↔ left = right := by
  cases left
  cases right
  simp

theorem optional_node_serial_eq (left right : Option NodeId) :
    left.map NodeId.serial = right.map NodeId.serial ↔ left = right := by
  cases left <;> cases right <;> simp [node_serial_eq]

theorem opView_injective (left right : Host.Op) (same : opView left = opView right) : left = right := by
  cases left <;> cases right <;> simp_all [opView,node_serial_eq,optional_node_serial_eq]

private theorem parent_exact (value : Option NodeId) (image : Option UInt32)
    (done : value.mapM (fun id => narrow id.serial) = .ok image) :
    image.map UInt32.toNat = value.map NodeId.serial := by
  cases value with
  | none => cases done; rfl
  | some value =>
      cases encoded : narrow value.serial with
      | error error => simp [Option.mapM,encoded,Except.map] at done
      | ok word =>
          rw [Option.mapM_some,encoded] at done
          change Except.ok (some word) = .ok image at done
          cases done
          simp [narrow_exact value.serial word encoded]

theorem op_exact (value : Host.Op) (image : Reply2.Structural.Op) (done : op value = .ok image) :
    wideOp image = opView value := by
  cases value with
  | create id props =>
      cases encoded : narrow id.serial with
      | error error => simp [op,encoded,bind,Except.bind] at done
      | ok word =>
          cases props <;> simp only [op,encoded,bind,Except.bind] at done <;>
            cases done <;> simp [wideOp,opView,narrow_exact _ _ encoded]
  | place id parent index =>
      unfold op at done
      obtain ⟨word,idDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp done
      obtain ⟨parentWord,parentDone,more⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      obtain ⟨indexWord,indexDone,finished⟩ := (DataCodec.except_bind_ok _ _ _).mp more
      change Except.ok (Reply2.Structural.Op.place word parentWord indexWord) = .ok image at finished
      cases finished
      simp [wideOp,opView,narrow_exact _ _ idDone,parent_exact _ _ parentDone,narrow_exact _ _ indexDone]
  | remove id | setText id text | setElement id props policy =>
      cases encoded : narrow id.serial with
      | error error => simp [op,encoded,bind,Except.bind] at done
      | ok word =>
          simp only [op,encoded,bind,Except.bind] at done
          cases done
          simp [wideOp,opView,narrow_exact _ _ encoded]
end Lakeport.Web.Wire2.Model
