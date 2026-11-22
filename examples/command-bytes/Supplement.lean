import CommandByteWitnesses
open Lakeport Lakeport.Signals Lakeport.Producer.CommandBytes CommandByteWitnesses
-- unknown-command-reference-fitting-envelope
#eval (fails (checkConfiguration ({moduleEpoch := 0, declarations := [], commandCode := (DataCode.list (DataCode.named 99)), limits := limits 512 32 16} : Configuration)) .unknownCommandReference)
-- unknown-field-reference-fitting-envelope
#eval (fails (checkConfiguration ({moduleEpoch := 0, declarations := [⟨0,[[(DataCode.named 99)]]⟩], commandCode := (DataCode.nat), limits := limits 512 32 16} : Configuration)) .unknownFieldReference)
