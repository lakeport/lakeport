import Lakeport.Producer.CommandBytes.Batch
namespace Lakeport.Producer.CommandBytes
open App Signals DataCodec

def fieldTerms : List DataCode → Term
  | [] => .nil
  | code::rest => .cons (.bytes (codeBytes code)) (fieldTerms rest)
def constructorTerms : List (List DataCode) → Term
  | [] => .nil
  | fields::rest => .cons (fieldTerms fields) (constructorTerms rest)
def declarationTerms : DataDecls → Term
  | [] => .nil
  | declaration::rest => .cons (.pair (.nat declaration.id) (constructorTerms declaration.constructors)) (declarationTerms rest)

def descriptorTerm (c : Configuration) : Term :=
  .pair (.string "Lakeport.CommandSchema.v1")
    (.pair (.nat grammarVersion) (.pair (.nat c.moduleEpoch) (.pair (declarationTerms c.declarations)
    (.pair (.bytes (codeBytes c.commandCode))
    (.pair (.nat c.limits.maxBytes) (.pair (.nat c.limits.maxDepth) (.nat c.limits.maxNatBytes)))))))

def encodeDescriptor (descriptorLimits : Limits) (c : Configuration) : Except DataCodec.Error Bytes :=
  encodeTerm descriptorLimits (descriptorTerm c)

/-- Raw code images are used only with representability premises recovered from outer success. -/
theorem bounded_code_injective (a b : DataCode) (same : codeBytes a = codeBytes b)
    (abound : codeSize a < 2^32) (bbound : codeSize b < 2^32) : a = b := by
  have aw := code_width_size a
  have bw := code_width_size b
  have pa := code_roundtrip a (max (codeDepth a) (codeDepth b)) (max (codeWidth a) (codeWidth b)) (cursor [])
    (by omega) (by omega) (by omega)
  have pb := code_roundtrip b (max (codeDepth a) (codeDepth b)) (max (codeWidth a) (codeWidth b)) (cursor [])
    (by omega) (by omega) (by omega)
  rw [same] at pa
  exact congrArg Prod.fst (Except.ok.inj (pa.symm.trans pb))

theorem encoded_terms_injective (la lb : Limits) (a b : Term) (bytes : Bytes)
    (ea : encodeTerm la a = .ok bytes) (eb : encodeTerm lb b = .ok bytes) : a = b := by
  obtain ⟨_,_,asize,ai⟩ := (encode_term_image la a bytes).mp ea
  obtain ⟨_,_,bsize,bi⟩ := (encode_term_image lb b bytes).mp eb
  have ac := la.bytesBound
  have bc := lb.bytesBound
  have aw := term_width_size a
  have bw := term_width_size b
  have asp := term_span_size a
  have bsp := term_span_size b
  have pa := term_roundtrip a (max (termDepth a) (termDepth b)) (max (termWidth a) (termWidth b))
    (max (termSpan a) (termSpan b)) (cursor []) (by omega) (by omega) (by omega) (by omega) (by omega)
  have pb := term_roundtrip b (max (termDepth a) (termDepth b)) (max (termWidth a) (termWidth b))
    (max (termSpan a) (termSpan b)) (cursor []) (by omega) (by omega) (by omega) (by omega) (by omega)
  have same : termBytes a = termBytes b := ai.symm.trans bi
  rw [same] at pa
  exact congrArg Prod.fst (Except.ok.inj (pa.symm.trans pb))

theorem field_terms_injective (a b : List DataCode) (same : fieldTerms a = fieldTerms b)
    (abound : termSpan (fieldTerms a) < 2^32) (bbound : termSpan (fieldTerms b) < 2^32) : a = b := by
  induction a generalizing b with
  | nil => cases b <;> simp_all [fieldTerms]
  | cons a rest ih =>
    cases b with
    | nil => contradiction
    | cons b tail =>
      have pieces := Term.cons.inj same
      have images := Term.bytes.inj pieces.1
      simp only [fieldTerms,termSpan,code_size] at abound bbound
      have heads := bounded_code_injective a b images (by omega) (by omega)
      have tails := ih tail pieces.2 (by omega) (by omega)
      simp [heads,tails]

theorem constructor_terms_injective (a b : List (List DataCode)) (same : constructorTerms a = constructorTerms b)
    (abound : termSpan (constructorTerms a) < 2^32) (bbound : termSpan (constructorTerms b) < 2^32) : a = b := by
  induction a generalizing b with
  | nil => cases b <;> simp_all [constructorTerms]
  | cons a rest ih =>
    cases b with
    | nil => contradiction
    | cons b tail =>
      have pieces := Term.cons.inj same
      simp only [constructorTerms,termSpan] at abound bbound
      have heads := field_terms_injective a b pieces.1 (by omega) (by omega)
      have tails := ih tail pieces.2 (by omega) (by omega)
      simp [heads,tails]

theorem declaration_terms_injective (a b : DataDecls) (same : declarationTerms a = declarationTerms b)
    (abound : termSpan (declarationTerms a) < 2^32) (bbound : termSpan (declarationTerms b) < 2^32) : a = b := by
  induction a generalizing b with
  | nil => cases b <;> simp_all [declarationTerms]
  | cons a rest ih =>
    cases b with
    | nil => contradiction
    | cons b tail =>
      have pieces := Term.cons.inj same
      have head := Term.pair.inj pieces.1
      have ids := Term.nat.inj head.1
      simp only [declarationTerms,termSpan] at abound bbound
      have constructors := constructor_terms_injective a.constructors b.constructors head.2 (by omega) (by omega)
      have tails := ih tail pieces.2 (by omega) (by omega)
      have heads : a = b := by cases a; cases b; simp_all
      simp [heads,tails]

theorem limits_ext (a b : Limits) (bytes : a.maxBytes = b.maxBytes)
    (depth : a.maxDepth = b.maxDepth) (width : a.maxNatBytes = b.maxNatBytes) : a = b := by
  cases a; cases b; dsimp at bytes depth width
  cases bytes; cases depth; cases width; rfl

theorem descriptor_injective (la lb : Limits) (a b : Configuration) (bytes : Bytes)
    (ea : encodeDescriptor la a = .ok bytes) (eb : encodeDescriptor lb b = .ok bytes) : a = b := by
  have termEquality := encoded_terms_injective la lb (descriptorTerm a) (descriptorTerm b) bytes ea eb
  have abound : termSpan (descriptorTerm a) < 2^32 := by
    have span := term_span_size (descriptorTerm a)
    have size := ((encode_term_image la (descriptorTerm a) bytes).mp ea).2.2.1
    have ceiling := la.bytesBound
    omega
  have bbound : termSpan (descriptorTerm b) < 2^32 := by
    have span := term_span_size (descriptorTerm b)
    have size := ((encode_term_image lb (descriptorTerm b) bytes).mp eb).2.2.1
    have ceiling := lb.bytesBound
    omega
  simp only [descriptorTerm,Term.pair.injEq,Term.string.injEq,Term.nat.injEq,Term.bytes.injEq,true_and] at termEquality
  obtain ⟨epoch,decls,codes,bytesEq,depthEq,widthEq⟩ := termEquality
  simp only [descriptorTerm,termSpan,code_size] at abound bbound
  have declarations := declaration_terms_injective a.declarations b.declarations decls (by omega) (by omega)
  have commandCode := bounded_code_injective a.commandCode b.commandCode codes (by omega) (by omega)
  have limits := limits_ext a.limits b.limits bytesEq depthEq widthEq
  cases a; cases b; dsimp at epoch declarations commandCode limits
  cases epoch; cases declarations; cases commandCode; cases limits; rfl

theorem configuration_WT (a b : Schema) (la lb : Limits)
    (same : configurationOf a la = configurationOf b lb) (term : Term) :
    WT a.declarations a.commandCode term ↔ WT b.declarations b.commandCode term := by
  have ds := congrArg Configuration.declarations same
  have code := congrArg Configuration.commandCode same
  change a.declarations = b.declarations at ds
  change a.commandCode = b.commandCode at code
  rw [ds,code]
end Lakeport.Producer.CommandBytes
