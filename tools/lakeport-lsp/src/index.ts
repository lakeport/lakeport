import { RpcConnection } from "./jsonrpc";
import { LakeportLspServer } from "./server";

function main(): void {
  const args = process.argv.slice(2);
  if (args.includes("--version") || args.includes("-v")) {
    process.stdout.write("lakeport-lsp 0.1.0\n");
    process.exit(0);
  }
  if (args.includes("--help") || args.includes("-h")) {
    process.stdout.write(
      "lakeport-lsp — Bidirectional .lp <-> .lean Language Server Protocol bridge\n\n" +
      "Usage:\n" +
      "  lakeport-lsp [--stdio]\n" +
      "  lakeport-lsp --version\n"
    );
    process.exit(0);
  }

  const conn = new RpcConnection(process.stdin, process.stdout, {
    onError: (err) => {
      if (process.env.LAKEPORT_LSP_DEBUG === "1") {
        process.stderr.write(`[lakeport-lsp] transport error: ${err.message}\n`);
      }
    }
  });

  new LakeportLspServer(conn);
  conn.listen();
}

main();
