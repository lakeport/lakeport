import Domain.WireLp1
/-!
# Codec laws (proof-only)

Kernel-checked laws for the LP1 v2 wire codec in `Domain.WireLp1`: lossless field escaping,
delimiter freedom, separator split/join inversion, typed field codecs, structured frame round trip
for every record kind, and batch (multi-line) round trip.
-/
namespace Harbor.Wire
open LakeportEffects

/-! ## Escaping -/

theorem unescapeChars_cons_ne (c : Char) (cs : List Char) (h : c ≠ '\\') :
    unescapeChars (c :: cs) = c :: unescapeChars cs := by
  cases cs with
  | nil => simp [unescapeChars]
  | cons d ds =>
    rw [unescapeChars.eq_def]
    split
    · rename_i heq; injection heq with h1 _; exact absurd h1 h
    · rename_i heq; injection heq with h1 h2; subst h1; subst h2; rfl
    · rename_i heq; cases heq

theorem unescape_escapeChar_append (c : Char) (rest : List Char) :
    unescapeChars (escapeChar c ++ rest) = c :: unescapeChars rest := by
  unfold escapeChar
  by_cases hb : c = '\\'
  · subst hb; simp [unescapeChars]
  · by_cases ht : c = '\t'
    · subst ht; simp [unescapeChars]
    · by_cases hn : c = '\n'
      · subst hn; simp [unescapeChars]
      · simp only [hb, ht, hn, ite_false, List.singleton_append]
        exact unescapeChars_cons_ne c rest hb

/-- 1. Field escaping is lossless on character lists. -/
theorem unescapeChars_escapeChars (cs : List Char) : unescapeChars (escapeChars cs) = cs := by
  induction cs with
  | nil => rfl
  | cons c cs ih => simp [escapeChars, unescape_escapeChar_append, ih]

/-- 2. Field escaping is lossless on strings. -/
theorem unescapeField_escapeField (s : String) : unescapeField (escapeField s) = s := by
  simp [escapeField, unescapeField, unescapeChars_escapeChars]

theorem escapeChar_no_tab (c : Char) : '\t' ∉ escapeChar c := by
  unfold escapeChar
  by_cases hb : c = '\\' <;> by_cases ht : c = '\t' <;> by_cases hn : c = '\n' <;>
    simp_all [eq_comm]

theorem escapeChar_no_newline (c : Char) : '\n' ∉ escapeChar c := by
  unfold escapeChar
  by_cases hb : c = '\\' <;> by_cases ht : c = '\t' <;> by_cases hn : c = '\n' <;>
    simp_all [eq_comm]

/-- 3. An escaped field never contains a tab. -/
theorem escapeChars_no_tab (cs : List Char) : '\t' ∉ escapeChars cs := by
  induction cs with
  | nil => simp [escapeChars]
  | cons c cs ih => simp only [escapeChars, List.mem_append, not_or]; exact ⟨escapeChar_no_tab c, ih⟩

/-- 4. An escaped field never contains a newline. -/
theorem escapeChars_no_newline (cs : List Char) : '\n' ∉ escapeChars cs := by
  induction cs with
  | nil => simp [escapeChars]
  | cons c cs ih => simp only [escapeChars, List.mem_append, not_or]; exact ⟨escapeChar_no_newline c, ih⟩

/-- 5. Delimiter freedom on strings: an escaped field contains neither tab nor newline. -/
theorem escapeField_delimiter_free (s : String) :
    '\t' ∉ (escapeField s).toList ∧ '\n' ∉ (escapeField s).toList := by
  simp only [escapeField, String.toList_ofList]
  exact ⟨escapeChars_no_tab _, escapeChars_no_newline _⟩

/-! ## Split / join -/

theorem splitSep_ne_nil (sep : Char) (cs : List Char) : splitSep sep cs ≠ [] := by
  cases cs with
  | nil => simp [splitSep]
  | cons c cs =>
    unfold splitSep
    split
    · simp
    · generalize splitSep sep cs = r
      cases r <;> simp [consHead]

theorem splitSep_append_free (sep : Char) (x rest : List Char) (hx : sep ∉ x) :
    splitSep sep (x ++ rest) =
      match splitSep sep rest with
      | [] => [x]
      | y :: ys => (x ++ y) :: ys := by
  induction x with
  | nil =>
    simp only [List.nil_append]
    generalize hr : splitSep sep rest = r
    cases r with
    | nil => exact absurd hr (splitSep_ne_nil sep rest)
    | cons y ys => rfl
  | cons c x ih =>
    simp only [List.mem_cons, not_or] at hx
    have hc : c ≠ sep := fun h => hx.1 (h ▸ rfl)
    simp only [List.cons_append, splitSep, hc, ite_false]
    rw [ih hx.2]
    generalize hr : splitSep sep rest = r
    cases r with
    | nil => exact absurd hr (splitSep_ne_nil sep rest)
    | cons y ys => simp [consHead]

theorem splitSep_free (sep : Char) (x : List Char) (hx : sep ∉ x) : splitSep sep x = [x] := by
  have h := splitSep_append_free sep x [] hx
  simp only [List.append_nil] at h
  rw [h]
  simp [splitSep]

theorem splitSep_free_sep (sep : Char) (x rest : List Char) (hx : sep ∉ x) :
    splitSep sep (x ++ sep :: rest) = x :: splitSep sep rest := by
  rw [splitSep_append_free sep x (sep :: rest) hx]
  simp [splitSep]

/-- 6. Splitting inverts joining for any non-empty list of separator-free chunks. -/
theorem splitSep_joinSep (sep : Char) (xs : List (List Char)) (hne : xs ≠ [])
    (hfree : ∀ x ∈ xs, sep ∉ x) : splitSep sep (joinSep sep xs) = xs := by
  induction xs with
  | nil => exact absurd rfl hne
  | cons x rest ih =>
    cases rest with
    | nil => simp only [joinSep]; exact splitSep_free sep x (hfree x (by simp))
    | cons y ys =>
      simp only [joinSep]
      rw [splitSep_free_sep sep x _ (hfree x (by simp))]
      rw [show joinSep sep (y :: ys) = joinSep sep (y :: ys) from rfl]
      rw [ih (by simp) (fun z hz => hfree z (List.mem_cons_of_mem _ hz))]

/-- 7. Field lists round-trip through one escaped, tab-joined record. -/
theorem decodeFields_encodeFields (fs : List String) (hne : fs ≠ []) :
    decodeFields (encodeFields fs) = fs := by
  unfold decodeFields encodeFields
  rw [String.toList_ofList, splitSep_joinSep]
  · simp [List.map_map, Function.comp_def, unescapeChars_escapeChars]
  · simpa using hne
  · intro x hx
    simp only [List.mem_map] at hx
    obtain ⟨f, _, rfl⟩ := hx
    exact escapeChars_no_tab _

/-! ## Typed field codecs -/

theorem parseBool_boolField (b : Bool) : parseBool? (boolField b) = some b := by
  cases b <;> rfl

theorem ofSlug_slug (t : ForumTag) : ForumTag.ofSlug? t.slug = some t := by
  cases t <;> rfl

theorem slug_comma_free (t : ForumTag) : ',' ∉ t.slug.toList := by
  cases t <;> decide

theorem slug_ne_nil (t : ForumTag) : t.slug.toList ≠ [] := by
  cases t <;> decide

theorem mapM_slugs (ts : List ForumTag) :
    (ts.map fun t => t.slug.toList).mapM (fun x => ForumTag.ofSlug? (String.ofList x)) = some ts := by
  induction ts with
  | nil => rfl
  | cons t ts ih => simp [List.mapM_cons, ofSlug_slug, ih]

/-- 8. Forum tag lists (including the empty list) round-trip through their comma field. -/
theorem decodeTags_encodeTags (ts : List ForumTag) : decodeTags (encodeTags ts) = some ts := by
  unfold decodeTags encodeTags
  rw [String.toList_ofList]
  cases ts with
  | nil => rfl
  | cons t rest =>
    have hne : joinSep ',' ((t :: rest).map fun t => t.slug.toList) ≠ [] := by
      cases rest with
      | nil => simpa [joinSep] using slug_ne_nil t
      | cons u us =>
        simp only [List.map_cons, joinSep]
        intro h
        exact slug_ne_nil t (List.append_eq_nil_iff.mp h).1
    split
    · rename_i h; exact absurd h hne
    · rw [splitSep_joinSep]
      · exact mapM_slugs _
      · simp
      · intro x hx
        simp only [List.mem_map] at hx
        obtain ⟨u, _, rfl⟩ := hx
        exact slug_comma_free u

/-! ## Structured frames -/

theorem fields_ne_nil (f : Frame) : f.fields ≠ [] := by
  cases f <;> simp [Frame.fields]

/-- 9. Every structured record survives `ofFields ∘ fields`. -/
theorem ofFields_fields (f : Frame) : Frame.ofFields f.fields = some f := by
  cases f <;>
    simp [Frame.fields, Frame.ofFields, parseDecimalNat?_repr, parseBool_boolField,
      decodeTags_encodeTags]

/-- 10. LP1 v2 frame round trip: `decode (encode f) = some f` for messages, thread replies, forum
    posts (tags and solved bit), reactions, pins, solved toggles, ACKs and every other record. -/
theorem decode_encode (f : Frame) : decode (encode f) = some f := by
  unfold decode encode
  rw [decodeFields_encodeFields _ (fields_ne_nil f), ofFields_fields]

theorem encodeFields_no_newline (fs : List String) : '\n' ∉ (encodeFields fs).toList := by
  unfold encodeFields
  rw [String.toList_ofList]
  generalize hxs : fs.map (fun f => escapeChars f.toList) = xs
  have hfree : ∀ x ∈ xs, '\n' ∉ x := by
    intro x hx
    rw [← hxs] at hx
    simp only [List.mem_map] at hx
    obtain ⟨f, _, rfl⟩ := hx
    exact escapeChars_no_newline _
  clear hxs
  induction xs with
  | nil => simp [joinSep]
  | cons x rest ih =>
    cases rest with
    | nil => simpa [joinSep] using hfree x (by simp)
    | cons y ys =>
      simp only [joinSep, List.mem_append, List.mem_cons, not_or]
      refine ⟨hfree x (by simp), by decide, ?_⟩
      exact ih (fun z hz => hfree z (List.mem_cons_of_mem _ hz))

/-- 11. An encoded record is a single line. -/
theorem encode_single_line (f : Frame) : '\n' ∉ (encode f).toList :=
  encodeFields_no_newline _

/-- 12. Batch round trip: a newline-joined batch of records decodes to exactly that batch. -/
theorem decodeLines_encodeLines (fs : List Frame) : decodeLines (encodeLines fs) = fs := by
  unfold decodeLines encodeLines
  rw [String.toList_ofList]
  cases fs with
  | nil => simp [joinSep, splitSep, decode, decodeFields, Frame.ofFields, unescapeChars]
  | cons f rest =>
    rw [splitSep_joinSep]
    · simp only [List.filterMap_map, Function.comp_def, String.ofList_toList, decode_encode]
      simp
    · simp
    · intro x hx
      simp only [List.mem_map] at hx
      obtain ⟨g, _, rfl⟩ := hx
      exact encode_single_line g

end Harbor.Wire
