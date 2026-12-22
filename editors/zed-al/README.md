# `zed-al` — First-Class `al` Language Extension for Zed

Native Zed extension for the pure-`al` programming language:

- **Tree-sitter Grammar (`grammars/tree-sitter-al`):** Full syntax highlighting for `draft`/`safe`/`proven`/`sealed` modules, structs, linear structs, enums, protocols, actors, `spec { requires/ensures/effects/invariant }`, typed `*T` pointers, `"\(expr)"` string interpolation, raw `#"..."#` / `##"..."##` & multiline `"""..."""` strings, char literals, `@Macro` / `#comptime`, and `suite`/`test` blocks.
- **Native Pure-`al` Language Server (`al lsp`):** Live syntax/parse errors + `al lint` diagnostics, `documentSymbol` outline, `///` doc-aware hover, Cmd+Click `definition`, and `AlFormatter` format-on-save (`textDocument/formatting`).
- **Zed Outline, Runnables & Tasks:** One-click run/test gutters on `fun main`, `suite "..."`, and `test "..."`, plus `al test`, `al run`, `al verify`, and `al lint` tasks.

## Build & Install Locally

```sh
bash editors/zed-al/install.sh
```

Or open Zed → **Extensions** (`⌘⇧X`) → **Install Dev Extension** → select `editors/zed-al`.

## Configuration (`~/.config/zed/settings.json`)

The extension automatically resolves `<workspace>/build/al` (when inside the `al` repo), `al` on `PATH`, or `~/.local/bin/al`. To override the binary path:

```json
{
  "lsp": {
    "al-lsp": {
      "binary": {
        "path": "/Users/gc/.local/bin/al",
        "arguments": ["lsp"]
      }
    }
  }
}
```
