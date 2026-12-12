# `al` for Visual Studio Code

Full language support, formal verification on save, snippets, and 3-lane build/run tasks for the **`al`** programming language.

## Features

- **Syntax Highlighting (`syntaxes/al.tmLanguage.json`):** 22 hard keywords, `draft`/`safe`/`proven`/`sealed`, `spec`/`requires`/`ensures`/`limit`/`proves`, `#` compile-time blocks, `\.keypath`, raw `#"..."#` & multiline `#"""..."""#` strings with `\(expr)` interpolation, and nested `/* */` comments.
- **Verify on Save:** Runs `al verify` (backed by `AemiFormal` `FormalSAT`) on every save and shows proof status in the status bar + inline error diagnostics.
- **Editor Title & Command Palette Actions:**
  - `al: Run Current File (ARM64+NEON)`
  - `al: Verify Current File (FormalSAT)`
  - `al: Check Current File`
  - `al: Disassemble ARM64 + NEON` / `x86-64 + AVX2` / `Emit LLVM IR (.ll)` / `Build WebAssembly (.wasm)`
  - `al: Build Package (al.toml)`
- **Snippets (`snippets/al.code-snippets`):** `mod`, `fun`, `struct`, `enum`, `switch`, `comptime`, `target`.

## Launch / Install Locally

```sh
# 1. Build the `al` compiler binary once
cd ~/Developer/al && swift build -c release

# 2. Launch VS Code with the extension enabled on the example project
code --extensionDevelopmentPath="$HOME/Developer/al/editors/vscode-al" "$HOME/Developer/al/examples/hello-project"

# Or symlink directly into your VS Code extensions directory:
ln -sfn "$HOME/Developer/al/editors/vscode-al" "$HOME/.vscode/extensions/aemi.al-lang-0.1.0"
```
