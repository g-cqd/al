use zed_extension_api::{self as zed, Command, LanguageServerId, Result, Worktree};

struct AlExtension;

impl AlExtension {
    fn resolve_al_binary(&self, language_server_id: &LanguageServerId, worktree: &Worktree) -> Result<String> {
        if let Some(settings) = zed::settings::LspSettings::for_worktree(language_server_id.as_ref(), worktree).ok() {
            if let Some(binary) = settings.binary {
                if let Some(path) = binary.path {
                    return Ok(path);
                }
            }
        }
        // Prefer workspace-local self-hosted `build/al`, then PATH (`~/.local/bin/al`).
        let root = worktree.root_path();
        let workspace_bin = format!("{root}/build/al");
        if worktree.read_text_file("seed/al_seed.sha256").is_ok() {
            return Ok(workspace_bin);
        }
        if let Some(path) = worktree.which("al") {
            return Ok(path);
        }
        for env_pair in worktree.shell_env() {
            if env_pair.0 == "HOME" {
                return Ok(format!("{}/.local/bin/al", env_pair.1));
            }
        }
        Err("al binary not found in PATH or ~/.local/bin/al. Run `bash seed/bootstrap.sh build/al && cp build/al ~/.local/bin/al`.".into())
    }
}

impl zed::Extension for AlExtension {
    fn new() -> Self {
        Self
    }

    fn language_server_command(
        &mut self,
        language_server_id: &LanguageServerId,
        worktree: &Worktree,
    ) -> Result<Command> {
        let bin = self.resolve_al_binary(language_server_id, worktree)?;
        Ok(Command {
            command: bin,
            args: vec!["lsp".to_string()],
            env: worktree.shell_env(),
        })
    }
}

zed::register_extension!(AlExtension);
