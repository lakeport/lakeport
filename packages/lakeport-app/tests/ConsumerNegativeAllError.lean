import ConsumerPositiveClaims
example : (AppSlice.send AppSlice.initial (.counter .increment)).rejected = some (.counter .cap) := by rfl
