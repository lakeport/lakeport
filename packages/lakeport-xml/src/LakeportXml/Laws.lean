import LakeportXml.Monoid
import LakeportXml.Serializer
import LakeportXml.Parser
import LakeportXml.Tape
import LakeportXml.Stream
import LakeportXml.Codec
/-!
# `LakeportXml.Laws` — Kernel-Verified Monoid, Stack, Escape Bijection, Codec & XXE Laws

Pure Lean 4 `Init` only (`0 sorry`, `0 axiom`, `0 unsafe`, `0 partial`, `0 Float`).

1. **XML Lexical Transition Monoid (`XmlLexTrans`)**: associativity, left/right identity,
   append homomorphism, and arbitrary chunk-partition equivalence.
2. **Bicyclic Tag-Depth Stack Monoid (`TagStackSummary`)**: associativity, left/right identity,
   append homomorphism, and arbitrary chunk-partition equivalence.
3. **Entity Escape Bijection**: `unescapeXmlEntities (escapeXmlText s) = .ok s` for all `s : String`.
4. **`LawfulXmlCodec` (`fromXml (toXml x) = .ok x`)**: kernel-proved for `Bool`, `Nat`, `Int`,
   `UInt8`, `UInt16`, `UInt32`, `UInt64`, `String`, `Option α`, `List α`, `Array α`, `α × β`,
   `XmlNode`, and `XmlDocument`.
5. **Concrete XXE/DTD Rejection & Non-Vacuous Round-Trip / Parallel-Sequential Parity Theorems**.
-/
namespace LakeportXml

/-! ## 1. XML Lexical Transition Monoid (`XmlLexTrans`) Laws -/

namespace XmlLexTrans

theorem eval_ofFn (f : XmlLexState → XmlLexState) (s : XmlLexState) :
    (ofFn f).eval s = f s := by
  cases s <;> rfl

theorem ext {a b : XmlLexTrans} (h : ∀ s, a.eval s = b.eval s) : a = b := by
  cases a
  cases b
  simp only [mk.injEq]
  exact ⟨h .content, h .ltSeen, h .ltBang, h .pi, h .inTag, h .attrDQ, h .attrSQ, h .piQ,
         h .ltBangDash, h .comment, h .commentDash1, h .commentDash2,
         h .cdata1, h .cdata2, h .cdata3, h .cdata4, h .cdata5, h .cdata6,
         h .cdata, h .cdataBracket1, h .cdataBracket2, h .decl⟩

theorem eval_id (s : XmlLexState) : XmlLexTrans.id.eval s = s :=
  eval_ofFn (fun x => x) s

theorem eval_comp (a b : XmlLexTrans) (s : XmlLexState) :
    (a.comp b).eval s = b.eval (a.eval s) :=
  eval_ofFn (fun x => b.eval (a.eval x)) s

theorem comp_assoc (a b c : XmlLexTrans) :
    (a.comp b).comp c = a.comp (b.comp c) :=
  ext (fun s => by simp only [eval_comp])

theorem id_comp (a : XmlLexTrans) :
    XmlLexTrans.id.comp a = a :=
  ext (fun s => by simp only [eval_comp, eval_id])

theorem comp_id (a : XmlLexTrans) :
    a.comp XmlLexTrans.id = a :=
  ext (fun s => by simp only [eval_comp, eval_id])

end XmlLexTrans

theorem xmlLexSummarizeList_nil :
    xmlLexSummarizeList [] = XmlLexTrans.id := rfl

theorem xmlLexSummarizeList_append (xs ys : List UInt8) :
    xmlLexSummarizeList (xs ++ ys) =
      XmlLexTrans.comp (xmlLexSummarizeList xs) (xmlLexSummarizeList ys) := by
  induction xs with
  | nil =>
    simp only [List.nil_append, xmlLexSummarizeList, XmlLexTrans.id_comp]
  | cons x xs ih =>
    simp only [List.cons_append, xmlLexSummarizeList, ih, XmlLexTrans.comp_assoc]

theorem xmlLexSummarizeChunks_eq_flatten (chunks : List (List UInt8)) :
    xmlLexSummarizeChunks chunks = xmlLexSummarizeList chunks.flatten := by
  induction chunks with
  | nil => rfl
  | cons c cs ih =>
    simp only [xmlLexSummarizeChunks, List.flatten_cons, xmlLexSummarizeList_append, ih]

theorem xmlLexParallelPartition_equiv (chunks₁ chunks₂ : List (List UInt8))
    (h : chunks₁.flatten = chunks₂.flatten) :
    xmlLexSummarizeChunks chunks₁ = xmlLexSummarizeChunks chunks₂ := by
  rw [xmlLexSummarizeChunks_eq_flatten, xmlLexSummarizeChunks_eq_flatten, h]

/-! ## 2. Bicyclic Tag-Depth Stack Monoid (`TagStackSummary`) Laws -/

namespace TagStackSummary

theorem empty_combine (a : TagStackSummary) :
    empty.combine a = a := by
  rcases a with ⟨c, o⟩
  simp [empty, combine]

theorem combine_empty (a : TagStackSummary) :
    a.combine empty = a := by
  rcases a with ⟨c, o⟩
  by_cases ho : o ≤ 0 <;> simp [empty, combine, ho] <;> omega

theorem combine_assoc (a b c : TagStackSummary) :
    (a.combine b).combine c = a.combine (b.combine c) := by
  rcases a with ⟨ac, ao⟩
  rcases b with ⟨bc, bo⟩
  rcases c with ⟨cc, co⟩
  by_cases h1 : ao ≤ bc <;> by_cases h2 : bo ≤ cc
  · have h3 : ao ≤ bc + (cc - bo) := by omega
    simp [combine, h1, h2, h3]
    omega
  · simp [combine, h1, h2]
  · by_cases h3 : ao - bc + bo ≤ cc
    · have h4 : ao ≤ bc + (cc - bo) := by omega
      simp [combine, h1, h2, h3, h4]
      omega
    · have h4 : ¬ (ao ≤ bc + (cc - bo)) := by omega
      simp [combine, h1, h2, h3, h4]
      omega
  · have h3 : ¬ (ao - bc + bo ≤ cc) := by omega
    simp [combine, h1, h2, h3]
    omega

end TagStackSummary

theorem tagStackSummarizeList_nil :
    tagStackSummarizeList [] = TagStackSummary.empty := rfl

theorem tagStackSummarizeList_append (xs ys : List TagStackEvent) :
    tagStackSummarizeList (xs ++ ys) =
      TagStackSummary.combine (tagStackSummarizeList xs) (tagStackSummarizeList ys) := by
  induction xs with
  | nil =>
    simp only [List.nil_append, tagStackSummarizeList, TagStackSummary.empty_combine]
  | cons e es ih =>
    simp only [List.cons_append, tagStackSummarizeList, ih, TagStackSummary.combine_assoc]

theorem tagStackSummarizeChunks_eq_flatten (chunks : List (List TagStackEvent)) :
    tagStackSummarizeChunks chunks = tagStackSummarizeList chunks.flatten := by
  induction chunks with
  | nil => rfl
  | cons c cs ih =>
    simp only [tagStackSummarizeChunks, List.flatten_cons, tagStackSummarizeList_append, ih]

/-! ## 3. XML Entity Escape / Unescape Bijection Laws -/

theorem unescapeXmlChars_escapeXmlChars (cs : List Char) :
    unescapeXmlChars (escapeXmlChars cs) = .ok cs := by
  induction cs with
  | nil =>
    simp [escapeXmlChars, unescapeXmlChars]
  | cons c rest ih =>
    by_cases hAmp : c = '&'
    · subst hAmp
      simp [escapeXmlChars, unescapeXmlChars, Bind.bind, Except.bind, Pure.pure, Except.pure, ih]
    · by_cases hLt : c = '<'
      · subst hLt
        simp [escapeXmlChars, unescapeXmlChars, Bind.bind, Except.bind, Pure.pure, Except.pure, ih]
      · by_cases hGt : c = '>'
        · subst hGt
          simp [escapeXmlChars, unescapeXmlChars, Bind.bind, Except.bind, Pure.pure, Except.pure, ih]
        · by_cases hQuot : c = '"'
          · subst hQuot
            simp [escapeXmlChars, unescapeXmlChars, Bind.bind, Except.bind, Pure.pure, Except.pure, ih]
          · by_cases hApos : c = '\''
            · subst hApos
              simp [escapeXmlChars, unescapeXmlChars, Bind.bind, Except.bind, Pure.pure, Except.pure, ih]
            · have hesc : escapeXmlChars (c :: rest) = c :: escapeXmlChars rest := by
                rw [escapeXmlChars.eq_def]
                split <;> simp_all
              have hunesc : unescapeXmlChars (c :: escapeXmlChars rest) =
                  (do let tail ← unescapeXmlChars (escapeXmlChars rest); return c :: tail) := by
                simp [unescapeXmlChars, hAmp]
              rw [hesc, hunesc, ih]
              rfl

theorem unescapeXmlEntities_escapeXmlText (s : String) :
    unescapeXmlEntities (escapeXmlText s) = .ok s := by
  unfold unescapeXmlEntities escapeXmlText
  rw [String.toList_ofList, unescapeXmlChars_escapeXmlChars]
  simp [Bind.bind, Except.bind, Pure.pure, Except.pure, String.ofList_toList]

/-! ## 4. Verified Scalar Number Round-Trip Lemmas & `LawfulXmlCodec` Instances -/

theorem xmlCharDigit?_xmlDigitChar {d : Nat} (hd : d < 10) :
    xmlCharDigit? (xmlDigitChar d) = some d := by
  match d, hd with
  | 0, _ => rfl
  | 1, _ => rfl
  | 2, _ => rfl
  | 3, _ => rfl
  | 4, _ => rfl
  | 5, _ => rfl
  | 6, _ => rfl
  | 7, _ => rfl
  | 8, _ => rfl
  | 9, _ => rfl
  | _ + 10, hd => omega

theorem xmlNatToDigits_ne_nil (n : Nat) : xmlNatToDigits n ≠ [] := by
  rw [xmlNatToDigits]
  split <;> simp

theorem xmlNatToDigits_head_ne_minus (n : Nat) (cs : List Char) :
    xmlNatToDigits n ≠ '-' :: cs := by
  induction n using Nat.strongRecOn generalizing cs with
  | ind k ih =>
    rw [xmlNatToDigits]
    split
    · rename_i hlt
      intro heq
      injection heq with hhead _
      match k, hlt with
      | 0, _ => cases hhead
      | 1, _ => cases hhead
      | 2, _ => cases hhead
      | 3, _ => cases hhead
      | 4, _ => cases hhead
      | 5, _ => cases hhead
      | 6, _ => cases hhead
      | 7, _ => cases hhead
      | 8, _ => cases hhead
      | 9, _ => cases hhead
      | _ + 10, hlt => omega
    · rename_i hge
      cases hd : xmlNatToDigits (k / 10) with
      | nil => exact absurd hd (xmlNatToDigits_ne_nil (k / 10))
      | cons d ds =>
        simp only [List.cons_append]
        intro heq
        injection heq with h1 _
        subst h1
        exact ih (k / 10) (by omega) ds hd

theorem xmlParseDigitsAcc_append (cs₁ cs₂ : List Char) (acc : Nat) :
    xmlParseDigitsAcc (cs₁ ++ cs₂) acc =
      match xmlParseDigitsAcc cs₁ acc with
      | some a => xmlParseDigitsAcc cs₂ a
      | none => none := by
  induction cs₁ generalizing acc with
  | nil => rfl
  | cons c cs ih =>
    simp only [List.cons_append, xmlParseDigitsAcc]
    cases xmlCharDigit? c with
    | none => rfl
    | some d => exact ih (acc * 10 + d)

theorem xmlParseDigitsAcc_xmlNatToDigits (n : Nat) :
    xmlParseDigitsAcc (xmlNatToDigits n) 0 = some n := by
  induction n using Nat.strongRecOn with
  | ind k ih =>
    rw [xmlNatToDigits]
    split
    · rename_i hlt
      rw [xmlParseDigitsAcc, xmlCharDigit?_xmlDigitChar hlt]
      simp [xmlParseDigitsAcc]
    · rename_i hge
      have ihDiv : xmlParseDigitsAcc (xmlNatToDigits (k / 10)) 0 = some (k / 10) :=
        ih (k / 10) (by omega)
      have hmod : k % 10 < 10 := by omega
      rw [xmlParseDigitsAcc_append, ihDiv]
      dsimp only
      rw [xmlParseDigitsAcc, xmlCharDigit?_xmlDigitChar hmod]
      dsimp only [xmlParseDigitsAcc]
      congr 1
      omega

theorem xmlParseNat?_xmlFormatNat (n : Nat) :
    xmlParseNat? (xmlFormatNat n) = some n := by
  unfold xmlParseNat? xmlFormatNat
  rw [String.toList_ofList]
  cases h : xmlNatToDigits n with
  | nil => exact absurd h (xmlNatToDigits_ne_nil n)
  | cons c cs =>
    dsimp only
    rw [← h]
    exact xmlParseDigitsAcc_xmlNatToDigits n

theorem xmlParseInt?_xmlFormatInt (i : Int) :
    xmlParseInt? (xmlFormatInt i) = some i := by
  cases i with
  | ofNat n =>
    unfold xmlFormatInt xmlParseInt? xmlFormatNat
    rw [String.toList_ofList]
    cases h : xmlNatToDigits n with
    | nil => exact absurd h (xmlNatToDigits_ne_nil n)
    | cons c cs =>
      have hne : c ≠ '-' := by
        intro hc
        subst hc
        exact xmlNatToDigits_head_ne_minus n cs h
      have hparse : xmlParseDigitsAcc (c :: cs) 0 = some n := by
        rw [← h]
        exact xmlParseDigitsAcc_xmlNatToDigits n
      cases cs with
      | nil => simp [hne, hparse]
      | cons c2 cs2 => simp [hne, hparse]
  | negSucc k =>
    unfold xmlFormatInt xmlParseInt?
    rw [String.toList_ofList]
    cases h : xmlNatToDigits (k + 1) with
    | nil => exact absurd h (xmlNatToDigits_ne_nil (k + 1))
    | cons c cs =>
      have hparse : xmlParseDigitsAcc (c :: cs) 0 = some (k + 1) := by
        rw [← h]
        exact xmlParseDigitsAcc_xmlNatToDigits (k + 1)
      simp [hparse]

/-! ### `FromXmlAttr` / `ToXmlAttr` Round-Trip Theorems -/

theorem fromXmlAttr_toXmlAttr_string (s : String) :
    fromXmlAttr (toXmlAttr s) = .ok s := rfl

theorem fromXmlAttr_toXmlAttr_bool (b : Bool) :
    fromXmlAttr (toXmlAttr b) = .ok b := by
  cases b <;> rfl

theorem fromXmlAttr_toXmlAttr_nat (n : Nat) :
    fromXmlAttr (toXmlAttr n) = .ok n := by
  simp [toXmlAttr, fromXmlAttr, ToXmlAttr.toXmlAttr, FromXmlAttr.fromXmlAttr, xmlParseNat?_xmlFormatNat]

theorem fromXmlAttr_toXmlAttr_int (i : Int) :
    fromXmlAttr (toXmlAttr i) = .ok i := by
  simp [toXmlAttr, fromXmlAttr, ToXmlAttr.toXmlAttr, FromXmlAttr.fromXmlAttr, xmlParseInt?_xmlFormatInt]

/-! ### `LawfulXmlCodec` Instances & Round-Trip Theorems -/

instance lawfulXmlCodecXmlNode : LawfulXmlCodec XmlNode where
  fromXml_toXml _ := rfl

instance lawfulXmlCodecBool : LawfulXmlCodec Bool where
  fromXml_toXml b := by
    cases b <;> rfl

instance lawfulXmlCodecNat : LawfulXmlCodec Nat where
  fromXml_toXml n := by
    simp [ToXml.toXml, FromXml.fromXml, xmlExpectScalarElem, xmlExtractScalarList,
          Bind.bind, Except.bind, xmlParseNat?_xmlFormatNat]

instance lawfulXmlCodecInt : LawfulXmlCodec Int where
  fromXml_toXml i := by
    simp [ToXml.toXml, FromXml.fromXml, xmlExpectScalarElem, xmlExtractScalarList,
          Bind.bind, Except.bind, xmlParseInt?_xmlFormatInt]

instance lawfulXmlCodecUInt8 : LawfulXmlCodec UInt8 where
  fromXml_toXml u := by
    simp [ToXml.toXml, FromXml.fromXml, xmlExpectScalarElem, xmlExtractScalarList,
          Bind.bind, Except.bind, xmlParseNat?_xmlFormatNat, u.toNat_lt]

instance lawfulXmlCodecUInt16 : LawfulXmlCodec UInt16 where
  fromXml_toXml u := by
    simp [ToXml.toXml, FromXml.fromXml, xmlExpectScalarElem, xmlExtractScalarList,
          Bind.bind, Except.bind, xmlParseNat?_xmlFormatNat, u.toNat_lt]

instance lawfulXmlCodecUInt32 : LawfulXmlCodec UInt32 where
  fromXml_toXml u := by
    simp [ToXml.toXml, FromXml.fromXml, xmlExpectScalarElem, xmlExtractScalarList,
          Bind.bind, Except.bind, xmlParseNat?_xmlFormatNat, u.toNat_lt]

instance lawfulXmlCodecUInt64 : LawfulXmlCodec UInt64 where
  fromXml_toXml u := by
    simp [ToXml.toXml, FromXml.fromXml, xmlExpectScalarElem, xmlExtractScalarList,
          Bind.bind, Except.bind, xmlParseNat?_xmlFormatNat, u.toNat_lt]

instance lawfulXmlCodecString : LawfulXmlCodec String where
  fromXml_toXml s := by
    simp only [ToXml.toXml, FromXml.fromXml, xmlEncodeScalarElem, xmlExpectScalarElem]
    cases h : s.isEmpty
    · simp [xmlExtractScalarList]
    · have hs : s = "" := String.isEmpty_iff.mp h
      subst hs
      rfl

instance lawfulXmlCodecOption {α : Type} [ToXml α] [FromXml α] [LawfulXmlCodec α] :
    LawfulXmlCodec (Option α) where
  fromXml_toXml
    | none => rfl
    | some v => by
      simp [ToXml.toXml, FromXml.fromXml, Bind.bind, Except.bind, Pure.pure, Except.pure,
            LawfulXmlCodec.fromXml_toXml]

theorem xmlDecodeNodeList_map_toXml {α : Type} [ToXml α] [FromXml α] [LawfulXmlCodec α]
    (xs : List α) :
    xmlDecodeNodeList (xs.map ToXml.toXml) = .ok xs := by
  induction xs with
  | nil => rfl
  | cons x rest ih =>
    simp [List.map, xmlDecodeNodeList, Bind.bind, Except.bind, Pure.pure, Except.pure,
          LawfulXmlCodec.fromXml_toXml, ih]

instance lawfulXmlCodecList {α : Type} [ToXml α] [FromXml α] [LawfulXmlCodec α] :
    LawfulXmlCodec (List α) where
  fromXml_toXml xs := by
    simp [ToXml.toXml, FromXml.fromXml, xmlDecodeNodeList_map_toXml]

instance lawfulXmlCodecArray {α : Type} [ToXml α] [FromXml α] [LawfulXmlCodec α] :
    LawfulXmlCodec (Array α) where
  fromXml_toXml xs := by
    rcases xs with ⟨l⟩
    simp [ToXml.toXml, FromXml.fromXml, Bind.bind, Except.bind, Pure.pure, Except.pure,
          xmlDecodeNodeList_map_toXml]

instance lawfulXmlCodecProd {α β : Type}
    [ToXml α] [FromXml α] [LawfulXmlCodec α]
    [ToXml β] [FromXml β] [LawfulXmlCodec β] :
    LawfulXmlCodec (α × β) where
  fromXml_toXml
    | (a, b) => by
      simp [ToXml.toXml, FromXml.fromXml, Bind.bind, Except.bind, Pure.pure, Except.pure,
            LawfulXmlCodec.fromXml_toXml]

instance lawfulXmlCodecXmlDocument : LawfulXmlCodec XmlDocument where
  fromXml_toXml doc := by
    rcases doc with ⟨prolog?, root⟩
    cases prolog? with
    | none => rfl
    | some p =>
      rcases p with ⟨ver, enc?, sa?⟩
      cases enc? <;> cases sa? <;> simp [ToXml.toXml, FromXml.fromXml]
      · rename_i sa
        cases sa <;> rfl
      · rename_i _ sa
        cases sa <;> rfl

/-- Generic `fromXml_toXml` theorem for any `[LawfulXmlCodec α]`. -/
theorem fromXml_toXml_id {α : Type} [ToXml α] [FromXml α] [LawfulXmlCodec α] (x : α) :
    fromXml (toXml x) = .ok x :=
  LawfulXmlCodec.fromXml_toXml x

/-! ## 5. Concrete Kernel-Verified XXE/DTD Rejection & Non-Vacuous Round-Trip Theorems -/

/-- Pure lexical transducer proof: `'<' '!' 'D'` transitions `.content` directly into `.decl` (forbidden DTD). -/
theorem xmlLex_doctype_enters_decl :
    (xmlLexSummarizeList [0x3C, 0x21, 0x44]).eval .content = .decl := rfl

/-- Pure lexical transducer proof: `'<' '!' 'E'` transitions `.content` directly into `.decl` (forbidden ENTITY). -/
theorem xmlLex_entity_enters_decl :
    (xmlLexSummarizeList [0x3C, 0x21, 0x45]).eval .content = .decl := rfl

/-- Concrete kernel-verified Billion Laughs `<!DOCTYPE lolz ...>` rejection with `XmlErrorKind.forbiddenDtd`. -/
theorem xxe_billionLaughs_rejected :
    (match Xml.parse "<!DOCTYPE lolz [<!ENTITY lol \"lol\">]><lolz/>" with
     | .error e => e.kind == .forbiddenDtd
     | .ok _ => false) = true := rfl

/-- Concrete kernel-verified external entity `<!ENTITY xxe SYSTEM ...>` rejection with `XmlErrorKind.forbiddenDtd`. -/
theorem xxe_externalEntity_rejected :
    (match Xml.parse "<!ENTITY xxe SYSTEM \"file:///etc/passwd\"><root/>" with
     | .error e => e.kind == .forbiddenDtd
     | .ok _ => false) = true := rfl

/-- Sample rich document exercising prolog, XML Namespaces, attributes, entities, comments, and CDATA. -/
def sampleNamespacedDoc : XmlDocument :=
  { prolog := some { version := "1.0", encoding := some "UTF-8", standalone := none }
    root := Xml.el "atom:feed" #[("xmlns:atom", "http://www.w3.org/2005/Atom")]
      #[ Xml.el "atom:entry" #[("id", "e1"), ("label", "A & B \"quoted\"")]
           #[ Xml.el "atom:title" #[] #[Xml.txt "Lean <4> & XML"]
            , Xml.el "atom:raw" #[] #[Xml.cdata "<unparsed>&raw"]
            , Xml.comment "verified"
            , Xml.el "atom:self" #[("ok", "true")] #[] ] ] }

/-- Kernel-verified `ToXml`/`FromXml` round-trip on `sampleNamespacedDoc`. -/
theorem sampleNamespacedDoc_codec_roundtrip :
    fromXml (toXml sampleNamespacedDoc) = .ok sampleNamespacedDoc :=
  fromXml_toXml_id sampleNamespacedDoc

/-- Non-vacuous kernel-verified wire round-trip `Xml.parse (Xml.stringify doc) = .ok doc`. -/
theorem xmlMinimalDoc_roundtrip :
    let doc : XmlDocument := { prolog := none, root := .element { prefix? := none, localName := "a" } #[] #[] }
    Xml.parse (Xml.stringify doc) = .ok doc := rfl

section ParallelTapeParity
set_option maxRecDepth 50000
set_option maxHeartbeats 1000000

/--
Non-vacuous kernel-verified exact `XmlTape` equality between forced-parallel 7-byte chunk
`XmlTape.indexParallel` (`Task.spawn` 2-pass `XmlLexTrans` + `TagStackSummary` indexer) and
single-threaded `XmlTape.indexSequential` across namespaces, attributes, `<![CDATA[...]]>`,
`<!--...-->`, and self-closing tags.
-/
theorem xmlTape_parallel7_eq_sequential :
    let raw := "<ns:a k=\"1\"><![CDATA[<x>]]><!--c--><ns:b/></ns:a>".toUTF8
    XmlTape.indexParallel raw 7 = XmlTape.indexSequential raw := rfl

end ParallelTapeParity

end LakeportXml
