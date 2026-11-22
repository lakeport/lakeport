import LakeportHost.Renderer.OriginalView

set_option pp.universes true
set_option pp.explicit true
#check @Lakeport.Host.Renderer.LegacyDomain.View.translate
#check @Lakeport.Host.Renderer.LegacyDomain.CheckedView
#check @Lakeport.Host.Renderer.LegacyDomain.lower_original
#check @Lakeport.Host.Renderer.LegacyDomain.reconcile_original
#check @Lakeport.Host.Renderer.LegacyDomain.prepare_original
#check @Lakeport.Host.Renderer.LegacyDomain.prepareViewChecked_exact_candidate_host_original
#print axioms Lakeport.Host.Renderer.LegacyDomain.View.translate
#print axioms Lakeport.Host.Renderer.LegacyDomain.lower_original
#print axioms Lakeport.Host.Renderer.LegacyDomain.mounted_image
#print axioms Lakeport.Host.Renderer.LegacyDomain.reconcile_original
#print axioms Lakeport.Host.Renderer.LegacyDomain.prepare_original
#print axioms Lakeport.Host.Renderer.LegacyDomain.prepareViewChecked_exact_candidate_host_original

namespace Lakeport.Host.Renderer.LegacyDomain
-- The syntax admits nested keyed/groups and arbitrary event/field types.
example (key : ViewApi.Identity) (s : String) :
    (View.rawKeyed [(key, .text s)] : View E F).translate =
    .element {} [(.keyed key, .text s)] := by simp [View.translate]

example (v : CheckedView E F) : v.translate.tree = v.tree.translate := rfl
example (v : CheckedView E F) : v.translate.tree.valid = true := v.translate.valid
end Lakeport.Host.Renderer.LegacyDomain
