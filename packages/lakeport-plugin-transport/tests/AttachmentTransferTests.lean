import Domain.AttachmentTransfer
namespace Harbor.AttachmentTransfer.Tests
open Harbor.AttachmentTransfer LakeportEffects LakeportTransport
private def enabled : State := { endpoint := "http://localhost:8787", hostCapability := "http-binary.v1", serverCapability := Contract }
private def file : File := ⟨"draft-1", "small.txt", "text/plain", "aGVsbG8=", ""⟩
#guard ready enabled
#guard !(ready { enabled with serverCapability := "" })
#guard !(ready { enabled with hostCapability := "" })
#guard !(validEndpoint "file:///etc/passwd")
#guard !(validEndpoint "https://user@example.com")
#guard !(validEndpoint "http://localhost:8787/path")
private def started := step enabled (.upload file) 10
#guard started.1.pending.isSome
#guard started.2.1.length == 1
#guard started.2.2 == 11
private def cancelled := step started.1 .cancel 11
#guard cancelled.1.pending.isNone
#guard cancelled.1.unknownOutcome
private def late := step cancelled.1 (.effect (.pluginResult 10 (encodeResponse ⟨201, "http://localhost", [], encodeBase64 "draft-1".toUTF8⟩))) 12
#guard late.1.uploadedId.isEmpty
#guard late.2.1.isEmpty
private def success := step started.1 (.effect (.pluginResult 10 (encodeResponse ⟨201, "http://localhost", [], encodeBase64 "draft-1".toUTF8⟩))) 11
#guard success.1.uploadedId == "draft-1"
#guard !(success.1.unknownOutcome)
private def denied := step started.1 (.effect (.pluginError 10 .unavailable "network unavailable")) 11
#guard denied.1.pending.isNone
#guard denied.1.unknownOutcome
private def old := step { enabled with serverCapability := "" } (.upload file) 10
#guard old.2.1.isEmpty
end Harbor.AttachmentTransfer.Tests
