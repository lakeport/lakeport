import LakeportWeb.Wire2.Pack
import LakeportWeb.Wire2.Request2
import LakeportWeb.Wire2.Reject
open Lakeport.Web Lakeport.Web.Wire2
set_option maxErrors 2000
namespace Wire2Witnesses
deriving instance DecidableEq for Except
def case_0000 : Bool := decide (Pack.encode [] = .ok (⟨0,[]⟩ : Pack.Image))
#eval (do
  let passed : Bool := case_0000
  IO.println s!"case_0000 {passed}"
  unless passed do throw (IO.userError "case_0000 failed") : IO Unit)
def case_0001 : Bool := decide (Pack.decode (⟨0,[]⟩ : Pack.Image) = .ok [])
#eval (do
  let passed : Bool := case_0001
  IO.println s!"case_0001 {passed}"
  unless passed do throw (IO.userError "case_0001 failed") : IO Unit)
def case_0002 : Bool := decide (Pack.encode [1] = .ok (⟨1,[1]⟩ : Pack.Image))
#eval (do
  let passed : Bool := case_0002
  IO.println s!"case_0002 {passed}"
  unless passed do throw (IO.userError "case_0002 failed") : IO Unit)
def case_0003 : Bool := decide (Pack.decode (⟨1,[1]⟩ : Pack.Image) = .ok [1])
#eval (do
  let passed : Bool := case_0003
  IO.println s!"case_0003 {passed}"
  unless passed do throw (IO.userError "case_0003 failed") : IO Unit)
def case_0004 : Bool := decide (Pack.encode [1,2] = .ok (⟨2,[513]⟩ : Pack.Image))
#eval (do
  let passed : Bool := case_0004
  IO.println s!"case_0004 {passed}"
  unless passed do throw (IO.userError "case_0004 failed") : IO Unit)
def case_0005 : Bool := decide (Pack.decode (⟨2,[513]⟩ : Pack.Image) = .ok [1,2])
#eval (do
  let passed : Bool := case_0005
  IO.println s!"case_0005 {passed}"
  unless passed do throw (IO.userError "case_0005 failed") : IO Unit)
def case_0006 : Bool := decide (Pack.encode [1,2,3] = .ok (⟨3,[197121]⟩ : Pack.Image))
#eval (do
  let passed : Bool := case_0006
  IO.println s!"case_0006 {passed}"
  unless passed do throw (IO.userError "case_0006 failed") : IO Unit)
def case_0007 : Bool := decide (Pack.decode (⟨3,[197121]⟩ : Pack.Image) = .ok [1,2,3])
#eval (do
  let passed : Bool := case_0007
  IO.println s!"case_0007 {passed}"
  unless passed do throw (IO.userError "case_0007 failed") : IO Unit)
def case_0008 : Bool := decide (Pack.encode [1,2,3,4] = .ok (⟨4,[67305985]⟩ : Pack.Image))
#eval (do
  let passed : Bool := case_0008
  IO.println s!"case_0008 {passed}"
  unless passed do throw (IO.userError "case_0008 failed") : IO Unit)
def case_0009 : Bool := decide (Pack.decode (⟨4,[67305985]⟩ : Pack.Image) = .ok [1,2,3,4])
#eval (do
  let passed : Bool := case_0009
  IO.println s!"case_0009 {passed}"
  unless passed do throw (IO.userError "case_0009 failed") : IO Unit)
def case_0010 : Bool := decide (Pack.encode [1,2,3,4,5] = .ok (⟨5,[67305985,5]⟩ : Pack.Image))
#eval (do
  let passed : Bool := case_0010
  IO.println s!"case_0010 {passed}"
  unless passed do throw (IO.userError "case_0010 failed") : IO Unit)
def case_0011 : Bool := decide (Pack.decode (⟨5,[67305985,5]⟩ : Pack.Image) = .ok [1,2,3,4,5])
#eval (do
  let passed : Bool := case_0011
  IO.println s!"case_0011 {passed}"
  unless passed do throw (IO.userError "case_0011 failed") : IO Unit)
def case_0012 : Bool := decide (Pack.decode ⟨1,[]⟩ = .error .wrongCount)
#eval (do
  let passed : Bool := case_0012
  IO.println s!"case_0012 {passed}"
  unless passed do throw (IO.userError "case_0012 failed") : IO Unit)
def case_0013 : Bool := decide (Pack.decode ⟨0,[0]⟩ = .error .wrongCount)
#eval (do
  let passed : Bool := case_0013
  IO.println s!"case_0013 {passed}"
  unless passed do throw (IO.userError "case_0013 failed") : IO Unit)
def case_0014 : Bool := decide (Pack.decode ⟨4294967295,[]⟩ = .error .wrongCount)
#eval (do
  let passed : Bool := case_0014
  IO.println s!"case_0014 {passed}"
  unless passed do throw (IO.userError "case_0014 failed") : IO Unit)
def case_0015 : Bool := decide (Pack.decode ⟨1,[256,0]⟩ = .error .wrongCount)
#eval (do
  let passed : Bool := case_0015
  IO.println s!"case_0015 {passed}"
  unless passed do throw (IO.userError "case_0015 failed") : IO Unit)
def case_0016 : Bool := decide (Pack.decode ⟨1,[256]⟩ = .error .nonzeroPadding)
#eval (do
  let passed : Bool := case_0016
  IO.println s!"case_0016 {passed}"
  unless passed do throw (IO.userError "case_0016 failed") : IO Unit)
def case_0017 : Bool := decide (Pack.decode ⟨1,[65536]⟩ = .error .nonzeroPadding)
#eval (do
  let passed : Bool := case_0017
  IO.println s!"case_0017 {passed}"
  unless passed do throw (IO.userError "case_0017 failed") : IO Unit)
def case_0018 : Bool := decide (Pack.decode ⟨1,[16777216]⟩ = .error .nonzeroPadding)
#eval (do
  let passed : Bool := case_0018
  IO.println s!"case_0018 {passed}"
  unless passed do throw (IO.userError "case_0018 failed") : IO Unit)
def case_0019 : Bool := decide (Pack.checkedNat 0 = .ok 0)
#eval (do
  let passed : Bool := case_0019
  IO.println s!"case_0019 {passed}"
  unless passed do throw (IO.userError "case_0019 failed") : IO Unit)
def case_0020 : Bool := decide (Pack.checkedNat 4294967295 = .ok 4294967295)
#eval (do
  let passed : Bool := case_0020
  IO.println s!"case_0020 {passed}"
  unless passed do throw (IO.userError "case_0020 failed") : IO Unit)
def case_0021 : Bool := decide (Pack.checkedNat 4294967296 = .error .outOfRange)
#eval (do
  let passed : Bool := case_0021
  IO.println s!"case_0021 {passed}"
  unless passed do throw (IO.userError "case_0021 failed") : IO Unit)
def case_0022 : Bool := decide (Pack.checkedNat 4294967297 = .error .outOfRange)
#eval (do
  let passed : Bool := case_0022
  IO.println s!"case_0022 {passed}"
  unless passed do throw (IO.userError "case_0022 failed") : IO Unit)
def case_0023 : Bool := decide (((Request2.check (⟨⟨1,2,3⟩,4,.capture 6 5 .input 7 "λ🙂" .captured⟩ : Request2.Structural.Request)) >>= Request2.encode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206,187,240,159,153,130,0,0,0,0])
#eval (do
  let passed : Bool := case_0023
  IO.println s!"case_0023 {passed}"
  unless passed do throw (IO.userError "case_0023 failed") : IO Unit)
def case_0024 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206,187,240,159,153,130,0,0,0,0]).map (·.fields) = .ok (⟨⟨1,2,3⟩,4,.capture 6 5 .input 7 "λ🙂" .captured⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0024
  IO.println s!"case_0024 {passed}"
  unless passed do throw (IO.userError "case_0024 failed") : IO Unit)
def case_0025 : Bool := decide (((Request2.check (⟨⟨1,2,3⟩,4,.ack 5 6⟩ : Request2.Structural.Request)) >>= Request2.encode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0025
  IO.println s!"case_0025 {passed}"
  unless passed do throw (IO.userError "case_0025 failed") : IO Unit)
def case_0026 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .ok (⟨⟨1,2,3⟩,4,.ack 5 6⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0026
  IO.println s!"case_0026 {passed}"
  unless passed do throw (IO.userError "case_0026 failed") : IO Unit)
def case_0027 : Bool := decide (((Request2.check (⟨⟨1,2,3⟩,4,.presentationFailed 5⟩ : Request2.Structural.Request)) >>= Request2.encode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,2,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0027
  IO.println s!"case_0027 {passed}"
  unless passed do throw (IO.userError "case_0027 failed") : IO Unit)
def case_0028 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,2,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .ok (⟨⟨1,2,3⟩,4,.presentationFailed 5⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0028
  IO.println s!"case_0028 {passed}"
  unless passed do throw (IO.userError "case_0028 failed") : IO Unit)
def case_0029 : Bool := decide (((Request2.check (⟨⟨1,2,3⟩,4,.recoverHostInvariant 5⟩ : Request2.Structural.Request)) >>= Request2.encode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,3,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0029
  IO.println s!"case_0029 {passed}"
  unless passed do throw (IO.userError "case_0029 failed") : IO Unit)
def case_0030 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,3,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .ok (⟨⟨1,2,3⟩,4,.recoverHostInvariant 5⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0030
  IO.println s!"case_0030 {passed}"
  unless passed do throw (IO.userError "case_0030 failed") : IO Unit)
def case_0031 : Bool := decide (((Request2.check (⟨⟨1,2,3⟩,4,.named 9 [1,2,3,4,5]⟩ : Request2.Structural.Request)) >>= Request2.encode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0031
  IO.println s!"case_0031 {passed}"
  unless passed do throw (IO.userError "case_0031 failed") : IO Unit)
def case_0032 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .ok (⟨⟨1,2,3⟩,4,.named 9 [1,2,3,4,5]⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0032
  IO.println s!"case_0032 {passed}"
  unless passed do throw (IO.userError "case_0032 failed") : IO Unit)
def case_0033 : Bool := decide (((Request2.check (⟨⟨1,2,3⟩,4,.drain⟩ : Request2.Structural.Request)) >>= Request2.encode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,5,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0033
  IO.println s!"case_0033 {passed}"
  unless passed do throw (IO.userError "case_0033 failed") : IO Unit)
def case_0034 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,5,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .ok (⟨⟨1,2,3⟩,4,.drain⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0034
  IO.println s!"case_0034 {passed}"
  unless passed do throw (IO.userError "case_0034 failed") : IO Unit)
def case_0035 : Bool := decide (((Request2.check (⟨⟨1,2,3⟩,4,.retire⟩ : Request2.Structural.Request)) >>= Request2.encode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,6,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0035
  IO.println s!"case_0035 {passed}"
  unless passed do throw (IO.userError "case_0035 failed") : IO Unit)
def case_0036 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,6,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .ok (⟨⟨1,2,3⟩,4,.retire⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0036
  IO.println s!"case_0036 {passed}"
  unless passed do throw (IO.userError "case_0036 failed") : IO Unit)
def case_0037 : Bool := decide (((Request2.check (⟨⟨1,2,3⟩,4,.initialize⟩ : Request2.Structural.Request)) >>= Request2.encode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0037
  IO.println s!"case_0037 {passed}"
  unless passed do throw (IO.userError "case_0037 failed") : IO Unit)
def case_0038 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .ok (⟨⟨1,2,3⟩,4,.initialize⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0038
  IO.println s!"case_0038 {passed}"
  unless passed do throw (IO.userError "case_0038 failed") : IO Unit)
def case_0039 : Bool := decide (Request2.Structural.encode (⟨⟨1,2,3⟩,4,.capture 6 5 .click 0 "x" .captured⟩ : Request2.Structural.Request) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,120,0,0,0,0])
#eval (do
  let passed : Bool := case_0039
  IO.println s!"case_0039 {passed}"
  unless passed do throw (IO.userError "case_0039 failed") : IO Unit)
def case_0040 : Bool := decide (Request2.Structural.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,120,0,0,0,0] = .ok (⟨⟨1,2,3⟩,4,.capture 6 5 .click 0 "x" .captured⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0040
  IO.println s!"case_0040 {passed}"
  unless passed do throw (IO.userError "case_0040 failed") : IO Unit)
def case_0041 : Bool := decide (((Request2.check (⟨⟨4294967295,17,29⟩,4294967295,.ack 4294967295 23⟩ : Request2.Structural.Request)) >>= Request2.encode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,255,255,255,255,17,0,0,0,29,0,0,0,255,255,255,255,0,0,0,0,255,255,255,255,23,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0041
  IO.println s!"case_0041 {passed}"
  unless passed do throw (IO.userError "case_0041 failed") : IO Unit)
def case_0042 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,255,255,255,255,17,0,0,0,29,0,0,0,255,255,255,255,0,0,0,0,255,255,255,255,23,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .ok (⟨⟨4294967295,17,29⟩,4294967295,.ack 4294967295 23⟩ : Request2.Structural.Request))
#eval (do
  let passed : Bool := case_0042
  IO.println s!"case_0042 {passed}"
  unless passed do throw (IO.userError "case_0042 failed") : IO Unit)
def case_0043 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,1,0,0,0,1,0,0,0,7,4,0,0,4,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0043
  IO.println s!"case_0043 {passed}"
  unless passed do throw (IO.userError "case_0043 failed") : IO Unit)
def case_0044 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,2,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206,187,240,159,153,130,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0044
  IO.println s!"case_0044 {passed}"
  unless passed do throw (IO.userError "case_0044 failed") : IO Unit)
def case_0045 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206,187,240,159,153,130,0,0,0,0]).map (·.fields) = .error .reservedWord)
#eval (do
  let passed : Bool := case_0045
  IO.println s!"case_0045 {passed}"
  unless passed do throw (IO.userError "case_0045 failed") : IO Unit)
def case_0046 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,4,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,6,0,0,0,206,187,240,159,153,130,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0046
  IO.println s!"case_0046 {passed}"
  unless passed do throw (IO.userError "case_0046 failed") : IO Unit)
def case_0047 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,1,0,0,0,6,0,0,0,206,187,240,159,153,130,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0047
  IO.println s!"case_0047 {passed}"
  unless passed do throw (IO.userError "case_0047 failed") : IO Unit)
def case_0048 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,4,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0048
  IO.println s!"case_0048 {passed}"
  unless passed do throw (IO.userError "case_0048 failed") : IO Unit)
def case_0049 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,7,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,5,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .reservedWord)
#eval (do
  let passed : Bool := case_0049
  IO.println s!"case_0049 {passed}"
  unless passed do throw (IO.userError "case_0049 failed") : IO Unit)
def case_0050 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,4,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0050
  IO.println s!"case_0050 {passed}"
  unless passed do throw (IO.userError "case_0050 failed") : IO Unit)
def case_0051 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0051
  IO.println s!"case_0051 {passed}"
  unless passed do throw (IO.userError "case_0051 failed") : IO Unit)
def case_0052 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,2,0,0,0,1,0,0,0,2,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0052
  IO.println s!"case_0052 {passed}"
  unless passed do throw (IO.userError "case_0052 failed") : IO Unit)
def case_0053 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,2,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .reservedWord)
#eval (do
  let passed : Bool := case_0053
  IO.println s!"case_0053 {passed}"
  unless passed do throw (IO.userError "case_0053 failed") : IO Unit)
def case_0054 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,2,36,0,0,4,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0054
  IO.println s!"case_0054 {passed}"
  unless passed do throw (IO.userError "case_0054 failed") : IO Unit)
def case_0055 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,2,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0055
  IO.println s!"case_0055 {passed}"
  unless passed do throw (IO.userError "case_0055 failed") : IO Unit)
def case_0056 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,4,0,0,0,1,0,0,0,3,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0056
  IO.println s!"case_0056 {passed}"
  unless passed do throw (IO.userError "case_0056 failed") : IO Unit)
def case_0057 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,3,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .reservedWord)
#eval (do
  let passed : Bool := case_0057
  IO.println s!"case_0057 {passed}"
  unless passed do throw (IO.userError "case_0057 failed") : IO Unit)
def case_0058 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,3,36,0,0,4,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0058
  IO.println s!"case_0058 {passed}"
  unless passed do throw (IO.userError "case_0058 failed") : IO Unit)
def case_0059 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,3,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0059
  IO.println s!"case_0059 {passed}"
  unless passed do throw (IO.userError "case_0059 failed") : IO Unit)
def case_0060 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,2,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0060
  IO.println s!"case_0060 {passed}"
  unless passed do throw (IO.userError "case_0060 failed") : IO Unit)
def case_0061 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .reservedWord)
#eval (do
  let passed : Bool := case_0061
  IO.println s!"case_0061 {passed}"
  unless passed do throw (IO.userError "case_0061 failed") : IO Unit)
def case_0062 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,4,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0062
  IO.println s!"case_0062 {passed}"
  unless passed do throw (IO.userError "case_0062 failed") : IO Unit)
def case_0063 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0063
  IO.println s!"case_0063 {passed}"
  unless passed do throw (IO.userError "case_0063 failed") : IO Unit)
def case_0064 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,4,0,0,0,1,0,0,0,5,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0064
  IO.println s!"case_0064 {passed}"
  unless passed do throw (IO.userError "case_0064 failed") : IO Unit)
def case_0065 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,5,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .reservedWord)
#eval (do
  let passed : Bool := case_0065
  IO.println s!"case_0065 {passed}"
  unless passed do throw (IO.userError "case_0065 failed") : IO Unit)
def case_0066 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,5,36,0,0,4,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0066
  IO.println s!"case_0066 {passed}"
  unless passed do throw (IO.userError "case_0066 failed") : IO Unit)
def case_0067 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,5,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0067
  IO.println s!"case_0067 {passed}"
  unless passed do throw (IO.userError "case_0067 failed") : IO Unit)
def case_0068 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,2,0,0,0,1,0,0,0,6,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0068
  IO.println s!"case_0068 {passed}"
  unless passed do throw (IO.userError "case_0068 failed") : IO Unit)
def case_0069 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,6,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .reservedWord)
#eval (do
  let passed : Bool := case_0069
  IO.println s!"case_0069 {passed}"
  unless passed do throw (IO.userError "case_0069 failed") : IO Unit)
def case_0070 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,6,36,0,0,4,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0070
  IO.println s!"case_0070 {passed}"
  unless passed do throw (IO.userError "case_0070 failed") : IO Unit)
def case_0071 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,6,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0071
  IO.println s!"case_0071 {passed}"
  unless passed do throw (IO.userError "case_0071 failed") : IO Unit)
def case_0072 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,4,0,0,0,1,0,0,0,7,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0072
  IO.println s!"case_0072 {passed}"
  unless passed do throw (IO.userError "case_0072 failed") : IO Unit)
def case_0073 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,4,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0073
  IO.println s!"case_0073 {passed}"
  unless passed do throw (IO.userError "case_0073 failed") : IO Unit)
def case_0074 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,1,4,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0074
  IO.println s!"case_0074 {passed}"
  unless passed do throw (IO.userError "case_0074 failed") : IO Unit)
def case_0075 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,2,4,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0075
  IO.println s!"case_0075 {passed}"
  unless passed do throw (IO.userError "case_0075 failed") : IO Unit)
def case_0076 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,3,4,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0076
  IO.println s!"case_0076 {passed}"
  unless passed do throw (IO.userError "case_0076 failed") : IO Unit)
def case_0077 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,4,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0077
  IO.println s!"case_0077 {passed}"
  unless passed do throw (IO.userError "case_0077 failed") : IO Unit)
def case_0078 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,5,4,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0078
  IO.println s!"case_0078 {passed}"
  unless passed do throw (IO.userError "case_0078 failed") : IO Unit)
def case_0079 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,6,4,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0079
  IO.println s!"case_0079 {passed}"
  unless passed do throw (IO.userError "case_0079 failed") : IO Unit)
def case_0080 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,4,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0080
  IO.println s!"case_0080 {passed}"
  unless passed do throw (IO.userError "case_0080 failed") : IO Unit)
def case_0081 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .reservedWord)
#eval (do
  let passed : Bool := case_0081
  IO.println s!"case_0081 {passed}"
  unless passed do throw (IO.userError "case_0081 failed") : IO Unit)
def case_0082 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,36,0,0,4,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0082
  IO.println s!"case_0082 {passed}"
  unless passed do throw (IO.userError "case_0082 failed") : IO Unit)
def case_0083 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,36,0,0,6,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0083
  IO.println s!"case_0083 {passed}"
  unless passed do throw (IO.userError "case_0083 failed") : IO Unit)
def case_0084 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,8,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0084
  IO.println s!"case_0084 {passed}"
  unless passed do throw (IO.userError "case_0084 failed") : IO Unit)
def case_0085 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,7,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0]).map (·.fields) = .error (.pack .wrongCount))
#eval (do
  let passed : Bool := case_0085
  IO.println s!"case_0085 {passed}"
  unless passed do throw (IO.userError "case_0085 failed") : IO Unit)
def case_0086 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error (.pack .wrongCount))
#eval (do
  let passed : Bool := case_0086
  IO.println s!"case_0086 {passed}"
  unless passed do throw (IO.userError "case_0086 failed") : IO Unit)
def case_0087 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,1,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error (.pack .wrongCount))
#eval (do
  let passed : Bool := case_0087
  IO.println s!"case_0087 {passed}"
  unless passed do throw (IO.userError "case_0087 failed") : IO Unit)
def case_0088 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,1,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error (.pack .nonzeroPadding))
#eval (do
  let passed : Bool := case_0088
  IO.println s!"case_0088 {passed}"
  unless passed do throw (IO.userError "case_0088 failed") : IO Unit)
def case_0089 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,1,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error (.pack .nonzeroPadding))
#eval (do
  let passed : Bool := case_0089
  IO.println s!"case_0089 {passed}"
  unless passed do throw (IO.userError "case_0089 failed") : IO Unit)
def case_0090 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,8,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,1,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0]).map (·.fields) = .error (.pack .nonzeroPadding))
#eval (do
  let passed : Bool := case_0090
  IO.println s!"case_0090 {passed}"
  unless passed do throw (IO.userError "case_0090 failed") : IO Unit)
def case_0091 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,1,0,0,0,5,0,0,0,6,0,0,0,99,0,0,0,7,0,0,0,99,0,0,0,1,0,0,0,1,0,0,0,120,0,0,0,0]).map (·.fields) = .error .reservedWord)
#eval (do
  let passed : Bool := case_0091
  IO.println s!"case_0091 {passed}"
  unless passed do throw (IO.userError "case_0091 failed") : IO Unit)
def case_0092 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,99,0,0,0,7,0,0,0,99,0,0,0,1,0,0,0,1,0,0,0,120,0,0,0,0]).map (·.fields) = .error .invalidKind)
#eval (do
  let passed : Bool := case_0092
  IO.println s!"case_0092 {passed}"
  unless passed do throw (IO.userError "case_0092 failed") : IO Unit)
def case_0093 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,99,0,0,0,1,0,0,0,1,0,0,0,120,0,0,0,0]).map (·.fields) = .error .invalidOrigin)
#eval (do
  let passed : Bool := case_0093
  IO.println s!"case_0093 {passed}"
  unless passed do throw (IO.userError "case_0093 failed") : IO Unit)
def case_0094 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,1,0,0,0,1,0,0,0,8,36,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0094
  IO.println s!"case_0094 {passed}"
  unless passed do throw (IO.userError "case_0094 failed") : IO Unit)
def case_0095 : Bool := decide ((Request2.decode [77,80,82,84,1,0,0,0,1,0,0,0,1,0,0,0,8,36,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error (.raw .badMagic))
#eval (do
  let passed : Bool := case_0095
  IO.println s!"case_0095 {passed}"
  unless passed do throw (IO.userError "case_0095 failed") : IO Unit)
def case_0096 : Bool := decide ((Request2.decode [76,80,82,84,99,0,0,0,1,0,0,0,1,0,0,0,8,36,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error (.raw .badVersion))
#eval (do
  let passed : Bool := case_0096
  IO.println s!"case_0096 {passed}"
  unless passed do throw (IO.userError "case_0096 failed") : IO Unit)
def case_0097 : Bool := decide (Reject.encode (.transport .malformed) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0097
  IO.println s!"case_0097 {passed}"
  unless passed do throw (IO.userError "case_0097 failed") : IO Unit)
def case_0098 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .malformed))
#eval (do
  let passed : Bool := case_0098
  IO.println s!"case_0098 {passed}"
  unless passed do throw (IO.userError "case_0098 failed") : IO Unit)
def case_0099 : Bool := decide (Reject.encode (.transport .epoch) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0099
  IO.println s!"case_0099 {passed}"
  unless passed do throw (IO.userError "case_0099 failed") : IO Unit)
def case_0100 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .epoch))
#eval (do
  let passed : Bool := case_0100
  IO.println s!"case_0100 {passed}"
  unless passed do throw (IO.userError "case_0100 failed") : IO Unit)
def case_0101 : Bool := decide (Reject.encode (.transport .sequence) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0101
  IO.println s!"case_0101 {passed}"
  unless passed do throw (IO.userError "case_0101 failed") : IO Unit)
def case_0102 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .sequence))
#eval (do
  let passed : Bool := case_0102
  IO.println s!"case_0102 {passed}"
  unless passed do throw (IO.userError "case_0102 failed") : IO Unit)
def case_0103 : Bool := decide (Reject.encode (.transport .deadTarget) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0103
  IO.println s!"case_0103 {passed}"
  unless passed do throw (IO.userError "case_0103 failed") : IO Unit)
def case_0104 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .deadTarget))
#eval (do
  let passed : Bool := case_0104
  IO.println s!"case_0104 {passed}"
  unless passed do throw (IO.userError "case_0104 failed") : IO Unit)
def case_0105 : Bool := decide (Reject.encode (.transport .disabled) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0105
  IO.println s!"case_0105 {passed}"
  unless passed do throw (IO.userError "case_0105 failed") : IO Unit)
def case_0106 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .disabled))
#eval (do
  let passed : Bool := case_0106
  IO.println s!"case_0106 {passed}"
  unless passed do throw (IO.userError "case_0106 failed") : IO Unit)
def case_0107 : Bool := decide (Reject.encode (.transport .wrongKind) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0107
  IO.println s!"case_0107 {passed}"
  unless passed do throw (IO.userError "case_0107 failed") : IO Unit)
def case_0108 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .wrongKind))
#eval (do
  let passed : Bool := case_0108
  IO.println s!"case_0108 {passed}"
  unless passed do throw (IO.userError "case_0108 failed") : IO Unit)
def case_0109 : Bool := decide (Reject.encode (.transport .oldValueGeneration) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0109
  IO.println s!"case_0109 {passed}"
  unless passed do throw (IO.userError "case_0109 failed") : IO Unit)
def case_0110 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .oldValueGeneration))
#eval (do
  let passed : Bool := case_0110
  IO.println s!"case_0110 {passed}"
  unless passed do throw (IO.userError "case_0110 failed") : IO Unit)
def case_0111 : Bool := decide (Reject.encode (.transport .compositionSequence) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0111
  IO.println s!"case_0111 {passed}"
  unless passed do throw (IO.userError "case_0111 failed") : IO Unit)
def case_0112 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .compositionSequence))
#eval (do
  let passed : Bool := case_0112
  IO.println s!"case_0112 {passed}"
  unless passed do throw (IO.userError "case_0112 failed") : IO Unit)
def case_0113 : Bool := decide (Reject.encode (.transport .busy) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0113
  IO.println s!"case_0113 {passed}"
  unless passed do throw (IO.userError "case_0113 failed") : IO Unit)
def case_0114 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .busy))
#eval (do
  let passed : Bool := case_0114
  IO.println s!"case_0114 {passed}"
  unless passed do throw (IO.userError "case_0114 failed") : IO Unit)
def case_0115 : Bool := decide (Reject.encode (.transport .desync) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0115
  IO.println s!"case_0115 {passed}"
  unless passed do throw (IO.userError "case_0115 failed") : IO Unit)
def case_0116 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .desync))
#eval (do
  let passed : Bool := case_0116
  IO.println s!"case_0116 {passed}"
  unless passed do throw (IO.userError "case_0116 failed") : IO Unit)
def case_0117 : Bool := decide (Reject.encode (.transport .wrongPhase) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0117
  IO.println s!"case_0117 {passed}"
  unless passed do throw (IO.userError "case_0117 failed") : IO Unit)
def case_0118 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .wrongPhase))
#eval (do
  let passed : Bool := case_0118
  IO.println s!"case_0118 {passed}"
  unless passed do throw (IO.userError "case_0118 failed") : IO Unit)
def case_0119 : Bool := decide (Reject.encode (.transport .wrongAckPhase) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0119
  IO.println s!"case_0119 {passed}"
  unless passed do throw (IO.userError "case_0119 failed") : IO Unit)
def case_0120 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .wrongAckPhase))
#eval (do
  let passed : Bool := case_0120
  IO.println s!"case_0120 {passed}"
  unless passed do throw (IO.userError "case_0120 failed") : IO Unit)
def case_0121 : Bool := decide (Reject.encode (.transport .wrongAckGeneration) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0121
  IO.println s!"case_0121 {passed}"
  unless passed do throw (IO.userError "case_0121 failed") : IO Unit)
def case_0122 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .wrongAckGeneration))
#eval (do
  let passed : Bool := case_0122
  IO.println s!"case_0122 {passed}"
  unless passed do throw (IO.userError "case_0122 failed") : IO Unit)
def case_0123 : Bool := decide (Reject.encode (.transport .wrongAckCommit) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,13,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0123
  IO.println s!"case_0123 {passed}"
  unless passed do throw (IO.userError "case_0123 failed") : IO Unit)
def case_0124 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,13,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .wrongAckCommit))
#eval (do
  let passed : Bool := case_0124
  IO.println s!"case_0124 {passed}"
  unless passed do throw (IO.userError "case_0124 failed") : IO Unit)
def case_0125 : Bool := decide (Reject.encode (.transport .wrongRecoveryGeneration) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,14,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0125
  IO.println s!"case_0125 {passed}"
  unless passed do throw (IO.userError "case_0125 failed") : IO Unit)
def case_0126 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,14,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .wrongRecoveryGeneration))
#eval (do
  let passed : Bool := case_0126
  IO.println s!"case_0126 {passed}"
  unless passed do throw (IO.userError "case_0126 failed") : IO Unit)
def case_0127 : Bool := decide (Reject.encode (.transport .retired) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0127
  IO.println s!"case_0127 {passed}"
  unless passed do throw (IO.userError "case_0127 failed") : IO Unit)
def case_0128 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.transport .retired))
#eval (do
  let passed : Bool := case_0128
  IO.println s!"case_0128 {passed}"
  unless passed do throw (IO.userError "case_0128 failed") : IO Unit)
def case_0129 : Bool := decide (Reject.encode (.refused .busy) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0129
  IO.println s!"case_0129 {passed}"
  unless passed do throw (IO.userError "case_0129 failed") : IO Unit)
def case_0130 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .busy))
#eval (do
  let passed : Bool := case_0130
  IO.println s!"case_0130 {passed}"
  unless passed do throw (IO.userError "case_0130 failed") : IO Unit)
def case_0131 : Bool := decide (Reject.encode (.refused .halted) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0131
  IO.println s!"case_0131 {passed}"
  unless passed do throw (IO.userError "case_0131 failed") : IO Unit)
def case_0132 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .halted))
#eval (do
  let passed : Bool := case_0132
  IO.println s!"case_0132 {passed}"
  unless passed do throw (IO.userError "case_0132 failed") : IO Unit)
def case_0133 : Bool := decide (Reject.encode (.refused .deferred) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0133
  IO.println s!"case_0133 {passed}"
  unless passed do throw (IO.userError "case_0133 failed") : IO Unit)
def case_0134 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .deferred))
#eval (do
  let passed : Bool := case_0134
  IO.println s!"case_0134 {passed}"
  unless passed do throw (IO.userError "case_0134 failed") : IO Unit)
def case_0135 : Bool := decide (Reject.encode (.refused .routeWrongCode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0135
  IO.println s!"case_0135 {passed}"
  unless passed do throw (IO.userError "case_0135 failed") : IO Unit)
def case_0136 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .routeWrongCode))
#eval (do
  let passed : Bool := case_0136
  IO.println s!"case_0136 {passed}"
  unless passed do throw (IO.userError "case_0136 failed") : IO Unit)
def case_0137 : Bool := decide (Reject.encode (.refused .routeUnknownCode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0137
  IO.println s!"case_0137 {passed}"
  unless passed do throw (IO.userError "case_0137 failed") : IO Unit)
def case_0138 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .routeUnknownCode))
#eval (do
  let passed : Bool := case_0138
  IO.println s!"case_0138 {passed}"
  unless passed do throw (IO.userError "case_0138 failed") : IO Unit)
def case_0139 : Bool := decide (Reject.encode (.refused .routeNoncanonical) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0139
  IO.println s!"case_0139 {passed}"
  unless passed do throw (IO.userError "case_0139 failed") : IO Unit)
def case_0140 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .routeNoncanonical))
#eval (do
  let passed : Bool := case_0140
  IO.println s!"case_0140 {passed}"
  unless passed do throw (IO.userError "case_0140 failed") : IO Unit)
def case_0141 : Bool := decide (Reject.encode (.refused .routeStale) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0141
  IO.println s!"case_0141 {passed}"
  unless passed do throw (IO.userError "case_0141 failed") : IO Unit)
def case_0142 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .routeStale))
#eval (do
  let passed : Bool := case_0142
  IO.println s!"case_0142 {passed}"
  unless passed do throw (IO.userError "case_0142 failed") : IO Unit)
def case_0143 : Bool := decide (Reject.encode (.refused .activationMissingCode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0143
  IO.println s!"case_0143 {passed}"
  unless passed do throw (IO.userError "case_0143 failed") : IO Unit)
def case_0144 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .activationMissingCode))
#eval (do
  let passed : Bool := case_0144
  IO.println s!"case_0144 {passed}"
  unless passed do throw (IO.userError "case_0144 failed") : IO Unit)
def case_0145 : Bool := decide (Reject.encode (.refused .activationParameterCode) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0145
  IO.println s!"case_0145 {passed}"
  unless passed do throw (IO.userError "case_0145 failed") : IO Unit)
def case_0146 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .activationParameterCode))
#eval (do
  let passed : Bool := case_0146
  IO.println s!"case_0146 {passed}"
  unless passed do throw (IO.userError "case_0146 failed") : IO Unit)
def case_0147 : Bool := decide (Reject.encode (.refused .activationParameterIllTyped) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0147
  IO.println s!"case_0147 {passed}"
  unless passed do throw (IO.userError "case_0147 failed") : IO Unit)
def case_0148 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .activationParameterIllTyped))
#eval (do
  let passed : Bool := case_0148
  IO.println s!"case_0148 {passed}"
  unless passed do throw (IO.userError "case_0148 failed") : IO Unit)
def case_0149 : Bool := decide (Wire.Raw.encode ⟨3,[⟨0x2500,[1,256,0,0,0,0],[],none⟩]⟩ = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0149
  IO.println s!"case_0149 {passed}"
  unless passed do throw (IO.userError "case_0149 failed") : IO Unit)
def case_0150 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0150
  IO.println s!"case_0150 {passed}"
  unless passed do throw (IO.userError "case_0150 failed") : IO Unit)
def case_0151 : Bool := decide (Wire.Raw.encode ⟨3,[⟨0x2500,[1,257,0,0,0,0],[],none⟩]⟩ = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0151
  IO.println s!"case_0151 {passed}"
  unless passed do throw (IO.userError "case_0151 failed") : IO Unit)
def case_0152 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,1,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0152
  IO.println s!"case_0152 {passed}"
  unless passed do throw (IO.userError "case_0152 failed") : IO Unit)
def case_0153 : Bool := decide (Reject.encode (.refused .legacyEmptyDrain) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0153
  IO.println s!"case_0153 {passed}"
  unless passed do throw (IO.userError "case_0153 failed") : IO Unit)
def case_0154 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,2,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .legacyEmptyDrain))
#eval (do
  let passed : Bool := case_0154
  IO.println s!"case_0154 {passed}"
  unless passed do throw (IO.userError "case_0154 failed") : IO Unit)
def case_0155 : Bool := decide (Reject.encode (.refused .legacyUnready) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,3,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0155
  IO.println s!"case_0155 {passed}"
  unless passed do throw (IO.userError "case_0155 failed") : IO Unit)
def case_0156 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,3,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.refused .legacyUnready))
#eval (do
  let passed : Bool := case_0156
  IO.println s!"case_0156 {passed}"
  unless passed do throw (IO.userError "case_0156 failed") : IO Unit)
def case_0157 : Bool := decide (Reject.encode (.inboundCodec .truncated) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0157
  IO.println s!"case_0157 {passed}"
  unless passed do throw (IO.userError "case_0157 failed") : IO Unit)
def case_0158 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .truncated))
#eval (do
  let passed : Bool := case_0158
  IO.println s!"case_0158 {passed}"
  unless passed do throw (IO.userError "case_0158 failed") : IO Unit)
def case_0159 : Bool := decide (Reject.encode (.inboundCodec .badMagic) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0159
  IO.println s!"case_0159 {passed}"
  unless passed do throw (IO.userError "case_0159 failed") : IO Unit)
def case_0160 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .badMagic))
#eval (do
  let passed : Bool := case_0160
  IO.println s!"case_0160 {passed}"
  unless passed do throw (IO.userError "case_0160 failed") : IO Unit)
def case_0161 : Bool := decide (Reject.encode (.inboundCodec .badVersion) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0161
  IO.println s!"case_0161 {passed}"
  unless passed do throw (IO.userError "case_0161 failed") : IO Unit)
def case_0162 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .badVersion))
#eval (do
  let passed : Bool := case_0162
  IO.println s!"case_0162 {passed}"
  unless passed do throw (IO.userError "case_0162 failed") : IO Unit)
def case_0163 : Bool := decide (Reject.encode (.inboundCodec .badTag) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0163
  IO.println s!"case_0163 {passed}"
  unless passed do throw (IO.userError "case_0163 failed") : IO Unit)
def case_0164 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .badTag))
#eval (do
  let passed : Bool := case_0164
  IO.println s!"case_0164 {passed}"
  unless passed do throw (IO.userError "case_0164 failed") : IO Unit)
def case_0165 : Bool := decide (Reject.encode (.inboundCodec .nonCanonicalNat) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0165
  IO.println s!"case_0165 {passed}"
  unless passed do throw (IO.userError "case_0165 failed") : IO Unit)
def case_0166 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .nonCanonicalNat))
#eval (do
  let passed : Bool := case_0166
  IO.println s!"case_0166 {passed}"
  unless passed do throw (IO.userError "case_0166 failed") : IO Unit)
def case_0167 : Bool := decide (Reject.encode (.inboundCodec .malformedUTF8) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0167
  IO.println s!"case_0167 {passed}"
  unless passed do throw (IO.userError "case_0167 failed") : IO Unit)
def case_0168 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .malformedUTF8))
#eval (do
  let passed : Bool := case_0168
  IO.println s!"case_0168 {passed}"
  unless passed do throw (IO.userError "case_0168 failed") : IO Unit)
def case_0169 : Bool := decide (Reject.encode (.inboundCodec .trailingBytes) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0169
  IO.println s!"case_0169 {passed}"
  unless passed do throw (IO.userError "case_0169 failed") : IO Unit)
def case_0170 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .trailingBytes))
#eval (do
  let passed : Bool := case_0170
  IO.println s!"case_0170 {passed}"
  unless passed do throw (IO.userError "case_0170 failed") : IO Unit)
def case_0171 : Bool := decide (Reject.encode (.inboundCodec .tooLarge) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0171
  IO.println s!"case_0171 {passed}"
  unless passed do throw (IO.userError "case_0171 failed") : IO Unit)
def case_0172 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .tooLarge))
#eval (do
  let passed : Bool := case_0172
  IO.println s!"case_0172 {passed}"
  unless passed do throw (IO.userError "case_0172 failed") : IO Unit)
def case_0173 : Bool := decide (Reject.encode (.inboundCodec .tooDeep) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0173
  IO.println s!"case_0173 {passed}"
  unless passed do throw (IO.userError "case_0173 failed") : IO Unit)
def case_0174 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .tooDeep))
#eval (do
  let passed : Bool := case_0174
  IO.println s!"case_0174 {passed}"
  unless passed do throw (IO.userError "case_0174 failed") : IO Unit)
def case_0175 : Bool := decide (Reject.encode (.inboundCodec .natTooWide) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0175
  IO.println s!"case_0175 {passed}"
  unless passed do throw (IO.userError "case_0175 failed") : IO Unit)
def case_0176 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.inboundCodec .natTooWide))
#eval (do
  let passed : Bool := case_0176
  IO.println s!"case_0176 {passed}"
  unless passed do throw (IO.userError "case_0176 failed") : IO Unit)
def case_0177 : Bool := decide (Reject.encode (.resource .allocationExhausted) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0177
  IO.println s!"case_0177 {passed}"
  unless passed do throw (IO.userError "case_0177 failed") : IO Unit)
def case_0178 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.resource .allocationExhausted))
#eval (do
  let passed : Bool := case_0178
  IO.println s!"case_0178 {passed}"
  unless passed do throw (IO.userError "case_0178 failed") : IO Unit)
def case_0179 : Bool := decide (Reject.encode (.resource .wireValueOutOfRange) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0179
  IO.println s!"case_0179 {passed}"
  unless passed do throw (IO.userError "case_0179 failed") : IO Unit)
def case_0180 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.resource .wireValueOutOfRange))
#eval (do
  let passed : Bool := case_0180
  IO.println s!"case_0180 {passed}"
  unless passed do throw (IO.userError "case_0180 failed") : IO Unit)
def case_0181 : Bool := decide (Reject.encode (.resource .identifierExhausted) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0181
  IO.println s!"case_0181 {passed}"
  unless passed do throw (IO.userError "case_0181 failed") : IO Unit)
def case_0182 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.resource .identifierExhausted))
#eval (do
  let passed : Bool := case_0182
  IO.println s!"case_0182 {passed}"
  unless passed do throw (IO.userError "case_0182 failed") : IO Unit)
def case_0183 : Bool := decide (Reject.encode (.requestDecode .rawTooLarge) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0183
  IO.println s!"case_0183 {passed}"
  unless passed do throw (IO.userError "case_0183 failed") : IO Unit)
def case_0184 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .rawTooLarge))
#eval (do
  let passed : Bool := case_0184
  IO.println s!"case_0184 {passed}"
  unless passed do throw (IO.userError "case_0184 failed") : IO Unit)
def case_0185 : Bool := decide (Reject.encode (.requestDecode .rawTruncated) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0185
  IO.println s!"case_0185 {passed}"
  unless passed do throw (IO.userError "case_0185 failed") : IO Unit)
def case_0186 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .rawTruncated))
#eval (do
  let passed : Bool := case_0186
  IO.println s!"case_0186 {passed}"
  unless passed do throw (IO.userError "case_0186 failed") : IO Unit)
def case_0187 : Bool := decide (Reject.encode (.requestDecode .rawBadMagic) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0187
  IO.println s!"case_0187 {passed}"
  unless passed do throw (IO.userError "case_0187 failed") : IO Unit)
def case_0188 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .rawBadMagic))
#eval (do
  let passed : Bool := case_0188
  IO.println s!"case_0188 {passed}"
  unless passed do throw (IO.userError "case_0188 failed") : IO Unit)
def case_0189 : Bool := decide (Reject.encode (.requestDecode .rawBadVersion) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0189
  IO.println s!"case_0189 {passed}"
  unless passed do throw (IO.userError "case_0189 failed") : IO Unit)
def case_0190 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .rawBadVersion))
#eval (do
  let passed : Bool := case_0190
  IO.println s!"case_0190 {passed}"
  unless passed do throw (IO.userError "case_0190 failed") : IO Unit)
def case_0191 : Bool := decide (Reject.encode (.requestDecode .rawMalformedUTF8) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0191
  IO.println s!"case_0191 {passed}"
  unless passed do throw (IO.userError "case_0191 failed") : IO Unit)
def case_0192 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .rawMalformedUTF8))
#eval (do
  let passed : Bool := case_0192
  IO.println s!"case_0192 {passed}"
  unless passed do throw (IO.userError "case_0192 failed") : IO Unit)
def case_0193 : Bool := decide (Reject.encode (.requestDecode .rawTrailingBytes) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0193
  IO.println s!"case_0193 {passed}"
  unless passed do throw (IO.userError "case_0193 failed") : IO Unit)
def case_0194 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,5,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .rawTrailingBytes))
#eval (do
  let passed : Bool := case_0194
  IO.println s!"case_0194 {passed}"
  unless passed do throw (IO.userError "case_0194 failed") : IO Unit)
def case_0195 : Bool := decide (Reject.encode (.requestDecode .rawImpossibleCount) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0195
  IO.println s!"case_0195 {passed}"
  unless passed do throw (IO.userError "case_0195 failed") : IO Unit)
def case_0196 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .rawImpossibleCount))
#eval (do
  let passed : Bool := case_0196
  IO.println s!"case_0196 {passed}"
  unless passed do throw (IO.userError "case_0196 failed") : IO Unit)
def case_0197 : Bool := decide (Reject.encode (.requestDecode .invalidSchema) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0197
  IO.println s!"case_0197 {passed}"
  unless passed do throw (IO.userError "case_0197 failed") : IO Unit)
def case_0198 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .invalidSchema))
#eval (do
  let passed : Bool := case_0198
  IO.println s!"case_0198 {passed}"
  unless passed do throw (IO.userError "case_0198 failed") : IO Unit)
def case_0199 : Bool := decide (Reject.encode (.requestDecode .invalidRecord) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0199
  IO.println s!"case_0199 {passed}"
  unless passed do throw (IO.userError "case_0199 failed") : IO Unit)
def case_0200 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .invalidRecord))
#eval (do
  let passed : Bool := case_0200
  IO.println s!"case_0200 {passed}"
  unless passed do throw (IO.userError "case_0200 failed") : IO Unit)
def case_0201 : Bool := decide (Reject.encode (.requestDecode .invalidKind) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0201
  IO.println s!"case_0201 {passed}"
  unless passed do throw (IO.userError "case_0201 failed") : IO Unit)
def case_0202 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,9,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .invalidKind))
#eval (do
  let passed : Bool := case_0202
  IO.println s!"case_0202 {passed}"
  unless passed do throw (IO.userError "case_0202 failed") : IO Unit)
def case_0203 : Bool := decide (Reject.encode (.requestDecode .invalidOrigin) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0203
  IO.println s!"case_0203 {passed}"
  unless passed do throw (IO.userError "case_0203 failed") : IO Unit)
def case_0204 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .invalidOrigin))
#eval (do
  let passed : Bool := case_0204
  IO.println s!"case_0204 {passed}"
  unless passed do throw (IO.userError "case_0204 failed") : IO Unit)
def case_0205 : Bool := decide (Reject.encode (.requestDecode .reservedWord) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0205
  IO.println s!"case_0205 {passed}"
  unless passed do throw (IO.userError "case_0205 failed") : IO Unit)
def case_0206 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .reservedWord))
#eval (do
  let passed : Bool := case_0206
  IO.println s!"case_0206 {passed}"
  unless passed do throw (IO.userError "case_0206 failed") : IO Unit)
def case_0207 : Bool := decide (Reject.encode (.requestDecode .packWrongCount) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0207
  IO.println s!"case_0207 {passed}"
  unless passed do throw (IO.userError "case_0207 failed") : IO Unit)
def case_0208 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,12,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .packWrongCount))
#eval (do
  let passed : Bool := case_0208
  IO.println s!"case_0208 {passed}"
  unless passed do throw (IO.userError "case_0208 failed") : IO Unit)
def case_0209 : Bool := decide (Reject.encode (.requestDecode .packNonzeroPadding) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,13,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0209
  IO.println s!"case_0209 {passed}"
  unless passed do throw (IO.userError "case_0209 failed") : IO Unit)
def case_0210 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,13,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.requestDecode .packNonzeroPadding))
#eval (do
  let passed : Bool := case_0210
  IO.println s!"case_0210 {passed}"
  unless passed do throw (IO.userError "case_0210 failed") : IO Unit)
def case_0211 : Bool := decide (Reject.encode (.commandCodec 4294967295 .truncated) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,0,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0211
  IO.println s!"case_0211 {passed}"
  unless passed do throw (IO.userError "case_0211 failed") : IO Unit)
def case_0212 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,0,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .truncated))
#eval (do
  let passed : Bool := case_0212
  IO.println s!"case_0212 {passed}"
  unless passed do throw (IO.userError "case_0212 failed") : IO Unit)
def case_0213 : Bool := decide (Reject.encode (.commandCodec 4294967295 .badMagic) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,1,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0213
  IO.println s!"case_0213 {passed}"
  unless passed do throw (IO.userError "case_0213 failed") : IO Unit)
def case_0214 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,1,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .badMagic))
#eval (do
  let passed : Bool := case_0214
  IO.println s!"case_0214 {passed}"
  unless passed do throw (IO.userError "case_0214 failed") : IO Unit)
def case_0215 : Bool := decide (Reject.encode (.commandCodec 4294967295 .badVersion) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,2,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0215
  IO.println s!"case_0215 {passed}"
  unless passed do throw (IO.userError "case_0215 failed") : IO Unit)
def case_0216 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,2,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .badVersion))
#eval (do
  let passed : Bool := case_0216
  IO.println s!"case_0216 {passed}"
  unless passed do throw (IO.userError "case_0216 failed") : IO Unit)
def case_0217 : Bool := decide (Reject.encode (.commandCodec 4294967295 .badTag) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,3,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0217
  IO.println s!"case_0217 {passed}"
  unless passed do throw (IO.userError "case_0217 failed") : IO Unit)
def case_0218 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,3,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .badTag))
#eval (do
  let passed : Bool := case_0218
  IO.println s!"case_0218 {passed}"
  unless passed do throw (IO.userError "case_0218 failed") : IO Unit)
def case_0219 : Bool := decide (Reject.encode (.commandCodec 4294967295 .nonCanonicalNat) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,4,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0219
  IO.println s!"case_0219 {passed}"
  unless passed do throw (IO.userError "case_0219 failed") : IO Unit)
def case_0220 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,4,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .nonCanonicalNat))
#eval (do
  let passed : Bool := case_0220
  IO.println s!"case_0220 {passed}"
  unless passed do throw (IO.userError "case_0220 failed") : IO Unit)
def case_0221 : Bool := decide (Reject.encode (.commandCodec 4294967295 .malformedUTF8) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,5,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0221
  IO.println s!"case_0221 {passed}"
  unless passed do throw (IO.userError "case_0221 failed") : IO Unit)
def case_0222 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,5,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .malformedUTF8))
#eval (do
  let passed : Bool := case_0222
  IO.println s!"case_0222 {passed}"
  unless passed do throw (IO.userError "case_0222 failed") : IO Unit)
def case_0223 : Bool := decide (Reject.encode (.commandCodec 4294967295 .trailingBytes) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,6,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0223
  IO.println s!"case_0223 {passed}"
  unless passed do throw (IO.userError "case_0223 failed") : IO Unit)
def case_0224 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,6,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .trailingBytes))
#eval (do
  let passed : Bool := case_0224
  IO.println s!"case_0224 {passed}"
  unless passed do throw (IO.userError "case_0224 failed") : IO Unit)
def case_0225 : Bool := decide (Reject.encode (.commandCodec 4294967295 .tooLarge) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,7,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0225
  IO.println s!"case_0225 {passed}"
  unless passed do throw (IO.userError "case_0225 failed") : IO Unit)
def case_0226 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,7,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .tooLarge))
#eval (do
  let passed : Bool := case_0226
  IO.println s!"case_0226 {passed}"
  unless passed do throw (IO.userError "case_0226 failed") : IO Unit)
def case_0227 : Bool := decide (Reject.encode (.commandCodec 4294967295 .tooDeep) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,8,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0227
  IO.println s!"case_0227 {passed}"
  unless passed do throw (IO.userError "case_0227 failed") : IO Unit)
def case_0228 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,8,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .tooDeep))
#eval (do
  let passed : Bool := case_0228
  IO.println s!"case_0228 {passed}"
  unless passed do throw (IO.userError "case_0228 failed") : IO Unit)
def case_0229 : Bool := decide (Reject.encode (.commandCodec 4294967295 .natTooWide) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,9,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0229
  IO.println s!"case_0229 {passed}"
  unless passed do throw (IO.userError "case_0229 failed") : IO Unit)
def case_0230 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,9,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandCodec 4294967295 .natTooWide))
#eval (do
  let passed : Bool := case_0230
  IO.println s!"case_0230 {passed}"
  unless passed do throw (IO.userError "case_0230 failed") : IO Unit)
def case_0231 : Bool := decide (Reject.encode (.wrongModuleEpoch) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0231
  IO.println s!"case_0231 {passed}"
  unless passed do throw (IO.userError "case_0231 failed") : IO Unit)
def case_0232 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.wrongModuleEpoch))
#eval (do
  let passed : Bool := case_0232
  IO.println s!"case_0232 {passed}"
  unless passed do throw (IO.userError "case_0232 failed") : IO Unit)
def case_0233 : Bool := decide (Reject.encode (.commandTooMany) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0233
  IO.println s!"case_0233 {passed}"
  unless passed do throw (IO.userError "case_0233 failed") : IO Unit)
def case_0234 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandTooMany))
#eval (do
  let passed : Bool := case_0234
  IO.println s!"case_0234 {passed}"
  unless passed do throw (IO.userError "case_0234 failed") : IO Unit)
def case_0235 : Bool := decide (Reject.encode (.commandNotCommand 4294967295) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,5,0,0,0,0,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0235
  IO.println s!"case_0235 {passed}"
  unless passed do throw (IO.userError "case_0235 failed") : IO Unit)
def case_0236 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,5,0,0,0,0,0,0,0,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandNotCommand 4294967295))
#eval (do
  let passed : Bool := case_0236
  IO.println s!"case_0236 {passed}"
  unless passed do throw (IO.userError "case_0236 failed") : IO Unit)
def case_0237 : Bool := decide (Reject.encode (.commandTotalTooLarge) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0237
  IO.println s!"case_0237 {passed}"
  unless passed do throw (IO.userError "case_0237 failed") : IO Unit)
def case_0238 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.commandTotalTooLarge))
#eval (do
  let passed : Bool := case_0238
  IO.println s!"case_0238 {passed}"
  unless passed do throw (IO.userError "case_0238 failed") : IO Unit)
def case_0239 : Bool := decide (Reject.encode (.capacity 17 29) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0239
  IO.println s!"case_0239 {passed}"
  unless passed do throw (IO.userError "case_0239 failed") : IO Unit)
def case_0240 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.capacity 17 29))
#eval (do
  let passed : Bool := case_0240
  IO.println s!"case_0240 {passed}"
  unless passed do throw (IO.userError "case_0240 failed") : IO Unit)
def case_0241 : Bool := decide (Reject.encode (.capacity 4294967295 4294967295) = .ok [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,255,255,255,255,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0])
#eval (do
  let passed : Bool := case_0241
  IO.println s!"case_0241 {passed}"
  unless passed do throw (IO.userError "case_0241 failed") : IO Unit)
def case_0242 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,255,255,255,255,255,255,255,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .ok (.capacity 4294967295 4294967295))
#eval (do
  let passed : Bool := case_0242
  IO.println s!"case_0242 {passed}"
  unless passed do throw (IO.userError "case_0242 failed") : IO Unit)
def case_0243 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,16,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0243
  IO.println s!"case_0243 {passed}"
  unless passed do throw (IO.userError "case_0243 failed") : IO Unit)
def case_0244 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0244
  IO.println s!"case_0244 {passed}"
  unless passed do throw (IO.userError "case_0244 failed") : IO Unit)
def case_0245 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,255,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0245
  IO.println s!"case_0245 {passed}"
  unless passed do throw (IO.userError "case_0245 failed") : IO Unit)
def case_0246 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,4,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0246
  IO.println s!"case_0246 {passed}"
  unless passed do throw (IO.userError "case_0246 failed") : IO Unit)
def case_0247 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0247
  IO.println s!"case_0247 {passed}"
  unless passed do throw (IO.userError "case_0247 failed") : IO Unit)
def case_0248 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0248
  IO.println s!"case_0248 {passed}"
  unless passed do throw (IO.userError "case_0248 failed") : IO Unit)
def case_0249 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0249
  IO.println s!"case_0249 {passed}"
  unless passed do throw (IO.userError "case_0249 failed") : IO Unit)
def case_0250 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,5,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0250
  IO.println s!"case_0250 {passed}"
  unless passed do throw (IO.userError "case_0250 failed") : IO Unit)
def case_0251 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0251
  IO.println s!"case_0251 {passed}"
  unless passed do throw (IO.userError "case_0251 failed") : IO Unit)
def case_0252 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0252
  IO.println s!"case_0252 {passed}"
  unless passed do throw (IO.userError "case_0252 failed") : IO Unit)
def case_0253 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0253
  IO.println s!"case_0253 {passed}"
  unless passed do throw (IO.userError "case_0253 failed") : IO Unit)
def case_0254 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0254
  IO.println s!"case_0254 {passed}"
  unless passed do throw (IO.userError "case_0254 failed") : IO Unit)
def case_0255 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,15,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0255
  IO.println s!"case_0255 {passed}"
  unless passed do throw (IO.userError "case_0255 failed") : IO Unit)
def case_0256 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,11,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0256
  IO.println s!"case_0256 {passed}"
  unless passed do throw (IO.userError "case_0256 failed") : IO Unit)
def case_0257 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0257
  IO.println s!"case_0257 {passed}"
  unless passed do throw (IO.userError "case_0257 failed") : IO Unit)
def case_0258 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0258
  IO.println s!"case_0258 {passed}"
  unless passed do throw (IO.userError "case_0258 failed") : IO Unit)
def case_0259 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0259
  IO.println s!"case_0259 {passed}"
  unless passed do throw (IO.userError "case_0259 failed") : IO Unit)
def case_0260 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0260
  IO.println s!"case_0260 {passed}"
  unless passed do throw (IO.userError "case_0260 failed") : IO Unit)
def case_0261 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0261
  IO.println s!"case_0261 {passed}"
  unless passed do throw (IO.userError "case_0261 failed") : IO Unit)
def case_0262 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,2,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0262
  IO.println s!"case_0262 {passed}"
  unless passed do throw (IO.userError "case_0262 failed") : IO Unit)
def case_0263 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0263
  IO.println s!"case_0263 {passed}"
  unless passed do throw (IO.userError "case_0263 failed") : IO Unit)
def case_0264 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,3,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0264
  IO.println s!"case_0264 {passed}"
  unless passed do throw (IO.userError "case_0264 failed") : IO Unit)
def case_0265 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0265
  IO.println s!"case_0265 {passed}"
  unless passed do throw (IO.userError "case_0265 failed") : IO Unit)
def case_0266 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0266
  IO.println s!"case_0266 {passed}"
  unless passed do throw (IO.userError "case_0266 failed") : IO Unit)
def case_0267 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0267
  IO.println s!"case_0267 {passed}"
  unless passed do throw (IO.userError "case_0267 failed") : IO Unit)
def case_0268 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0268
  IO.println s!"case_0268 {passed}"
  unless passed do throw (IO.userError "case_0268 failed") : IO Unit)
def case_0269 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0269
  IO.println s!"case_0269 {passed}"
  unless passed do throw (IO.userError "case_0269 failed") : IO Unit)
def case_0270 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,8,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0270
  IO.println s!"case_0270 {passed}"
  unless passed do throw (IO.userError "case_0270 failed") : IO Unit)
def case_0271 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0271
  IO.println s!"case_0271 {passed}"
  unless passed do throw (IO.userError "case_0271 failed") : IO Unit)
def case_0272 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,10,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0272
  IO.println s!"case_0272 {passed}"
  unless passed do throw (IO.userError "case_0272 failed") : IO Unit)
def case_0273 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,5,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0273
  IO.println s!"case_0273 {passed}"
  unless passed do throw (IO.userError "case_0273 failed") : IO Unit)
def case_0274 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,6,0,0,0,0,0,0,0,7,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidCode)
#eval (do
  let passed : Bool := case_0274
  IO.println s!"case_0274 {passed}"
  unless passed do throw (IO.userError "case_0274 failed") : IO Unit)
def case_0275 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .reservedWord)
#eval (do
  let passed : Bool := case_0275
  IO.println s!"case_0275 {passed}"
  unless passed do throw (IO.userError "case_0275 failed") : IO Unit)
def case_0276 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = .error .reservedWord)
#eval (do
  let passed : Bool := case_0276
  IO.println s!"case_0276 {passed}"
  unless passed do throw (IO.userError "case_0276 failed") : IO Unit)
def case_0277 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,99,0,0,0,99,0,0,0,99,0,0,0,99,0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = .error .reservedWord)
#eval (do
  let passed : Bool := case_0277
  IO.println s!"case_0277 {passed}"
  unless passed do throw (IO.userError "case_0277 failed") : IO Unit)
def case_0278 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,5,0,0,0,99,0,0,0,99,0,0,0,99,0,0,0,99,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0278
  IO.println s!"case_0278 {passed}"
  unless passed do throw (IO.userError "case_0278 failed") : IO Unit)
def case_0279 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,1,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0279
  IO.println s!"case_0279 {passed}"
  unless passed do throw (IO.userError "case_0279 failed") : IO Unit)
def case_0280 : Bool := decide ((match (Request2.decode []).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0280
  IO.println s!"case_0280 {passed}"
  unless passed do throw (IO.userError "case_0280 failed") : IO Unit)
def case_0281 : Bool := decide ((match (Request2.decode [76]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0281
  IO.println s!"case_0281 {passed}"
  unless passed do throw (IO.userError "case_0281 failed") : IO Unit)
def case_0282 : Bool := decide ((match (Request2.decode [76,80]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0282
  IO.println s!"case_0282 {passed}"
  unless passed do throw (IO.userError "case_0282 failed") : IO Unit)
def case_0283 : Bool := decide ((match (Request2.decode [76,80,82]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0283
  IO.println s!"case_0283 {passed}"
  unless passed do throw (IO.userError "case_0283 failed") : IO Unit)
def case_0284 : Bool := decide ((match (Request2.decode [76,80,82,84]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0284
  IO.println s!"case_0284 {passed}"
  unless passed do throw (IO.userError "case_0284 failed") : IO Unit)
def case_0285 : Bool := decide ((match (Request2.decode [76,80,82,84,2]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0285
  IO.println s!"case_0285 {passed}"
  unless passed do throw (IO.userError "case_0285 failed") : IO Unit)
def case_0286 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0286
  IO.println s!"case_0286 {passed}"
  unless passed do throw (IO.userError "case_0286 failed") : IO Unit)
def case_0287 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0287
  IO.println s!"case_0287 {passed}"
  unless passed do throw (IO.userError "case_0287 failed") : IO Unit)
def case_0288 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0288
  IO.println s!"case_0288 {passed}"
  unless passed do throw (IO.userError "case_0288 failed") : IO Unit)
def case_0289 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0289
  IO.println s!"case_0289 {passed}"
  unless passed do throw (IO.userError "case_0289 failed") : IO Unit)
def case_0290 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0290
  IO.println s!"case_0290 {passed}"
  unless passed do throw (IO.userError "case_0290 failed") : IO Unit)
def case_0291 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0291
  IO.println s!"case_0291 {passed}"
  unless passed do throw (IO.userError "case_0291 failed") : IO Unit)
def case_0292 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0292
  IO.println s!"case_0292 {passed}"
  unless passed do throw (IO.userError "case_0292 failed") : IO Unit)
def case_0293 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0293
  IO.println s!"case_0293 {passed}"
  unless passed do throw (IO.userError "case_0293 failed") : IO Unit)
def case_0294 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0294
  IO.println s!"case_0294 {passed}"
  unless passed do throw (IO.userError "case_0294 failed") : IO Unit)
def case_0295 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0295
  IO.println s!"case_0295 {passed}"
  unless passed do throw (IO.userError "case_0295 failed") : IO Unit)
def case_0296 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0296
  IO.println s!"case_0296 {passed}"
  unless passed do throw (IO.userError "case_0296 failed") : IO Unit)
def case_0297 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0297
  IO.println s!"case_0297 {passed}"
  unless passed do throw (IO.userError "case_0297 failed") : IO Unit)
def case_0298 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0298
  IO.println s!"case_0298 {passed}"
  unless passed do throw (IO.userError "case_0298 failed") : IO Unit)
def case_0299 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0299
  IO.println s!"case_0299 {passed}"
  unless passed do throw (IO.userError "case_0299 failed") : IO Unit)
def case_0300 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0300
  IO.println s!"case_0300 {passed}"
  unless passed do throw (IO.userError "case_0300 failed") : IO Unit)
def case_0301 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0301
  IO.println s!"case_0301 {passed}"
  unless passed do throw (IO.userError "case_0301 failed") : IO Unit)
def case_0302 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0302
  IO.println s!"case_0302 {passed}"
  unless passed do throw (IO.userError "case_0302 failed") : IO Unit)
def case_0303 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0303
  IO.println s!"case_0303 {passed}"
  unless passed do throw (IO.userError "case_0303 failed") : IO Unit)
def case_0304 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0304
  IO.println s!"case_0304 {passed}"
  unless passed do throw (IO.userError "case_0304 failed") : IO Unit)
def case_0305 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0305
  IO.println s!"case_0305 {passed}"
  unless passed do throw (IO.userError "case_0305 failed") : IO Unit)
def case_0306 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0306
  IO.println s!"case_0306 {passed}"
  unless passed do throw (IO.userError "case_0306 failed") : IO Unit)
def case_0307 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0307
  IO.println s!"case_0307 {passed}"
  unless passed do throw (IO.userError "case_0307 failed") : IO Unit)
def case_0308 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0308
  IO.println s!"case_0308 {passed}"
  unless passed do throw (IO.userError "case_0308 failed") : IO Unit)
def case_0309 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0309
  IO.println s!"case_0309 {passed}"
  unless passed do throw (IO.userError "case_0309 failed") : IO Unit)
def case_0310 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0310
  IO.println s!"case_0310 {passed}"
  unless passed do throw (IO.userError "case_0310 failed") : IO Unit)
def case_0311 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0311
  IO.println s!"case_0311 {passed}"
  unless passed do throw (IO.userError "case_0311 failed") : IO Unit)
def case_0312 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0312
  IO.println s!"case_0312 {passed}"
  unless passed do throw (IO.userError "case_0312 failed") : IO Unit)
def case_0313 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0313
  IO.println s!"case_0313 {passed}"
  unless passed do throw (IO.userError "case_0313 failed") : IO Unit)
def case_0314 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0314
  IO.println s!"case_0314 {passed}"
  unless passed do throw (IO.userError "case_0314 failed") : IO Unit)
def case_0315 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0315
  IO.println s!"case_0315 {passed}"
  unless passed do throw (IO.userError "case_0315 failed") : IO Unit)
def case_0316 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0316
  IO.println s!"case_0316 {passed}"
  unless passed do throw (IO.userError "case_0316 failed") : IO Unit)
def case_0317 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0317
  IO.println s!"case_0317 {passed}"
  unless passed do throw (IO.userError "case_0317 failed") : IO Unit)
def case_0318 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0318
  IO.println s!"case_0318 {passed}"
  unless passed do throw (IO.userError "case_0318 failed") : IO Unit)
def case_0319 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0319
  IO.println s!"case_0319 {passed}"
  unless passed do throw (IO.userError "case_0319 failed") : IO Unit)
def case_0320 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0320
  IO.println s!"case_0320 {passed}"
  unless passed do throw (IO.userError "case_0320 failed") : IO Unit)
def case_0321 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0321
  IO.println s!"case_0321 {passed}"
  unless passed do throw (IO.userError "case_0321 failed") : IO Unit)
def case_0322 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0322
  IO.println s!"case_0322 {passed}"
  unless passed do throw (IO.userError "case_0322 failed") : IO Unit)
def case_0323 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0323
  IO.println s!"case_0323 {passed}"
  unless passed do throw (IO.userError "case_0323 failed") : IO Unit)
def case_0324 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0324
  IO.println s!"case_0324 {passed}"
  unless passed do throw (IO.userError "case_0324 failed") : IO Unit)
def case_0325 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0325
  IO.println s!"case_0325 {passed}"
  unless passed do throw (IO.userError "case_0325 failed") : IO Unit)
def case_0326 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0326
  IO.println s!"case_0326 {passed}"
  unless passed do throw (IO.userError "case_0326 failed") : IO Unit)
def case_0327 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0327
  IO.println s!"case_0327 {passed}"
  unless passed do throw (IO.userError "case_0327 failed") : IO Unit)
def case_0328 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0328
  IO.println s!"case_0328 {passed}"
  unless passed do throw (IO.userError "case_0328 failed") : IO Unit)
def case_0329 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0329
  IO.println s!"case_0329 {passed}"
  unless passed do throw (IO.userError "case_0329 failed") : IO Unit)
def case_0330 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0330
  IO.println s!"case_0330 {passed}"
  unless passed do throw (IO.userError "case_0330 failed") : IO Unit)
def case_0331 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0331
  IO.println s!"case_0331 {passed}"
  unless passed do throw (IO.userError "case_0331 failed") : IO Unit)
def case_0332 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0332
  IO.println s!"case_0332 {passed}"
  unless passed do throw (IO.userError "case_0332 failed") : IO Unit)
def case_0333 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0333
  IO.println s!"case_0333 {passed}"
  unless passed do throw (IO.userError "case_0333 failed") : IO Unit)
def case_0334 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0334
  IO.println s!"case_0334 {passed}"
  unless passed do throw (IO.userError "case_0334 failed") : IO Unit)
def case_0335 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0335
  IO.println s!"case_0335 {passed}"
  unless passed do throw (IO.userError "case_0335 failed") : IO Unit)
def case_0336 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0336
  IO.println s!"case_0336 {passed}"
  unless passed do throw (IO.userError "case_0336 failed") : IO Unit)
def case_0337 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0337
  IO.println s!"case_0337 {passed}"
  unless passed do throw (IO.userError "case_0337 failed") : IO Unit)
def case_0338 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0338
  IO.println s!"case_0338 {passed}"
  unless passed do throw (IO.userError "case_0338 failed") : IO Unit)
def case_0339 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0339
  IO.println s!"case_0339 {passed}"
  unless passed do throw (IO.userError "case_0339 failed") : IO Unit)
def case_0340 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0340
  IO.println s!"case_0340 {passed}"
  unless passed do throw (IO.userError "case_0340 failed") : IO Unit)
def case_0341 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0341
  IO.println s!"case_0341 {passed}"
  unless passed do throw (IO.userError "case_0341 failed") : IO Unit)
def case_0342 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0342
  IO.println s!"case_0342 {passed}"
  unless passed do throw (IO.userError "case_0342 failed") : IO Unit)
def case_0343 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0343
  IO.println s!"case_0343 {passed}"
  unless passed do throw (IO.userError "case_0343 failed") : IO Unit)
def case_0344 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0344
  IO.println s!"case_0344 {passed}"
  unless passed do throw (IO.userError "case_0344 failed") : IO Unit)
def case_0345 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0345
  IO.println s!"case_0345 {passed}"
  unless passed do throw (IO.userError "case_0345 failed") : IO Unit)
def case_0346 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0346
  IO.println s!"case_0346 {passed}"
  unless passed do throw (IO.userError "case_0346 failed") : IO Unit)
def case_0347 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0347
  IO.println s!"case_0347 {passed}"
  unless passed do throw (IO.userError "case_0347 failed") : IO Unit)
def case_0348 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0348
  IO.println s!"case_0348 {passed}"
  unless passed do throw (IO.userError "case_0348 failed") : IO Unit)
def case_0349 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0349
  IO.println s!"case_0349 {passed}"
  unless passed do throw (IO.userError "case_0349 failed") : IO Unit)
def case_0350 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0350
  IO.println s!"case_0350 {passed}"
  unless passed do throw (IO.userError "case_0350 failed") : IO Unit)
def case_0351 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0351
  IO.println s!"case_0351 {passed}"
  unless passed do throw (IO.userError "case_0351 failed") : IO Unit)
def case_0352 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0352
  IO.println s!"case_0352 {passed}"
  unless passed do throw (IO.userError "case_0352 failed") : IO Unit)
def case_0353 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0353
  IO.println s!"case_0353 {passed}"
  unless passed do throw (IO.userError "case_0353 failed") : IO Unit)
def case_0354 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206,187]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0354
  IO.println s!"case_0354 {passed}"
  unless passed do throw (IO.userError "case_0354 failed") : IO Unit)
def case_0355 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206,187,240]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0355
  IO.println s!"case_0355 {passed}"
  unless passed do throw (IO.userError "case_0355 failed") : IO Unit)
def case_0356 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206,187,240,159]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0356
  IO.println s!"case_0356 {passed}"
  unless passed do throw (IO.userError "case_0356 failed") : IO Unit)
def case_0357 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206,187,240,159,153]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0357
  IO.println s!"case_0357 {passed}"
  unless passed do throw (IO.userError "case_0357 failed") : IO Unit)
def case_0358 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,6,0,0,0,206,187,240,159,153,130,0,0,0,0,120]).map (·.fields) = .error (.raw .trailingBytes))
#eval (do
  let passed : Bool := case_0358
  IO.println s!"case_0358 {passed}"
  unless passed do throw (IO.userError "case_0358 failed") : IO Unit)
def case_0359 : Bool := decide ((match (Request2.decode []).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0359
  IO.println s!"case_0359 {passed}"
  unless passed do throw (IO.userError "case_0359 failed") : IO Unit)
def case_0360 : Bool := decide ((match (Request2.decode [76]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0360
  IO.println s!"case_0360 {passed}"
  unless passed do throw (IO.userError "case_0360 failed") : IO Unit)
def case_0361 : Bool := decide ((match (Request2.decode [76,80]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0361
  IO.println s!"case_0361 {passed}"
  unless passed do throw (IO.userError "case_0361 failed") : IO Unit)
def case_0362 : Bool := decide ((match (Request2.decode [76,80,82]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0362
  IO.println s!"case_0362 {passed}"
  unless passed do throw (IO.userError "case_0362 failed") : IO Unit)
def case_0363 : Bool := decide ((match (Request2.decode [76,80,82,84]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0363
  IO.println s!"case_0363 {passed}"
  unless passed do throw (IO.userError "case_0363 failed") : IO Unit)
def case_0364 : Bool := decide ((match (Request2.decode [76,80,82,84,2]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0364
  IO.println s!"case_0364 {passed}"
  unless passed do throw (IO.userError "case_0364 failed") : IO Unit)
def case_0365 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0365
  IO.println s!"case_0365 {passed}"
  unless passed do throw (IO.userError "case_0365 failed") : IO Unit)
def case_0366 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0366
  IO.println s!"case_0366 {passed}"
  unless passed do throw (IO.userError "case_0366 failed") : IO Unit)
def case_0367 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0367
  IO.println s!"case_0367 {passed}"
  unless passed do throw (IO.userError "case_0367 failed") : IO Unit)
def case_0368 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0368
  IO.println s!"case_0368 {passed}"
  unless passed do throw (IO.userError "case_0368 failed") : IO Unit)
def case_0369 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0369
  IO.println s!"case_0369 {passed}"
  unless passed do throw (IO.userError "case_0369 failed") : IO Unit)
def case_0370 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0370
  IO.println s!"case_0370 {passed}"
  unless passed do throw (IO.userError "case_0370 failed") : IO Unit)
def case_0371 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0371
  IO.println s!"case_0371 {passed}"
  unless passed do throw (IO.userError "case_0371 failed") : IO Unit)
def case_0372 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0372
  IO.println s!"case_0372 {passed}"
  unless passed do throw (IO.userError "case_0372 failed") : IO Unit)
def case_0373 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0373
  IO.println s!"case_0373 {passed}"
  unless passed do throw (IO.userError "case_0373 failed") : IO Unit)
def case_0374 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0374
  IO.println s!"case_0374 {passed}"
  unless passed do throw (IO.userError "case_0374 failed") : IO Unit)
def case_0375 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0375
  IO.println s!"case_0375 {passed}"
  unless passed do throw (IO.userError "case_0375 failed") : IO Unit)
def case_0376 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0376
  IO.println s!"case_0376 {passed}"
  unless passed do throw (IO.userError "case_0376 failed") : IO Unit)
def case_0377 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0377
  IO.println s!"case_0377 {passed}"
  unless passed do throw (IO.userError "case_0377 failed") : IO Unit)
def case_0378 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0378
  IO.println s!"case_0378 {passed}"
  unless passed do throw (IO.userError "case_0378 failed") : IO Unit)
def case_0379 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0379
  IO.println s!"case_0379 {passed}"
  unless passed do throw (IO.userError "case_0379 failed") : IO Unit)
def case_0380 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0380
  IO.println s!"case_0380 {passed}"
  unless passed do throw (IO.userError "case_0380 failed") : IO Unit)
def case_0381 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0381
  IO.println s!"case_0381 {passed}"
  unless passed do throw (IO.userError "case_0381 failed") : IO Unit)
def case_0382 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0382
  IO.println s!"case_0382 {passed}"
  unless passed do throw (IO.userError "case_0382 failed") : IO Unit)
def case_0383 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0383
  IO.println s!"case_0383 {passed}"
  unless passed do throw (IO.userError "case_0383 failed") : IO Unit)
def case_0384 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0384
  IO.println s!"case_0384 {passed}"
  unless passed do throw (IO.userError "case_0384 failed") : IO Unit)
def case_0385 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0385
  IO.println s!"case_0385 {passed}"
  unless passed do throw (IO.userError "case_0385 failed") : IO Unit)
def case_0386 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0386
  IO.println s!"case_0386 {passed}"
  unless passed do throw (IO.userError "case_0386 failed") : IO Unit)
def case_0387 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0387
  IO.println s!"case_0387 {passed}"
  unless passed do throw (IO.userError "case_0387 failed") : IO Unit)
def case_0388 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0388
  IO.println s!"case_0388 {passed}"
  unless passed do throw (IO.userError "case_0388 failed") : IO Unit)
def case_0389 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0389
  IO.println s!"case_0389 {passed}"
  unless passed do throw (IO.userError "case_0389 failed") : IO Unit)
def case_0390 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0390
  IO.println s!"case_0390 {passed}"
  unless passed do throw (IO.userError "case_0390 failed") : IO Unit)
def case_0391 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0391
  IO.println s!"case_0391 {passed}"
  unless passed do throw (IO.userError "case_0391 failed") : IO Unit)
def case_0392 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0392
  IO.println s!"case_0392 {passed}"
  unless passed do throw (IO.userError "case_0392 failed") : IO Unit)
def case_0393 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0393
  IO.println s!"case_0393 {passed}"
  unless passed do throw (IO.userError "case_0393 failed") : IO Unit)
def case_0394 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0394
  IO.println s!"case_0394 {passed}"
  unless passed do throw (IO.userError "case_0394 failed") : IO Unit)
def case_0395 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0395
  IO.println s!"case_0395 {passed}"
  unless passed do throw (IO.userError "case_0395 failed") : IO Unit)
def case_0396 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0396
  IO.println s!"case_0396 {passed}"
  unless passed do throw (IO.userError "case_0396 failed") : IO Unit)
def case_0397 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0397
  IO.println s!"case_0397 {passed}"
  unless passed do throw (IO.userError "case_0397 failed") : IO Unit)
def case_0398 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0398
  IO.println s!"case_0398 {passed}"
  unless passed do throw (IO.userError "case_0398 failed") : IO Unit)
def case_0399 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0399
  IO.println s!"case_0399 {passed}"
  unless passed do throw (IO.userError "case_0399 failed") : IO Unit)
def case_0400 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0400
  IO.println s!"case_0400 {passed}"
  unless passed do throw (IO.userError "case_0400 failed") : IO Unit)
def case_0401 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0401
  IO.println s!"case_0401 {passed}"
  unless passed do throw (IO.userError "case_0401 failed") : IO Unit)
def case_0402 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0402
  IO.println s!"case_0402 {passed}"
  unless passed do throw (IO.userError "case_0402 failed") : IO Unit)
def case_0403 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0403
  IO.println s!"case_0403 {passed}"
  unless passed do throw (IO.userError "case_0403 failed") : IO Unit)
def case_0404 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0404
  IO.println s!"case_0404 {passed}"
  unless passed do throw (IO.userError "case_0404 failed") : IO Unit)
def case_0405 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0405
  IO.println s!"case_0405 {passed}"
  unless passed do throw (IO.userError "case_0405 failed") : IO Unit)
def case_0406 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0406
  IO.println s!"case_0406 {passed}"
  unless passed do throw (IO.userError "case_0406 failed") : IO Unit)
def case_0407 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0407
  IO.println s!"case_0407 {passed}"
  unless passed do throw (IO.userError "case_0407 failed") : IO Unit)
def case_0408 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0408
  IO.println s!"case_0408 {passed}"
  unless passed do throw (IO.userError "case_0408 failed") : IO Unit)
def case_0409 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0409
  IO.println s!"case_0409 {passed}"
  unless passed do throw (IO.userError "case_0409 failed") : IO Unit)
def case_0410 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0410
  IO.println s!"case_0410 {passed}"
  unless passed do throw (IO.userError "case_0410 failed") : IO Unit)
def case_0411 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0411
  IO.println s!"case_0411 {passed}"
  unless passed do throw (IO.userError "case_0411 failed") : IO Unit)
def case_0412 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0412
  IO.println s!"case_0412 {passed}"
  unless passed do throw (IO.userError "case_0412 failed") : IO Unit)
def case_0413 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0413
  IO.println s!"case_0413 {passed}"
  unless passed do throw (IO.userError "case_0413 failed") : IO Unit)
def case_0414 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0414
  IO.println s!"case_0414 {passed}"
  unless passed do throw (IO.userError "case_0414 failed") : IO Unit)
def case_0415 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0415
  IO.println s!"case_0415 {passed}"
  unless passed do throw (IO.userError "case_0415 failed") : IO Unit)
def case_0416 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0416
  IO.println s!"case_0416 {passed}"
  unless passed do throw (IO.userError "case_0416 failed") : IO Unit)
def case_0417 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0417
  IO.println s!"case_0417 {passed}"
  unless passed do throw (IO.userError "case_0417 failed") : IO Unit)
def case_0418 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0418
  IO.println s!"case_0418 {passed}"
  unless passed do throw (IO.userError "case_0418 failed") : IO Unit)
def case_0419 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0419
  IO.println s!"case_0419 {passed}"
  unless passed do throw (IO.userError "case_0419 failed") : IO Unit)
def case_0420 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0420
  IO.println s!"case_0420 {passed}"
  unless passed do throw (IO.userError "case_0420 failed") : IO Unit)
def case_0421 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0421
  IO.println s!"case_0421 {passed}"
  unless passed do throw (IO.userError "case_0421 failed") : IO Unit)
def case_0422 : Bool := decide ((match (Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0,0,0,0,0]).map (·.fields) with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0422
  IO.println s!"case_0422 {passed}"
  unless passed do throw (IO.userError "case_0422 failed") : IO Unit)
def case_0423 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,9,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,5,0,0,0,1,2,3,4,5,0,0,0,0,0,0,0,0,0,0,0,120]).map (·.fields) = .error (.raw .trailingBytes))
#eval (do
  let passed : Bool := case_0423
  IO.println s!"case_0423 {passed}"
  unless passed do throw (IO.userError "case_0423 failed") : IO Unit)
def case_0424 : Bool := decide ((match Reject.decode [] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0424
  IO.println s!"case_0424 {passed}"
  unless passed do throw (IO.userError "case_0424 failed") : IO Unit)
def case_0425 : Bool := decide ((match Reject.decode [76] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0425
  IO.println s!"case_0425 {passed}"
  unless passed do throw (IO.userError "case_0425 failed") : IO Unit)
def case_0426 : Bool := decide ((match Reject.decode [76,80] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0426
  IO.println s!"case_0426 {passed}"
  unless passed do throw (IO.userError "case_0426 failed") : IO Unit)
def case_0427 : Bool := decide ((match Reject.decode [76,80,82] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0427
  IO.println s!"case_0427 {passed}"
  unless passed do throw (IO.userError "case_0427 failed") : IO Unit)
def case_0428 : Bool := decide ((match Reject.decode [76,80,82,84] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0428
  IO.println s!"case_0428 {passed}"
  unless passed do throw (IO.userError "case_0428 failed") : IO Unit)
def case_0429 : Bool := decide ((match Reject.decode [76,80,82,84,2] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0429
  IO.println s!"case_0429 {passed}"
  unless passed do throw (IO.userError "case_0429 failed") : IO Unit)
def case_0430 : Bool := decide ((match Reject.decode [76,80,82,84,2,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0430
  IO.println s!"case_0430 {passed}"
  unless passed do throw (IO.userError "case_0430 failed") : IO Unit)
def case_0431 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0431
  IO.println s!"case_0431 {passed}"
  unless passed do throw (IO.userError "case_0431 failed") : IO Unit)
def case_0432 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0432
  IO.println s!"case_0432 {passed}"
  unless passed do throw (IO.userError "case_0432 failed") : IO Unit)
def case_0433 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0433
  IO.println s!"case_0433 {passed}"
  unless passed do throw (IO.userError "case_0433 failed") : IO Unit)
def case_0434 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0434
  IO.println s!"case_0434 {passed}"
  unless passed do throw (IO.userError "case_0434 failed") : IO Unit)
def case_0435 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0435
  IO.println s!"case_0435 {passed}"
  unless passed do throw (IO.userError "case_0435 failed") : IO Unit)
def case_0436 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0436
  IO.println s!"case_0436 {passed}"
  unless passed do throw (IO.userError "case_0436 failed") : IO Unit)
def case_0437 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0437
  IO.println s!"case_0437 {passed}"
  unless passed do throw (IO.userError "case_0437 failed") : IO Unit)
def case_0438 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0438
  IO.println s!"case_0438 {passed}"
  unless passed do throw (IO.userError "case_0438 failed") : IO Unit)
def case_0439 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0439
  IO.println s!"case_0439 {passed}"
  unless passed do throw (IO.userError "case_0439 failed") : IO Unit)
def case_0440 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0440
  IO.println s!"case_0440 {passed}"
  unless passed do throw (IO.userError "case_0440 failed") : IO Unit)
def case_0441 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0441
  IO.println s!"case_0441 {passed}"
  unless passed do throw (IO.userError "case_0441 failed") : IO Unit)
def case_0442 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0442
  IO.println s!"case_0442 {passed}"
  unless passed do throw (IO.userError "case_0442 failed") : IO Unit)
def case_0443 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0443
  IO.println s!"case_0443 {passed}"
  unless passed do throw (IO.userError "case_0443 failed") : IO Unit)
def case_0444 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0444
  IO.println s!"case_0444 {passed}"
  unless passed do throw (IO.userError "case_0444 failed") : IO Unit)
def case_0445 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0445
  IO.println s!"case_0445 {passed}"
  unless passed do throw (IO.userError "case_0445 failed") : IO Unit)
def case_0446 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0446
  IO.println s!"case_0446 {passed}"
  unless passed do throw (IO.userError "case_0446 failed") : IO Unit)
def case_0447 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0447
  IO.println s!"case_0447 {passed}"
  unless passed do throw (IO.userError "case_0447 failed") : IO Unit)
def case_0448 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0448
  IO.println s!"case_0448 {passed}"
  unless passed do throw (IO.userError "case_0448 failed") : IO Unit)
def case_0449 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0449
  IO.println s!"case_0449 {passed}"
  unless passed do throw (IO.userError "case_0449 failed") : IO Unit)
def case_0450 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0450
  IO.println s!"case_0450 {passed}"
  unless passed do throw (IO.userError "case_0450 failed") : IO Unit)
def case_0451 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0451
  IO.println s!"case_0451 {passed}"
  unless passed do throw (IO.userError "case_0451 failed") : IO Unit)
def case_0452 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0452
  IO.println s!"case_0452 {passed}"
  unless passed do throw (IO.userError "case_0452 failed") : IO Unit)
def case_0453 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0453
  IO.println s!"case_0453 {passed}"
  unless passed do throw (IO.userError "case_0453 failed") : IO Unit)
def case_0454 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0454
  IO.println s!"case_0454 {passed}"
  unless passed do throw (IO.userError "case_0454 failed") : IO Unit)
def case_0455 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0455
  IO.println s!"case_0455 {passed}"
  unless passed do throw (IO.userError "case_0455 failed") : IO Unit)
def case_0456 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0456
  IO.println s!"case_0456 {passed}"
  unless passed do throw (IO.userError "case_0456 failed") : IO Unit)
def case_0457 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0457
  IO.println s!"case_0457 {passed}"
  unless passed do throw (IO.userError "case_0457 failed") : IO Unit)
def case_0458 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0458
  IO.println s!"case_0458 {passed}"
  unless passed do throw (IO.userError "case_0458 failed") : IO Unit)
def case_0459 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0459
  IO.println s!"case_0459 {passed}"
  unless passed do throw (IO.userError "case_0459 failed") : IO Unit)
def case_0460 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0460
  IO.println s!"case_0460 {passed}"
  unless passed do throw (IO.userError "case_0460 failed") : IO Unit)
def case_0461 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0461
  IO.println s!"case_0461 {passed}"
  unless passed do throw (IO.userError "case_0461 failed") : IO Unit)
def case_0462 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0462
  IO.println s!"case_0462 {passed}"
  unless passed do throw (IO.userError "case_0462 failed") : IO Unit)
def case_0463 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0463
  IO.println s!"case_0463 {passed}"
  unless passed do throw (IO.userError "case_0463 failed") : IO Unit)
def case_0464 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0464
  IO.println s!"case_0464 {passed}"
  unless passed do throw (IO.userError "case_0464 failed") : IO Unit)
def case_0465 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0465
  IO.println s!"case_0465 {passed}"
  unless passed do throw (IO.userError "case_0465 failed") : IO Unit)
def case_0466 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0466
  IO.println s!"case_0466 {passed}"
  unless passed do throw (IO.userError "case_0466 failed") : IO Unit)
def case_0467 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0467
  IO.println s!"case_0467 {passed}"
  unless passed do throw (IO.userError "case_0467 failed") : IO Unit)
def case_0468 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0468
  IO.println s!"case_0468 {passed}"
  unless passed do throw (IO.userError "case_0468 failed") : IO Unit)
def case_0469 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0469
  IO.println s!"case_0469 {passed}"
  unless passed do throw (IO.userError "case_0469 failed") : IO Unit)
def case_0470 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0470
  IO.println s!"case_0470 {passed}"
  unless passed do throw (IO.userError "case_0470 failed") : IO Unit)
def case_0471 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0471
  IO.println s!"case_0471 {passed}"
  unless passed do throw (IO.userError "case_0471 failed") : IO Unit)
def case_0472 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0472
  IO.println s!"case_0472 {passed}"
  unless passed do throw (IO.userError "case_0472 failed") : IO Unit)
def case_0473 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0473
  IO.println s!"case_0473 {passed}"
  unless passed do throw (IO.userError "case_0473 failed") : IO Unit)
def case_0474 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0474
  IO.println s!"case_0474 {passed}"
  unless passed do throw (IO.userError "case_0474 failed") : IO Unit)
def case_0475 : Bool := decide ((match Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0] with | .error _ => true | _ => false) = true)
#eval (do
  let passed : Bool := case_0475
  IO.println s!"case_0475 {passed}"
  unless passed do throw (IO.userError "case_0475 failed") : IO Unit)
def case_0476 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,120] = .error (.raw .trailingBytes))
#eval (do
  let passed : Bool := case_0476
  IO.println s!"case_0476 {passed}"
  unless passed do throw (IO.userError "case_0476 failed") : IO Unit)
def case_0477 : Bool := decide (Reject.Transport.code .malformed = 0)
#eval (do
  let passed : Bool := case_0477
  IO.println s!"case_0477 {passed}"
  unless passed do throw (IO.userError "case_0477 failed") : IO Unit)
def case_0478 : Bool := decide (Reject.Transport.code .epoch = 1)
#eval (do
  let passed : Bool := case_0478
  IO.println s!"case_0478 {passed}"
  unless passed do throw (IO.userError "case_0478 failed") : IO Unit)
def case_0479 : Bool := decide (Reject.Transport.code .sequence = 2)
#eval (do
  let passed : Bool := case_0479
  IO.println s!"case_0479 {passed}"
  unless passed do throw (IO.userError "case_0479 failed") : IO Unit)
def case_0480 : Bool := decide (Reject.Transport.code .deadTarget = 3)
#eval (do
  let passed : Bool := case_0480
  IO.println s!"case_0480 {passed}"
  unless passed do throw (IO.userError "case_0480 failed") : IO Unit)
def case_0481 : Bool := decide (Reject.Transport.code .disabled = 4)
#eval (do
  let passed : Bool := case_0481
  IO.println s!"case_0481 {passed}"
  unless passed do throw (IO.userError "case_0481 failed") : IO Unit)
def case_0482 : Bool := decide (Reject.Transport.code .wrongKind = 5)
#eval (do
  let passed : Bool := case_0482
  IO.println s!"case_0482 {passed}"
  unless passed do throw (IO.userError "case_0482 failed") : IO Unit)
def case_0483 : Bool := decide (Reject.Transport.code .oldValueGeneration = 6)
#eval (do
  let passed : Bool := case_0483
  IO.println s!"case_0483 {passed}"
  unless passed do throw (IO.userError "case_0483 failed") : IO Unit)
def case_0484 : Bool := decide (Reject.Transport.code .compositionSequence = 7)
#eval (do
  let passed : Bool := case_0484
  IO.println s!"case_0484 {passed}"
  unless passed do throw (IO.userError "case_0484 failed") : IO Unit)
def case_0485 : Bool := decide (Reject.Transport.code .busy = 8)
#eval (do
  let passed : Bool := case_0485
  IO.println s!"case_0485 {passed}"
  unless passed do throw (IO.userError "case_0485 failed") : IO Unit)
def case_0486 : Bool := decide (Reject.Transport.code .desync = 9)
#eval (do
  let passed : Bool := case_0486
  IO.println s!"case_0486 {passed}"
  unless passed do throw (IO.userError "case_0486 failed") : IO Unit)
def case_0487 : Bool := decide (Reject.Transport.code .wrongPhase = 10)
#eval (do
  let passed : Bool := case_0487
  IO.println s!"case_0487 {passed}"
  unless passed do throw (IO.userError "case_0487 failed") : IO Unit)
def case_0488 : Bool := decide (Reject.Transport.code .wrongAckPhase = 11)
#eval (do
  let passed : Bool := case_0488
  IO.println s!"case_0488 {passed}"
  unless passed do throw (IO.userError "case_0488 failed") : IO Unit)
def case_0489 : Bool := decide (Reject.Transport.code .wrongAckGeneration = 12)
#eval (do
  let passed : Bool := case_0489
  IO.println s!"case_0489 {passed}"
  unless passed do throw (IO.userError "case_0489 failed") : IO Unit)
def case_0490 : Bool := decide (Reject.Transport.code .wrongAckCommit = 13)
#eval (do
  let passed : Bool := case_0490
  IO.println s!"case_0490 {passed}"
  unless passed do throw (IO.userError "case_0490 failed") : IO Unit)
def case_0491 : Bool := decide (Reject.Transport.code .wrongRecoveryGeneration = 14)
#eval (do
  let passed : Bool := case_0491
  IO.println s!"case_0491 {passed}"
  unless passed do throw (IO.userError "case_0491 failed") : IO Unit)
def case_0492 : Bool := decide (Reject.Transport.code .retired = 15)
#eval (do
  let passed : Bool := case_0492
  IO.println s!"case_0492 {passed}"
  unless passed do throw (IO.userError "case_0492 failed") : IO Unit)
def case_0493 : Bool := decide (Reject.Refusal.code .busy = 0)
#eval (do
  let passed : Bool := case_0493
  IO.println s!"case_0493 {passed}"
  unless passed do throw (IO.userError "case_0493 failed") : IO Unit)
def case_0494 : Bool := decide (Reject.Refusal.code .halted = 1)
#eval (do
  let passed : Bool := case_0494
  IO.println s!"case_0494 {passed}"
  unless passed do throw (IO.userError "case_0494 failed") : IO Unit)
def case_0495 : Bool := decide (Reject.Refusal.code .deferred = 2)
#eval (do
  let passed : Bool := case_0495
  IO.println s!"case_0495 {passed}"
  unless passed do throw (IO.userError "case_0495 failed") : IO Unit)
def case_0496 : Bool := decide (Reject.Refusal.code .routeWrongCode = 3)
#eval (do
  let passed : Bool := case_0496
  IO.println s!"case_0496 {passed}"
  unless passed do throw (IO.userError "case_0496 failed") : IO Unit)
def case_0497 : Bool := decide (Reject.Refusal.code .routeUnknownCode = 4)
#eval (do
  let passed : Bool := case_0497
  IO.println s!"case_0497 {passed}"
  unless passed do throw (IO.userError "case_0497 failed") : IO Unit)
def case_0498 : Bool := decide (Reject.Refusal.code .routeNoncanonical = 5)
#eval (do
  let passed : Bool := case_0498
  IO.println s!"case_0498 {passed}"
  unless passed do throw (IO.userError "case_0498 failed") : IO Unit)
def case_0499 : Bool := decide (Reject.Refusal.code .routeStale = 6)
#eval (do
  let passed : Bool := case_0499
  IO.println s!"case_0499 {passed}"
  unless passed do throw (IO.userError "case_0499 failed") : IO Unit)
def case_0500 : Bool := decide (Reject.Refusal.code .activationMissingCode = 7)
#eval (do
  let passed : Bool := case_0500
  IO.println s!"case_0500 {passed}"
  unless passed do throw (IO.userError "case_0500 failed") : IO Unit)
def case_0501 : Bool := decide (Reject.Refusal.code .activationParameterCode = 8)
#eval (do
  let passed : Bool := case_0501
  IO.println s!"case_0501 {passed}"
  unless passed do throw (IO.userError "case_0501 failed") : IO Unit)
def case_0502 : Bool := decide (Reject.Refusal.code .activationParameterIllTyped = 9)
#eval (do
  let passed : Bool := case_0502
  IO.println s!"case_0502 {passed}"
  unless passed do throw (IO.userError "case_0502 failed") : IO Unit)
def case_0503 : Bool := decide (Reject.Refusal.fromCode 256 = none)
#eval (do
  let passed : Bool := case_0503
  IO.println s!"case_0503 {passed}"
  unless passed do throw (IO.userError "case_0503 failed") : IO Unit)
def case_0504 : Bool := decide (Reject.Refusal.fromCode 257 = none)
#eval (do
  let passed : Bool := case_0504
  IO.println s!"case_0504 {passed}"
  unless passed do throw (IO.userError "case_0504 failed") : IO Unit)
def case_0505 : Bool := decide (Reject.Refusal.code .legacyEmptyDrain = 258)
#eval (do
  let passed : Bool := case_0505
  IO.println s!"case_0505 {passed}"
  unless passed do throw (IO.userError "case_0505 failed") : IO Unit)
def case_0506 : Bool := decide (Reject.Refusal.code .legacyUnready = 259)
#eval (do
  let passed : Bool := case_0506
  IO.println s!"case_0506 {passed}"
  unless passed do throw (IO.userError "case_0506 failed") : IO Unit)
def case_0507 : Bool := decide (Reject.CodecError.code .truncated = 0)
#eval (do
  let passed : Bool := case_0507
  IO.println s!"case_0507 {passed}"
  unless passed do throw (IO.userError "case_0507 failed") : IO Unit)
def case_0508 : Bool := decide (Reject.CodecError.code .badMagic = 1)
#eval (do
  let passed : Bool := case_0508
  IO.println s!"case_0508 {passed}"
  unless passed do throw (IO.userError "case_0508 failed") : IO Unit)
def case_0509 : Bool := decide (Reject.CodecError.code .badVersion = 2)
#eval (do
  let passed : Bool := case_0509
  IO.println s!"case_0509 {passed}"
  unless passed do throw (IO.userError "case_0509 failed") : IO Unit)
def case_0510 : Bool := decide (Reject.CodecError.code .badTag = 3)
#eval (do
  let passed : Bool := case_0510
  IO.println s!"case_0510 {passed}"
  unless passed do throw (IO.userError "case_0510 failed") : IO Unit)
def case_0511 : Bool := decide (Reject.CodecError.code .nonCanonicalNat = 4)
#eval (do
  let passed : Bool := case_0511
  IO.println s!"case_0511 {passed}"
  unless passed do throw (IO.userError "case_0511 failed") : IO Unit)
def case_0512 : Bool := decide (Reject.CodecError.code .malformedUTF8 = 5)
#eval (do
  let passed : Bool := case_0512
  IO.println s!"case_0512 {passed}"
  unless passed do throw (IO.userError "case_0512 failed") : IO Unit)
def case_0513 : Bool := decide (Reject.CodecError.code .trailingBytes = 6)
#eval (do
  let passed : Bool := case_0513
  IO.println s!"case_0513 {passed}"
  unless passed do throw (IO.userError "case_0513 failed") : IO Unit)
def case_0514 : Bool := decide (Reject.CodecError.code .tooLarge = 7)
#eval (do
  let passed : Bool := case_0514
  IO.println s!"case_0514 {passed}"
  unless passed do throw (IO.userError "case_0514 failed") : IO Unit)
def case_0515 : Bool := decide (Reject.CodecError.code .tooDeep = 8)
#eval (do
  let passed : Bool := case_0515
  IO.println s!"case_0515 {passed}"
  unless passed do throw (IO.userError "case_0515 failed") : IO Unit)
def case_0516 : Bool := decide (Reject.CodecError.code .natTooWide = 9)
#eval (do
  let passed : Bool := case_0516
  IO.println s!"case_0516 {passed}"
  unless passed do throw (IO.userError "case_0516 failed") : IO Unit)
def case_0517 : Bool := decide (Reject.Resource.code .allocationExhausted = 0)
#eval (do
  let passed : Bool := case_0517
  IO.println s!"case_0517 {passed}"
  unless passed do throw (IO.userError "case_0517 failed") : IO Unit)
def case_0518 : Bool := decide (Reject.Resource.code .wireValueOutOfRange = 1)
#eval (do
  let passed : Bool := case_0518
  IO.println s!"case_0518 {passed}"
  unless passed do throw (IO.userError "case_0518 failed") : IO Unit)
def case_0519 : Bool := decide (Reject.Resource.code .identifierExhausted = 2)
#eval (do
  let passed : Bool := case_0519
  IO.println s!"case_0519 {passed}"
  unless passed do throw (IO.userError "case_0519 failed") : IO Unit)
def case_0520 : Bool := decide (Reject.RequestDecode.code .rawTooLarge = 0)
#eval (do
  let passed : Bool := case_0520
  IO.println s!"case_0520 {passed}"
  unless passed do throw (IO.userError "case_0520 failed") : IO Unit)
def case_0521 : Bool := decide (Reject.RequestDecode.code .rawTruncated = 1)
#eval (do
  let passed : Bool := case_0521
  IO.println s!"case_0521 {passed}"
  unless passed do throw (IO.userError "case_0521 failed") : IO Unit)
def case_0522 : Bool := decide (Reject.RequestDecode.code .rawBadMagic = 2)
#eval (do
  let passed : Bool := case_0522
  IO.println s!"case_0522 {passed}"
  unless passed do throw (IO.userError "case_0522 failed") : IO Unit)
def case_0523 : Bool := decide (Reject.RequestDecode.code .rawBadVersion = 3)
#eval (do
  let passed : Bool := case_0523
  IO.println s!"case_0523 {passed}"
  unless passed do throw (IO.userError "case_0523 failed") : IO Unit)
def case_0524 : Bool := decide (Reject.RequestDecode.code .rawMalformedUTF8 = 4)
#eval (do
  let passed : Bool := case_0524
  IO.println s!"case_0524 {passed}"
  unless passed do throw (IO.userError "case_0524 failed") : IO Unit)
def case_0525 : Bool := decide (Reject.RequestDecode.code .rawTrailingBytes = 5)
#eval (do
  let passed : Bool := case_0525
  IO.println s!"case_0525 {passed}"
  unless passed do throw (IO.userError "case_0525 failed") : IO Unit)
def case_0526 : Bool := decide (Reject.RequestDecode.code .rawImpossibleCount = 6)
#eval (do
  let passed : Bool := case_0526
  IO.println s!"case_0526 {passed}"
  unless passed do throw (IO.userError "case_0526 failed") : IO Unit)
def case_0527 : Bool := decide (Reject.RequestDecode.code .invalidSchema = 7)
#eval (do
  let passed : Bool := case_0527
  IO.println s!"case_0527 {passed}"
  unless passed do throw (IO.userError "case_0527 failed") : IO Unit)
def case_0528 : Bool := decide (Reject.RequestDecode.code .invalidRecord = 8)
#eval (do
  let passed : Bool := case_0528
  IO.println s!"case_0528 {passed}"
  unless passed do throw (IO.userError "case_0528 failed") : IO Unit)
def case_0529 : Bool := decide (Reject.RequestDecode.code .invalidKind = 9)
#eval (do
  let passed : Bool := case_0529
  IO.println s!"case_0529 {passed}"
  unless passed do throw (IO.userError "case_0529 failed") : IO Unit)
def case_0530 : Bool := decide (Reject.RequestDecode.code .invalidOrigin = 10)
#eval (do
  let passed : Bool := case_0530
  IO.println s!"case_0530 {passed}"
  unless passed do throw (IO.userError "case_0530 failed") : IO Unit)
def case_0531 : Bool := decide (Reject.RequestDecode.code .reservedWord = 11)
#eval (do
  let passed : Bool := case_0531
  IO.println s!"case_0531 {passed}"
  unless passed do throw (IO.userError "case_0531 failed") : IO Unit)
def case_0532 : Bool := decide (Reject.RequestDecode.code .packWrongCount = 12)
#eval (do
  let passed : Bool := case_0532
  IO.println s!"case_0532 {passed}"
  unless passed do throw (IO.userError "case_0532 failed") : IO Unit)
def case_0533 : Bool := decide (Reject.RequestDecode.code .packNonzeroPadding = 13)
#eval (do
  let passed : Bool := case_0533
  IO.println s!"case_0533 {passed}"
  unless passed do throw (IO.userError "case_0533 failed") : IO Unit)
def case_0534 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0534
  IO.println s!"case_0534 {passed}"
  unless passed do throw (IO.userError "case_0534 failed") : IO Unit)
def case_0535 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,7,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,7,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0535
  IO.println s!"case_0535 {passed}"
  unless passed do throw (IO.userError "case_0535 failed") : IO Unit)
def case_0536 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,1,0,0,0,2,0,0,0,7,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,7,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0536
  IO.println s!"case_0536 {passed}"
  unless passed do throw (IO.userError "case_0536 failed") : IO Unit)
def case_0537 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,1,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0537
  IO.println s!"case_0537 {passed}"
  unless passed do throw (IO.userError "case_0537 failed") : IO Unit)
def case_0538 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,0,0,0,0] = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0538
  IO.println s!"case_0538 {passed}"
  unless passed do throw (IO.userError "case_0538 failed") : IO Unit)
def case_0539 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,2,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0539
  IO.println s!"case_0539 {passed}"
  unless passed do throw (IO.userError "case_0539 failed") : IO Unit)
def case_0540 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,1,0,0,0,2,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0] = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0540
  IO.println s!"case_0540 {passed}"
  unless passed do throw (IO.userError "case_0540 failed") : IO Unit)
def case_0541 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,1,0,0,0,0,0,0,0] = .error .invalidSchema)
#eval (do
  let passed : Bool := case_0541
  IO.println s!"case_0541 {passed}"
  unless passed do throw (IO.userError "case_0541 failed") : IO Unit)
def case_0542 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0542
  IO.println s!"case_0542 {passed}"
  unless passed do throw (IO.userError "case_0542 failed") : IO Unit)
def case_0543 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,2,0,0,0,1,0,0,0,120,1,0,0,0,121,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0543
  IO.println s!"case_0543 {passed}"
  unless passed do throw (IO.userError "case_0543 failed") : IO Unit)
def case_0544 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,7,36,0,0,5,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,120,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0544
  IO.println s!"case_0544 {passed}"
  unless passed do throw (IO.userError "case_0544 failed") : IO Unit)
def case_0545 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,4,36,0,0,7,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,9,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,120,0,0,0,0]).map (·.fields) = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0545
  IO.println s!"case_0545 {passed}"
  unless passed do throw (IO.userError "case_0545 failed") : IO Unit)
def case_0546 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,120,0,0,0,0] = .error .invalidRecord)
#eval (do
  let passed : Bool := case_0546
  IO.println s!"case_0546 {passed}"
  unless passed do throw (IO.userError "case_0546 failed") : IO Unit)
def case_0547 : Bool := decide ((Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,1,0,0,0,7,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,255,0,0,0,0]).map (·.fields) = .error (.raw .malformedUTF8))
#eval (do
  let passed : Bool := case_0547
  IO.println s!"case_0547 {passed}"
  unless passed do throw (IO.userError "case_0547 failed") : IO Unit)
def case_0548 : Bool := decide (Reject.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,37,0,0,6,0,0,0,9,0,0,0,0,0,0,0,17,0,0,0,29,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,255,0,0,0,0] = .error (.raw .malformedUTF8))
#eval (do
  let passed : Bool := case_0548
  IO.println s!"case_0548 {passed}"
  unless passed do throw (IO.userError "case_0548 failed") : IO Unit)
-- The preserved raw click/text serialization above is not public admission.
#guard (match Request2.decode [76,80,82,84,2,0,0,0,3,0,0,0,1,0,0,0,0,36,0,0,10,0,0,0,1,0,0,0,2,0,0,0,3,0,0,0,4,0,0,0,0,0,0,0,5,0,0,0,6,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,1,0,0,0,1,0,0,0,120,0,0,0,0] with | .error .invalidRecord => true | _ => false)
#guard (match Request2.check (⟨⟨1,2,3⟩,4,.capture 6 5 .click 0 "x" .captured⟩ : Request2.Structural.Request) with | .error .invalidRecord => true | _ => false)
end Wire2Witnesses
