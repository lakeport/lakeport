import LakeportWeb.Session2.AppRoutes
namespace Lakeport.Web.Session2
open Host Host.Protocol Host.Renderer Signals
open Lakeport.App

def nodeRoutes : TargetNode Term Term → List (Sum Term Term)
  | .element props => elementRouteTerms props
  | _ => []

theorem fromSingletons_label_source (targets : List (Target Term Term)) (label : Segment × TargetNode Term Term)
    (member : label ∈ (fromSingletons targets).labels) :
    ∃ target ∈ targets, label ∈ target.labels := by
  induction targets with
  | nil => simp [fromSingletons,Forest.labels] at member
  | cons head tail ih =>
      cases head with
      | nil =>
          obtain ⟨target,inside,found⟩ := ih (by simpa [fromSingletons,withSiblings] using member)
          exact ⟨target,by simp [inside],found⟩
      | node root kids rest =>
          simp only [fromSingletons,List.foldr_cons,withSiblings,Forest.labels,List.mem_cons,List.mem_append] at member
          rcases member with rootEq | inKids | inTail
          · exact ⟨.node root kids rest,by simp,by simp [Forest.labels,rootEq]⟩
          · exact ⟨.node root kids rest,by simp,by simp [Forest.labels,inKids]⟩
          · obtain ⟨target,inside,found⟩ := ih inTail
            exact ⟨target,by simp [inside],found⟩

/-- Neutral renderer traversal: a route on any lowered label came from that
    actual source View. Only the needed direction is claimed. -/
theorem lower_route_member (tree : ViewApi.View Term Term) (segment : Segment)
    (label : Segment × TargetNode Term Term) (route : Sum Term Term)
    (member : label ∈ (lower tree segment).labels) (payload : route ∈ nodeRoutes label.2) :
    route ∈ routeTerms tree := by
  cases tree with
  | text value =>
      simp [lower,Forest.labels] at member
      subst label
      simp [nodeRoutes] at payload
  | element props children =>
      simp only [lower,Forest.labels,List.mem_cons,List.append_nil] at member
      rcases member with root | child
      · subst label; simpa [nodeRoutes, routeTerms] using Or.inl payload
      · obtain ⟨target,targetMember,labelMember⟩ := fromSingletons_label_source _ label child
        obtain ⟨pair,pairMember,same⟩ := List.mem_map.mp targetMember
        subst target
        have inside := lower_route_member pair.val.2 pair.val.1 label route labelMember payload
        simp only [routeTerms, List.mem_append]
        exact Or.inr (List.mem_flatMap.mpr ⟨pair.val,pair.property,inside⟩)
termination_by sizeOf tree
decreasing_by
  have memberSize := List.sizeOf_lt_of_mem pair.property
  have component : sizeOf pair.val.2 < sizeOf pair.val := by cases pair.val; simp; omega
  simp_all
  omega
end Lakeport.Web.Session2
