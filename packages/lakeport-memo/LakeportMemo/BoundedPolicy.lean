import LakeportMemo.BoundedData
namespace Lakeport.Memo.Bounded
open Signals
theorem fits_iff (L : Limits) (e : Entry ds c) : fits L e = true ↔ Fits L e := by
 simp [fits,Fits,checkLength_eq,checkTerm_eq,checkEntry_eq,charge_isSome,and_assoc]

theorem prefix_sublist (L : Limits) (n w : Nat) (C : Cache ds) : (takePrefix L n w C).Sublist C := by
 induction C generalizing n w with
 | nil => cases n <;> simp [takePrefix]
 | cons e C ih =>
   cases n with
   | zero => simp [takePrefix]
   | succ n =>
     simp only [takePrefix]
     split
     · exact (ih n _).cons₂ e
     · exact List.nil_sublist _

theorem prefix_bounds (L : Limits) (n w : Nat) (C : Cache ds) :
 (takePrefix L n w C).length≤n ∧
 (∀ e∈takePrefix L n w C, e.2.footprint.length≤L.maxFootprint ∧ termWeight e.2.value.val≤L.maxPayload) ∧
 cacheWeight (takePrefix L n w C)≤w := by
 induction C generalizing n w with
 | nil => cases n <;> simp [takePrefix,cacheWeight]
 | cons e C ih =>
   cases n with
   | zero => simp [takePrefix,cacheWeight]
   | succ n =>
     simp only [takePrefix]
     split
     · rename_i guard
       have facts := Bool.and_eq_true_iff.mp guard
       have fit := (fits_iff L e.2).mp facts.1
       have weight : entryWeight e.2≤w := of_decide_eq_true facts.2
       have tail := ih n (w-entryWeight e.2)
       refine ⟨by simpa using Nat.succ_le_succ tail.1, ?_, ?_⟩
       · intro x member
         rcases List.mem_cons.mp member with rfl | member
         · exact ⟨fit.1,fit.2.1⟩
         · exact tail.2.1 x member
       · simp only [cacheWeight,List.map_cons,List.sum_cons]
         have := tail.2.2; unfold cacheWeight at this; omega
     · simp [cacheWeight]

theorem eraseKey_mem : e∈eraseKey h C ↔ e∈C ∧ e.2.handle.val≠h := by simp [eraseKey]

theorem admit_member (member : x∈admit L e C) : x=e ∨ x∈C := by
 unfold admit at member
 split at member
 · rcases List.mem_cons.mp member with rfl | member
   · exact Or.inl rfl
   · exact Or.inr ((eraseKey_mem.mp ((prefix_sublist _ _ _ _).subset member)).1)
 · exact Or.inr member

theorem admit_reject (guard : ¬(fits L e.2=true ∧ 0<L.maxEntries)) : admit L e C=C := by
 simp [admit,guard]

theorem admit_head (guard : fits L e.2=true ∧ 0<L.maxEntries) :
 admit L e C=e::takePrefix L (L.maxEntries-1) (L.maxWeight-entryWeight e.2) (eraseKey e.2.handle.val C) := by
 simp [admit,guard]

theorem admit_within (old : Within L C) : Within L (admit L e C) := by
 unfold admit
 split
 · rename_i guard
   have facts := Bool.and_eq_true_iff.mp guard
   have fit := (fits_iff L e.2).mp facts.1
   have room : 0<L.maxEntries := of_decide_eq_true facts.2
   have bounds := prefix_bounds L (L.maxEntries-1) (L.maxWeight-entryWeight e.2) (eraseKey e.2.handle.val C)
   refine ⟨by simp only [List.length_cons]; omega,?_,?_⟩
   · intro x member
     rcases List.mem_cons.mp member with rfl | member
     · exact ⟨fit.1,fit.2.1⟩
     · exact bounds.2.1 x member
   · simp only [cacheWeight,List.map_cons,List.sum_cons]
     have weight := fit.2.2; have := bounds.2.2; unfold cacheWeight at this; omega
 · exact old

theorem admit_valid (valid : CacheValid g R C) (entry : EntryValid g R e.2) :
 CacheValid g R (admit L e C) := by
 intro x member
 rcases admit_member member with rfl | member
 · exact entry
 · exact valid x member

theorem admit_unique (old : KeysUnique C) : KeysUnique (admit L e C) := by
 unfold admit
 split
 · unfold KeysUnique
   rw [List.map_cons,List.nodup_cons]
   constructor
   · intro member
     obtain ⟨x,hx,eq⟩ := List.mem_map.mp member
     have erased := eraseKey_mem.mp ((prefix_sublist _ _ _ _).subset hx)
     exact erased.2 eq
   · exact old.sublist (((prefix_sublist _ _ _ _).trans (List.filter_sublist)).map (fun e=>e.2.handle.val))
 · exact old

theorem cacheWeight_sublist (sub : C'.Sublist C) : cacheWeight C'≤cacheWeight C := by
 induction sub with
 | slnil => exact Nat.le_refl _
 | cons e sub ih => simp only [cacheWeight,List.map_cons,List.sum_cons] at *; omega
 | cons_cons e sub ih => simp only [cacheWeight,List.map_cons,List.sum_cons] at *; omega

theorem within_sublist (old : Within L C) (sub : C'.Sublist C) : Within L C' :=
 ⟨Nat.le_trans sub.length_le old.1,
  (fun e member=>old.2.1 e (sub.subset member)),
  Nat.le_trans (cacheWeight_sublist sub) old.2.2⟩

theorem prefix_identity (length : C.length≤n) (weight : cacheWeight C≤w)
    (all : ∀ e∈C, Fits L e.2) : takePrefix L n w C=C := by
 induction C generalizing n w with
 | nil => cases n <;> rfl
 | cons e C ih =>
   cases n with
   | zero => simp at length
   | succ n =>
     have fit := (fits_iff L e.2).mpr (all e (by simp))
     have sum : cacheWeight (e::C)=entryWeight e.2+cacheWeight C := rfl
     have head : entryWeight e.2≤w := by omega
     simp only [takePrefix,fit,head,decide_true,Bool.and_self,ite_true]
     congr 1
     exact ih (by simpa using length) (by omega) (fun x hx=>all x (by simp [hx]))

theorem empty_within (L : Limits) : Within L ([] : Cache ds) := by simp [Within,cacheWeight]
theorem empty_unique : KeysUnique ([] : Cache ds) := by simp [KeysUnique]

theorem clamp_within (L : Limits) (C : Cache ds) : Within L (clamp L C) := by
 induction C with
 | nil => exact empty_within L
 | cons e C ih => exact admit_within ih

theorem clamp_unique (L : Limits) (C : Cache ds) : KeysUnique (clamp L C) := by
 induction C with
 | nil => exact empty_unique
 | cons e C ih => exact admit_unique ih

theorem clamp_subset (member : e∈clamp L C) : e∈C := by
 induction C with
 | nil => simp [clamp] at member
 | cons x C ih =>
   rcases admit_member member with rfl | member
   · simp
   · exact List.mem_cons_of_mem _ (ih member)

theorem clamp_valid (valid : CacheValid g R C) : CacheValid g R (clamp L C) :=
 fun e member=>valid e (clamp_subset member)

theorem clamp_identity (within : Within L C) (unique : KeysUnique C) : clamp L C=C := by
 induction C with
 | nil => rfl
 | cons e C ih =>
   have tailWithin := within_sublist within (List.Sublist.cons _ (List.Sublist.refl C))
   have keys : e.2.handle.val ∉ C.map (fun e=>e.2.handle.val) ∧ KeysUnique C := by
     simpa only [KeysUnique,List.map_cons,List.nodup_cons] using unique
   have tailEq := ih tailWithin keys.2
   have erased : eraseKey e.2.handle.val C=C := by
     apply List.filter_eq_self.mpr
     intro x hx
     simp only [bne_iff_ne]
     intro eq
     exact keys.1 (List.mem_map.mpr ⟨x,hx,eq⟩)
   have weight : entryWeight e.2+cacheWeight C≤L.maxWeight := within.2.2
   have fit : Fits L e.2 := ⟨(within.2.1 e (by simp)).1,(within.2.1 e (by simp)).2,by omega⟩
   have room : 0<L.maxEntries := by have := within.1; simp only [List.length_cons] at this; omega
   change admit L e (clamp L C)=e::C
   rw [tailEq,admit_head ⟨(fits_iff L e.2).mpr fit,room⟩,erased]
   congr 1
   apply prefix_identity
   · have := within.1; simp only [List.length_cons] at this; omega
   · omega
   · intro x hx
     have h := tailWithin.2.1 x hx
     have ew : entryWeight x.2≤cacheWeight C := by
       have sub : [x].Sublist C := List.singleton_sublist.mpr hx
       exact cacheWeight_sublist sub
     exact ⟨h.1,h.2,by have := tailWithin.2.2; omega⟩

theorem rebase_within (within : Within L C) : Within L (rawRebase g g' C) :=
 within_sublist within (rebase_sublist _ _ _)

theorem rebase_unique (unique : KeysUnique C) : KeysUnique (rawRebase g g' C) :=
 unique.sublist ((rebase_sublist _ _ _).map _)

theorem prefix_isPrefix (L : Limits) (n w : Nat) (C : Cache ds) :
 (takePrefix L n w C).IsPrefix C := by
 induction C generalizing n w with
 | nil => cases n <;> simp [takePrefix]
 | cons e C ih =>
   cases n with
   | zero => simp [takePrefix]
   | succ n =>
     simp only [takePrefix]
     split
     · exact List.cons_prefix_cons.mpr ⟨rfl,ih n _⟩
     · exact List.nil_prefix

theorem prefix_maximal (pref : P.IsPrefix C) (length : P.length≤n)
 (weight : cacheWeight P≤w) (all : ∀ e∈P,Fits L e.2) :
 P.length≤(takePrefix L n w C).length := by
 induction C generalizing P n w with
 | nil => cases P <;> simp_all
 | cons e C ih =>
   cases P with
   | nil => exact Nat.zero_le _
   | cons x P =>
     obtain ⟨eq,prefTail⟩ := List.cons_prefix_cons.mp pref
     subst x
     cases n with
     | zero => simp at length
     | succ n =>
       have fit := (fits_iff L e.2).mpr (all e (by simp))
       have sum : cacheWeight (e::P)=entryWeight e.2+cacheWeight P := rfl
       have head : entryWeight e.2≤w := by omega
       simp only [takePrefix,fit,head,decide_true,Bool.and_self,ite_true,List.length_cons]
       apply Nat.succ_le_succ
       exact ih prefTail (by simpa using length) (by omega) (fun x hx=>all x (by simp [hx]))

theorem admit_room {e : (c : DataCode) × Entry ds c} {C : Cache ds} (guard : fits L e.2=true ∧ 0<L.maxEntries)
 (length : (eraseKey e.2.handle.val C).length≤L.maxEntries-1)
 (weight : cacheWeight (eraseKey e.2.handle.val C)≤L.maxWeight-entryWeight e.2)
 (all : ∀ x∈eraseKey e.2.handle.val C,Fits L x.2) :
 admit L e C=e::eraseKey e.2.handle.val C := by
 rw [admit_head guard,prefix_identity length weight all]

theorem eraseKey_cons (h : RawHandle) (e : (c : DataCode) × Entry ds c) (C : Cache ds) :
 eraseKey h (e::C)=if e.2.handle.val=h then eraseKey h C else e::eraseKey h C := by
 by_cases eq : e.2.handle.val=h <;> simp [eraseKey,eq]

theorem lookup_cons_self (e : Entry ds c) : lookup e.handle (⟨c,e⟩::C)=some e := by
 simp [lookup]

theorem lookup_erase_same (h : TypedHandle c) (C : Cache ds) : lookup h (eraseKey h.val C)=none := by
 induction C with
 | nil => rfl
 | cons head C ih =>
   rcases head with ⟨code,e⟩
   rw [eraseKey_cons]
   split
   · exact ih
   · rename_i neq
     simp only [lookup]
     split
     · rename_i codeEq
       subst code
       split
       · rename_i matched
         exact False.elim (neq (congrArg Subtype.val matched))
       · exact ih
     · exact ih

theorem admit_lookup_head {e : Entry ds c} {C : Cache ds} (guard : fits L e=true ∧ 0<L.maxEntries) :
 lookup e.handle (admit L ⟨c,e⟩ C)=some e := by
 rw [admit_head (e:=⟨c,e⟩) (C:=C) guard]
 exact lookup_cons_self e


end Lakeport.Memo.Bounded
