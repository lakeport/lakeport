import HarborContract.Wire
import HarborContract.V1
import HarborContract.Versions
namespace Harbor.Contract
namespace V2
abbrev Request := Wire.Frame
abbrev Response := Wire.Frame
end V2
/-- Dependent families force consumers to implement each published version. -/
def Request : Version → Type
  | .v1 => V1.Request
  | .v2 => V2.Request

def Response : Version → Type
  | .v1 => V1.Response
  | .v2 => V2.Response
end Harbor.Contract
