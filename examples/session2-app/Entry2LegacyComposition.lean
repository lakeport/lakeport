import Entry2LegacyLaws
import LakeportWeb.Entry2.AppComposition
namespace LegacyWire.Entry2Laws
open Lakeport Lakeport.Web Lakeport.Web.Wire2 Lakeport.Web.Entry2


theorem enter_terminal (spec : Session2.Spec D Msg Session2.Legacy.Metadata Session2.Legacy.Refusal
    Producer.CommandBytes.EncodeError LegacyDifferential.InboundError E F C) (prior : Session2.State spec)
    (raw : Wire.Raw.Bytes) (caps : Caps)
    (cause : Terminal Session2.Legacy.Refusal Producer.CommandBytes.EncodeError LegacyDifferential.InboundError)
    (validCaps : allowed caps = true) (terminal : Entry2.enter adapter spec prior raw caps = .terminal cause) :
    ∃ decoded fault, Request2.decode raw = .ok decoded ∧
      Session2.prepare spec prior (Model.request decoded) = .internalFault fault ∧ cause = .fault fault := by
  apply enter_terminal_of_range_images adapter spec prior raw caps cause ?_ reject_error_outOfRange validCaps terminal
  intro metadata error failed
  obtain ⟨image,done⟩ := legacyMetadata_total metadata
  change Model.legacyMetadata metadata = .error error at failed
  rw [done] at failed
  contradiction
end LegacyWire.Entry2Laws
