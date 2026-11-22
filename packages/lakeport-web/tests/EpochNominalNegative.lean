import LakeportWeb.Wire.Epochs

namespace Lakeport.Web.Wire.Request.Test

def appTicket : AppTicketEpoch Nat := ⟨1, 2, 3⟩
def invalidHostEpoch : HostEpoch Nat := appTicket

end Lakeport.Web.Wire.Request.Test
