import LakeportEffects.Codec
/-!
# `LakeportEffects.Laws` — Kernel-Proved Codec, Bijection & Correlation Laws

Complete kernel proofs establishing:
1. `EffectReq.ofTerm_toTerm` & `EffectReq.toTerm_ofTerm` (`Signals.Term` command bijection across all 18 opTags)
2. `EffectReq.withFallbackCommandImage_toTerm` & fallback preservation
3. `EffectReq.ofWireTuple_toWireTuple` & `EffectReq.decode_encode_roundtrip`
4. `EffectResp.ofTuple_toTuple` & `EffectResp.toTuple_ofTuple` (canonical response tuple bijection across all 18 kindTags)
5. `EffectResp.decode_encode_roundtrip` (LPDT wire round-trip via `DataCodec.encoded_payload_roundtrip`)
6. `EffectIdGen.next_gt` & strict monotonicity / uniqueness across sequential allocations
-/
namespace LakeportEffects

/-! ## 1. `EffectReq` Term & Command Image Laws -/

theorem EffectReq.toTerm_ofTerm {t : Lakeport.Signals.Term} {r : EffectReq}
    (h : EffectReq.ofTerm? t = some r) : r.toTerm = t := by
  unfold EffectReq.ofTerm? at h
  split at h
  · rename_i id reqId url
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId url body
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId key
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId key value
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId key
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId ms
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId text
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId styleTag
    by_cases hid : id = effectTermTypeId
    · simp only [hid, ↓reduceIte] at h
      cases hst : HapticStyle.ofTag? styleTag with
      | none => simp [hst] at h
      | some style =>
        simp [hst] at h
        cases h
        have htag : style.toTag = styleTag := HapticStyle.toTag_ofTag hst
        subst hid htag
        rfl
    · simp [hid] at h
  · rename_i id reqId url protocol
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId connId payload
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId connId reason
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId mTag url hsStr body
    by_cases hid : id = effectTermTypeId
    · simp only [hid, ↓reduceIte] at h
      cases hm : HttpMethod.ofTag? mTag with
      | none => simp [hm] at h
      | some m =>
        cases hhs : WirePack.decodeHeaders hsStr with
        | none => simp [hm, hhs] at h
        | some hs =>
          simp [hm, hhs] at h
          cases h
          have htag : m.toTag = mTag := HttpMethod.toTag_ofTag hm
          have hstr : WirePack.encodeHeaders hs = hsStr := WirePack.encodeHeaders_decodeHeaders hhs
          subst hid htag hstr
          rfl
    · simp [hid] at h
  · rename_i id reqId mTag url hsStr body
    by_cases hid : id = effectTermTypeId
    · simp only [hid, ↓reduceIte] at h
      cases hm : HttpMethod.ofTag? mTag with
      | none => simp [hm] at h
      | some m =>
        cases hhs : WirePack.decodeHeaders hsStr with
        | none => simp [hm, hhs] at h
        | some hs =>
          simp [hm, hhs] at h
          cases h
          have htag : m.toTag = mTag := HttpMethod.toTag_ofTag hm
          have hstr : WirePack.encodeHeaders hs = hsStr := WirePack.encodeHeaders_decodeHeaders hhs
          subst hid htag hstr
          rfl
    · simp [hid] at h
  · rename_i id reqId targetReqId
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId connId base64
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId pluginId method payload
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId pluginId event payload
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · rename_i id reqId subId
    by_cases hid : id = effectTermTypeId
    · simp [hid] at h; cases h; subst hid; rfl
    · simp [hid] at h
  · cases h

theorem EffectReq.withFallbackCommandImage_toTerm
    (fallback : Lakeport.Signals.Term → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes)
    (r : EffectReq) :
    EffectReq.withFallbackCommandImage fallback r.toTerm = effectCommandImage r.toTerm := by
  simp [EffectReq.withFallbackCommandImage, effectCommandImage, EffectReq.ofTerm_toTerm]

theorem EffectReq.withFallbackCommandImage_fallback
    (fallback : Lakeport.Signals.Term → Except LakeportStyle.CommandError Lakeport.DataCodec.Bytes)
    (t : Lakeport.Signals.Term) (h : EffectReq.ofTerm? t = none) :
    EffectReq.withFallbackCommandImage fallback t = fallback t := by
  simp [EffectReq.withFallbackCommandImage, h]

/-! ## 2. Outbound `EffectReq` Wire Tuple & LPDT Round-Trip Laws -/

theorem EffectReq.ofWireTuple_toWireTuple (r : EffectReq) :
    EffectReq.ofWireTuple? r.toWireTuple = some r := by
  cases r with
  | sleepMs id ms =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, parseDecimalNat?_repr]
  | haptic id style =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, HapticStyle.ofString_asString]
  | wsSend id connId payload =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, parseDecimalNat?_repr]
  | wsClose id connId reason =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, parseDecimalNat?_repr]
  | httpRequest id method url headers body =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, WirePack.unpackPair_packPair,
      HttpMethod.ofString_asString, WirePack.decodeHeaders_encodeHeaders]
  | httpStream id method url headers body =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, WirePack.unpackPair_packPair,
      HttpMethod.ofString_asString, WirePack.decodeHeaders_encodeHeaders]
  | httpCancel id targetReqId =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, parseDecimalNat?_repr]
  | wsSendBytes id connId base64 =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, parseDecimalNat?_repr]
  | pluginInvoke id pluginId method payload =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, WirePack.unpackPair_packPair]
  | pluginSubscribe id pluginId event payload =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, WirePack.unpackPair_packPair]
  | pluginUnsubscribe id subId =>
    simp [EffectReq.toWireTuple, EffectReq.ofWireTuple?, parseDecimalNat?_repr]
  | _ => rfl

theorem EffectReq.decode_encode_roundtrip (r : EffectReq) (bytes : Lakeport.DataCodec.Bytes)
    (h : encodeEffectReqBytes r = .ok bytes) :
    decodeEffectReqBytes bytes = .ok r := by
  have hp : Lakeport.DataCodec.decodePayload effectLimits bytes = .ok (effectReqPayload r) :=
    Lakeport.DataCodec.encoded_payload_roundtrip effectLimits (effectReqPayload r) bytes h
  unfold decodeEffectReqBytes
  rw [hp]
  simp only [effectReqPayload, effectReqCode, effectReqWireTerm, moduleEpoch, ne_eq,
    not_true_eq_false, ↓reduceIte]
  rw [EffectReq.ofWireTuple_toWireTuple r]

/-! ## 3. Inbound `EffectResp` Tuple Bijection & LPDT Round-Trip Laws -/

theorem EffectResp.ofTuple_toTuple (resp : EffectResp) :
    EffectResp.ofTuple? (EffectResp.toTuple resp) = some resp := by
  cases resp with
  | kvValue id result =>
    cases result with
    | ok value => cases value <;> rfl
    | error e => cases e <;> rfl
  | kvAck id key result | clipboardAck id result | hapticAck id result =>
    cases result with
    | ok u => cases u; rfl
    | error e => cases e <;> rfl
  | httpResponse id status headers body =>
    simp [EffectResp.toTuple, EffectResp.ofTuple?, WirePack.unpackPair_packPair,
      WirePack.decodeHeaders_encodeHeaders]
  | pluginError id code message =>
    simp [EffectResp.toTuple, EffectResp.ofTuple?, PluginErrorCode.ofTag_toTag]
  | _ => rfl

theorem EffectResp.toTuple_ofTuple {t : Nat × Nat × Nat × String} {resp : EffectResp}
    (h : EffectResp.ofTuple? t = some resp) :
    EffectResp.toTuple resp = t := by
  unfold EffectResp.ofTuple? at h
  split at h
  · simp at h; cases h; rfl
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · cases h; rfl
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · cases h; rfl
  · cases h; rfl
  · cases h; rfl
  · cases h; rfl
  · cases h; rfl
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · rename_i id payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · cases h; rfl
  · cases h; rfl
  · rename_i id connId payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · cases h; rfl
  · rename_i id status payload
    cases hu : WirePack.unpackPair payload with
    | none => simp [hu] at h
    | some pair =>
      simp only [hu] at h
      cases hd : WirePack.decodeHeaders pair.1 with
      | none => simp [hd] at h
      | some hs =>
        simp [hd] at h
        cases h
        have hhs : WirePack.encodeHeaders hs = pair.1 := WirePack.encodeHeaders_decodeHeaders hd
        have hp : WirePack.packPair pair.1 pair.2 = payload := WirePack.packPair_unpackPair hu
        simp [EffectResp.toTuple, hhs, hp]
  · cases h; rfl
  · cases h; rfl
  · rename_i id targetReqId payload
    by_cases hp : payload = ""
    · simp [hp] at h; cases h; subst hp; rfl
    · simp [hp] at h
  · cases h; rfl
  · cases h; rfl
  · rename_i id codeTag message
    cases hc : PluginErrorCode.ofTag? codeTag with
    | none => simp [hc] at h
    | some c =>
      simp [hc] at h
      cases h
      have htag : c.toTag = codeTag := PluginErrorCode.toTag_ofTag hc
      subst htag
      rfl
  · cases h; rfl
  · cases h

theorem EffectResp.decode_encode_roundtrip (resp : EffectResp) (bytes : Lakeport.DataCodec.Bytes)
    (h : encodeEffectRespBytes resp = .ok bytes) :
    decodeEffectRespBytes bytes = .ok resp := by
  have hp : Lakeport.DataCodec.decodePayload effectLimits bytes = .ok (effectRespPayload resp) :=
    Lakeport.DataCodec.encoded_payload_roundtrip effectLimits (effectRespPayload resp) bytes h
  unfold decodeEffectRespBytes
  rw [hp]
  simp only [effectRespPayload, effectRespCode, effectRespWireTerm, moduleEpoch, ne_eq,
    not_true_eq_false, ↓reduceIte]
  rw [EffectResp.ofTuple_toTuple resp]

theorem decodeEffectNamed?_hit (bytes : Lakeport.DataCodec.Bytes) :
    decodeEffectNamed? EFFECT_RESPONSE_ID bytes = some (decodeEffectRespBytes bytes) := by
  simp [decodeEffectNamed?]

theorem decodeEffectNamed?_miss {id : Nat} (h : id ≠ EFFECT_RESPONSE_ID)
    (bytes : Lakeport.DataCodec.Bytes) :
    decodeEffectNamed? id bytes = none := by
  simp [decodeEffectNamed?, h]

/-! ## 4. `EffectIdGen` Monotonicity & Sequential Uniqueness Laws -/

namespace EffectIdGen

theorem next_gt (g : EffectIdGen) : g.nextId < (g.alloc.2).nextId := by
  simp [EffectIdGen.alloc]

theorem alloc_fst_lt_next (g : EffectIdGen) : g.alloc.1 < (g.alloc.2).nextId := by
  simp [EffectIdGen.alloc]

theorem alloc_unique_succ (g : EffectIdGen) : g.alloc.1 ≠ (g.alloc.2).alloc.1 := by
  simp [EffectIdGen.alloc]

theorem alloc_lt_of_le {g₁ g₂ : EffectIdGen} (hle : (g₁.alloc.2).nextId ≤ g₂.nextId) :
    g₁.alloc.1 < g₂.alloc.1 := by
  simp only [EffectIdGen.alloc] at hle ⊢
  omega

theorem alloc_ne_of_le {g₁ g₂ : EffectIdGen} (hle : (g₁.alloc.2).nextId ≤ g₂.nextId) :
    g₁.alloc.1 ≠ g₂.alloc.1 :=
  Nat.ne_of_lt (alloc_lt_of_le hle)

/-- Allocate `n` sequential request IDs from `g`. -/
def allocN : EffectIdGen → Nat → List Nat × EffectIdGen
  | g, 0 => ([], g)
  | g, n + 1 =>
    let (id, g₁) := g.alloc
    let (ids, g₂) := allocN g₁ n
    (id :: ids, g₂)

theorem allocN_nextId (g : EffectIdGen) (n : Nat) :
    (g.allocN n).2.nextId = g.nextId + n := by
  induction n generalizing g with
  | zero => simp [allocN]
  | succ k ih =>
    simp only [allocN, alloc, ih]
    omega

theorem allocN_mem_bounds {g : EffectIdGen} {n x : Nat} (hx : x ∈ (g.allocN n).1) :
    g.nextId ≤ x ∧ x < g.nextId + n := by
  induction n generalizing g with
  | zero => simp [allocN] at hx
  | succ k ih =>
    simp only [allocN, alloc, List.mem_cons] at hx
    cases hx with
    | inl heq =>
      subst heq
      omega
    | inr htail =>
      have ⟨hlo, hhi⟩ := ih htail
      dsimp only at hlo hhi
      omega

theorem allocN_pairwise_lt (g : EffectIdGen) (n : Nat) :
    List.Pairwise (· < ·) (g.allocN n).1 := by
  induction n generalizing g with
  | zero => exact List.Pairwise.nil
  | succ k ih =>
    simp only [allocN, alloc]
    apply List.Pairwise.cons
    · intro y hy
      have ⟨hlo, _⟩ := allocN_mem_bounds hy
      dsimp only at hlo
      omega
    · exact ih { nextId := g.nextId + 1 }

theorem allocN_pairwise_ne (g : EffectIdGen) (n : Nat) :
    List.Pairwise (· ≠ ·) (g.allocN n).1 := by
  induction n generalizing g with
  | zero => exact List.Pairwise.nil
  | succ k ih =>
    simp only [allocN, alloc]
    apply List.Pairwise.cons
    · intro y hy
      have ⟨hlo, _⟩ := allocN_mem_bounds hy
      dsimp only at hlo
      omega
    · exact ih { nextId := g.nextId + 1 }

@[simp] theorem httpGet_reqId (g : EffectIdGen) (url : String) :
    (g.httpGet url).1.reqId = g.nextId ∧ (g.httpGet url).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem httpPost_reqId (g : EffectIdGen) (url body : String) :
    (g.httpPost url body).1.reqId = g.nextId ∧ (g.httpPost url body).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem kvGet_reqId (g : EffectIdGen) (key : String) :
    (g.kvGet key).1.reqId = g.nextId ∧ (g.kvGet key).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem kvSet_reqId (g : EffectIdGen) (key value : String) :
    (g.kvSet key value).1.reqId = g.nextId ∧ (g.kvSet key value).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem kvDelete_reqId (g : EffectIdGen) (key : String) :
    (g.kvDelete key).1.reqId = g.nextId ∧ (g.kvDelete key).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem sleepMs_reqId (g : EffectIdGen) (ms : Nat) :
    (g.sleepMs ms).1.reqId = g.nextId ∧ (g.sleepMs ms).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem clipboardWrite_reqId (g : EffectIdGen) (text : String) :
    (g.clipboardWrite text).1.reqId = g.nextId ∧ (g.clipboardWrite text).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem haptic_reqId (g : EffectIdGen) (style : HapticStyle) :
    (g.haptic style).1.reqId = g.nextId ∧ (g.haptic style).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem wsConnect_reqId (g : EffectIdGen) (url protocol : String) :
    (g.wsConnect url protocol).1.reqId = g.nextId ∧ (g.wsConnect url protocol).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem wsSend_reqId (g : EffectIdGen) (connId : Nat) (payload : String) :
    (g.wsSend connId payload).1.reqId = g.nextId ∧ (g.wsSend connId payload).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem wsClose_reqId (g : EffectIdGen) (connId : Nat) (reason : String) :
    (g.wsClose connId reason).1.reqId = g.nextId ∧ (g.wsClose connId reason).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem httpRequest_reqId (g : EffectIdGen) (m : HttpMethod) (url : String)
    (hs : List (String × String)) (body : String) :
    (g.httpRequest m url hs body).1.reqId = g.nextId ∧ (g.httpRequest m url hs body).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem httpStream_reqId (g : EffectIdGen) (m : HttpMethod) (url : String)
    (hs : List (String × String)) (body : String) :
    (g.httpStream m url hs body).1.reqId = g.nextId ∧ (g.httpStream m url hs body).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem httpCancel_reqId (g : EffectIdGen) (targetReqId : Nat) :
    (g.httpCancel targetReqId).1.reqId = g.nextId ∧ (g.httpCancel targetReqId).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem wsSendBytes_reqId (g : EffectIdGen) (connId : Nat) (base64 : String) :
    (g.wsSendBytes connId base64).1.reqId = g.nextId ∧ (g.wsSendBytes connId base64).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem pluginInvoke_reqId (g : EffectIdGen) (pluginId method payload : String) :
    (g.pluginInvoke pluginId method payload).1.reqId = g.nextId ∧
      (g.pluginInvoke pluginId method payload).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem pluginSubscribe_reqId (g : EffectIdGen) (pluginId event payload : String) :
    (g.pluginSubscribe pluginId event payload).1.reqId = g.nextId ∧
      (g.pluginSubscribe pluginId event payload).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

@[simp] theorem pluginUnsubscribe_reqId (g : EffectIdGen) (subId : Nat) :
    (g.pluginUnsubscribe subId).1.reqId = g.nextId ∧ (g.pluginUnsubscribe subId).2.nextId = g.nextId + 1 :=
  ⟨rfl, rfl⟩

end EffectIdGen

end LakeportEffects
