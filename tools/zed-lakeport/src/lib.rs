use std::path::Path;
use zed_extension_api::{
    self as zed,
    serde_json::{self, Value},
    settings::LspSettings,
    Command, LanguageServerId, Result, Worktree,
};

struct LakeportExtension;

impl LakeportExtension {
    fn resolve_server_binary(
        &self,
        language_server_id: &LanguageServerId,
        worktree: &Worktree,
    ) -> Result<(String, Vec<String>)> {
        // 1. Respect explicit Zed settings:
        //    "lsp": { "lakeport-lsp": { "binary": { "path": "...", "arguments": [...] } } }
        if let Ok(settings) = LspSettings::for_worktree(language_server_id.as_ref(), worktree) {
            if let Some(binary) = settings.binary {
                if let Some(path) = binary.path {
                    return Ok((path, binary.arguments.unwrap_or_default()));
                }
            }
        }

        // 2. Check `lakeport-lsp` on PATH
        if let Some(path) = worktree.which("lakeport-lsp") {
            return Ok((path, Vec::new()));
        }

        // 3. Monorepo / local workspace fallback (`tools/lakeport-lsp/dist/lakeport-lsp.cjs` via node)
        let root = worktree.root_path();
        let bundled_cjs = Path::new(&root)
            .join("tools")
            .join("lakeport-lsp")
            .join("dist")
            .join("lakeport-lsp.cjs");
        if bundled_cjs.is_file() {
            if let Some(node) = worktree.which("node") {
                return Ok((node, vec![bundled_cjs.to_string_lossy().into_owned()]));
            }
        }

        let local_bin = Path::new(&root)
            .join("tools")
            .join("lakeport-lsp")
            .join("bin")
            .join("lakeport-lsp");
        if local_bin.is_file() {
            return Ok((local_bin.to_string_lossy().into_owned(), Vec::new()));
        }

        Err(
            "Could not find `lakeport-lsp` on PATH or in `tools/lakeport-lsp/`. \
             Build `tools/lakeport-lsp` (`npm run build`) or configure `lsp.lakeport-lsp.binary.path` in Zed settings."
                .to_string(),
        )
    }
}

impl zed::Extension for LakeportExtension {
    fn new() -> Self {
        Self
    }

    fn language_server_command(
        &mut self,
        language_server_id: &LanguageServerId,
        worktree: &Worktree,
    ) -> Result<Command> {
        let (command, args) = self.resolve_server_binary(language_server_id, worktree)?;
        Ok(Command {
            command,
            args,
            env: worktree.shell_env(),
        })
    }

    fn language_server_initialization_options(
        &mut self,
        language_server_id: &LanguageServerId,
        worktree: &Worktree,
    ) -> Result<Option<Value>> {
        let settings = LspSettings::for_worktree(language_server_id.as_ref(), worktree)
            .ok()
            .and_then(|s| s.initialization_options);

        Ok(Some(settings.unwrap_or_else(|| {
            serde_json::json!({
                "leanServerMode": "auto",
                "enableTailwind": true
            })
        })))
    }

    fn language_server_workspace_configuration(
        &mut self,
        language_server_id: &LanguageServerId,
        worktree: &Worktree,
    ) -> Result<Option<Value>> {
        let settings = LspSettings::for_worktree(language_server_id.as_ref(), worktree)
            .ok()
            .and_then(|s| s.settings);

        Ok(settings.or_else(|| {
            Some(serde_json::json!({
                "lakeport": {
                    "lsp": { "leanServerMode": "auto" },
                    "tailwind": { "enable": true }
                }
            }))
        }))
    }
}

zed::register_extension!(LakeportExtension);
