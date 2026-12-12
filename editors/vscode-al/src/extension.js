"use strict";

const vscode = require("vscode");
const { execFile } = require("child_process");
const path = require("path");
const fs = require("fs");
const { AlLspClient } = require("./lspClient");

let lspClient = null;

/**
 * Resolves the `al` compiler invocation from configuration or local Swift build.
 */
function resolveAlCommand() {
  const cfg = vscode.workspace.getConfiguration("al");
  const configured = cfg.get("executablePath", "al");
  if (configured && configured !== "al") {
    return { bin: configured, prefixArgs: [] };
  }
  const home = process.env.HOME || "";
  const localBin = path.join(home, ".local", "bin", "al");
  if (home && fs.existsSync(localBin)) {
    return { bin: localBin, prefixArgs: [] };
  }
  const folders = vscode.workspace.workspaceFolders || [];
  for (const folder of folders) {
    const debugBin = path.join(folder.uri.fsPath, ".build", "debug", "al");
    if (fs.existsSync(debugBin)) {
      return { bin: debugBin, prefixArgs: [] };
    }
    const pkgSwift = path.join(folder.uri.fsPath, "Package.swift");
    if (fs.existsSync(pkgSwift) && fs.readFileSync(pkgSwift, "utf8").includes('name: "al"')) {
      return { bin: "swift", prefixArgs: ["run", "--package-path", folder.uri.fsPath, "al"] };
    }
  }
  return { bin: "al", prefixArgs: [] };
}

/**
 * Runs an `al` CLI invocation, streams output to the `al` OutputChannel, and updates diagnostics.
 */
function runAl(args, cwd, output, diagnostics, targetUri, showOutput = true) {
  const { bin, prefixArgs } = resolveAlCommand();
  const fullArgs = [...prefixArgs, ...args];
  if (showOutput) {
    output.clear();
    output.show(true);
    output.appendLine(`$ ${bin} ${fullArgs.join(" ")}`);
  }

  return new Promise((resolve) => {
    execFile(bin, fullArgs, { cwd, maxBuffer: 4 * 1024 * 1024 }, (err, stdout, stderr) => {
      if (stdout && showOutput) output.append(stdout);
      if (stderr && showOutput) output.append(stderr);

      if (targetUri) {
        const diags = parseDiagnostics(stderr || "");
        diagnostics.set(targetUri, diags);
      }

      if (err) {
        if (showOutput) output.appendLine(`\n[al exited with code ${err.code ?? 1}]`);
        resolve(false);
      } else {
        resolve(true);
      }
    });
  });
}

function parseDiagnostics(stderr) {
  const diags = [];
  for (const rawLine of stderr.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line) continue;
    const match = /^(check error|verify failed|verify error|al error)\s*(\[[^\]]+\])?:\s*(.+)$/.exec(line);
    if (match) {
      const range = new vscode.Range(0, 0, 0, 1);
      diags.push(new vscode.Diagnostic(range, `${match[1]}${match[2] || ""}: ${match[3]}`, vscode.DiagnosticSeverity.Error));
    }
  }
  return diags;
}

function activeAlDocument() {
  const editor = vscode.window.activeTextEditor;
  if (!editor || editor.document.languageId !== "al") {
    vscode.window.showWarningMessage("Open an .al file first.");
    return null;
  }
  return editor.document;
}

function findPackageDir(startFile) {
  let dir = path.dirname(startFile);
  for (let i = 0; i < 6; i++) {
    if (fs.existsSync(path.join(dir, "al.toml"))) return dir;
    const parent = path.dirname(dir);
    if (parent === dir) break;
    dir = parent;
  }
  return path.dirname(startFile);
}

class AlTaskProvider {
  provideTasks() {
    const editor = vscode.window.activeTextEditor;
    const file = editor ? editor.document.uri.fsPath : "${file}";
    const specs = [
      { label: "al: verify current file", command: "verify", args: ["verify", file] },
      { label: "al: run current file (ARM64+NEON)", command: "run", args: ["run", file] },
      { label: "al: build ARM64+NEON", command: "build", target: "arm64", args: ["build", file, "--target", "arm64"] },
      { label: "al: build x86-64+AVX2", command: "build", target: "x86_64", args: ["build", file, "--target", "x86_64"] },
      { label: "al: build LLVM IR", command: "build", target: "llvm", args: ["build", file, "--target", "llvm"] },
      { label: "al: build WebAssembly", command: "build", target: "wasm", args: ["build", file, "--target", "wasm", "-o", "out.wasm"] }
    ];
    const { bin, prefixArgs } = resolveAlCommand();
    return specs.map((s) => {
      const def = { type: "al", command: s.command, target: s.target, file };
      const exec = new vscode.ProcessExecution(bin, [...prefixArgs, ...s.args]);
      return new vscode.Task(def, vscode.TaskScope.Workspace, s.label, "al", exec, ["$al"]);
    });
  }

  resolveTask(task) {
    const def = task.definition;
    if (!def || def.type !== "al" || !def.command) return undefined;
    const { bin, prefixArgs } = resolveAlCommand();
    const args = [...prefixArgs, def.command];
    if (def.file) args.push(def.file);
    if (def.target) args.push("--target", def.target);
    return new vscode.Task(def, task.scope || vscode.TaskScope.Workspace, task.name, "al", new vscode.ProcessExecution(bin, args), ["$al"]);
  }
}

function activate(context) {
  const output = vscode.window.createOutputChannel("al");
  const diagnostics = vscode.languages.createDiagnosticCollection("al");
  const statusBar = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Left, 100);
  statusBar.command = "al.verifyFile";
  statusBar.text = "$(shield) al";
  statusBar.tooltip = "Verify current .al file with FormalSAT";

  const updateStatusVisibility = () => {
    const ed = vscode.window.activeTextEditor;
    if (ed && ed.document.languageId === "al") statusBar.show();
    else statusBar.hide();
  };
  updateStatusVisibility();

  const registerFileCmd = (cmdId, buildArgs) =>
    vscode.commands.registerCommand(cmdId, async () => {
      const doc = activeAlDocument();
      if (!doc) return;
      await doc.save();
      const filePath = doc.uri.fsPath;
      const ok = await runAl(buildArgs(filePath), path.dirname(filePath), output, diagnostics, doc.uri, true);
      statusBar.text = ok ? "$(pass) al proven" : "$(error) al failed";
    });

  const { bin, prefixArgs } = resolveAlCommand();
  lspClient = new AlLspClient(bin, prefixArgs, diagnostics, output, statusBar);
  lspClient.start();

  const alSelector = { language: "al", scheme: "file" };
  const hoverProvider = vscode.languages.registerHoverProvider(alSelector, {
    async provideHover(doc, pos) {
      if (!lspClient) return null;
      const res = await lspClient.request("textDocument/hover", {
        textDocument: { uri: doc.uri.toString() },
        position: { line: pos.line, character: pos.character }
      });
      if (!res || !res.contents || !res.contents.value) return null;
      return new vscode.Hover(new vscode.MarkdownString(res.contents.value));
    }
  });

  const defProvider = vscode.languages.registerDefinitionProvider(alSelector, {
    async provideDefinition(doc, pos) {
      if (!lspClient) return null;
      const res = await lspClient.request("textDocument/definition", {
        textDocument: { uri: doc.uri.toString() },
        position: { line: pos.line, character: pos.character }
      });
      if (!res || !res.uri || !res.range) return null;
      return new vscode.Location(
        vscode.Uri.parse(res.uri),
        new vscode.Range(res.range.start.line, res.range.start.character, res.range.end.line, res.range.end.character)
      );
    }
  });

  const symProvider = vscode.languages.registerDocumentSymbolProvider(alSelector, {
    async provideDocumentSymbols(doc) {
      if (!lspClient) return [];
      const res = await lspClient.request("textDocument/documentSymbol", {
        textDocument: { uri: doc.uri.toString() }
      });
      if (!Array.isArray(res)) return [];
      return res.map((s) => {
        const r = new vscode.Range(s.range.start.line, s.range.start.character, s.range.end.line, s.range.end.character);
        return new vscode.DocumentSymbol(s.name, s.detail || "", vscode.SymbolKind.Function, r, r);
      });
    }
  });

  context.subscriptions.push(
    output,
    diagnostics,
    statusBar,
    hoverProvider,
    defProvider,
    symProvider,
    vscode.workspace.onDidOpenTextDocument((doc) => {
      if (doc.languageId === "al" && lspClient) lspClient.didOpen(doc);
    }),
    vscode.workspace.onDidChangeTextDocument((ev) => {
      if (ev.document.languageId === "al" && lspClient) lspClient.didChange(ev.document);
    }),
    vscode.workspace.onDidCloseTextDocument((doc) => {
      if (doc.languageId === "al" && lspClient) lspClient.didClose(doc);
    }),
    vscode.window.onDidChangeActiveTextEditor(updateStatusVisibility),
    vscode.tasks.registerTaskProvider("al", new AlTaskProvider()),
    registerFileCmd("al.runFile", (f) => ["run", f]),
    registerFileCmd("al.testFile", (f) => ["test", f]),
    registerFileCmd("al.verifyFile", (f) => ["verify", f]),
    registerFileCmd("al.lintFile", (f) => ["lint", f]),
    registerFileCmd("al.checkFile", (f) => ["check", f]),
    registerFileCmd("al.buildArm64", (f) => ["build", f, "--target", "arm64"]),
    registerFileCmd("al.buildX64", (f) => ["build", f, "--target", "x86_64"]),
    registerFileCmd("al.buildLLVM", (f) => ["build", f, "--target", "llvm"]),
    registerFileCmd("al.buildWasm", (f) => ["build", f, "--target", "wasm", "-o", f.replace(/\.al$/, ".wasm")]),
    vscode.commands.registerCommand("al.buildPackage", async () => {
      const doc = activeAlDocument();
      if (!doc) return;
      await doc.save();
      const pkgDir = findPackageDir(doc.uri.fsPath);
      await runAl(["pkg", "build", pkgDir, "--target", "macho"], pkgDir, output, diagnostics, doc.uri, true);
    }),
    vscode.workspace.onDidSaveTextDocument(async (doc) => {
      if (doc.languageId !== "al") return;
      if (lspClient) lspClient.didSave(doc);
    })
  );
}

function deactivate() {
  if (lspClient) {
    lspClient.stop();
    lspClient = null;
  }
}

module.exports = { activate, deactivate };
