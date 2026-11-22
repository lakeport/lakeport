import LakeportSession.Fixtures
namespace LakeportSession.Fixtures
example : lookup held id = some p := by decide
example : peek ready id = some p := by decide
example : (commitBegin ready id).go = some ⟨id⟩ := by decide
example : completionFor delivered id = some q := by decide
end LakeportSession.Fixtures
