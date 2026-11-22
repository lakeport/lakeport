import LakeportCli.Mcp.Protocol
import LakeportCli.Mcp.Registry
import LakeportCli.Mcp.Inspect
import LakeportCli.Mcp.Docs
import LakeportCli.Mcp.DevEndpoint
import LakeportCli.Mcp.Gateway

/-!
# `LakeportCli.Mcp` — Unified Re-export for Lakeport Two-Tier MCP Support

- **Tier 1 (`LakeportCli.Mcp.DevEndpoint`)**: Built-in Streamable HTTP `/_lakeport/mcp` endpoint in `lakeport dev`.
- **Tier 2 (`LakeportCli.Mcp.Gateway`)**: Thin stdio MCP connector & offline gateway (`lakeport mcp`).
-/
namespace LakeportCli.Mcp

export DevEndpoint (DevMcpState)
export Gateway (GatewayConfig runStdioGateway)

end LakeportCli.Mcp
