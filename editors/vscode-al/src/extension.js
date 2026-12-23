"use strict";

const vscode = require("vscode");
const { execFile } = require("child_process");
const path = require("path");
const fs = require("fs");
const { AlLspClient } = require("./lspClient");
const { VerificationBadgeController } = require("./verificationBadges");

let lspClient = null;

const ALLOWED_TASK_COMMANDS = new Set(["run", "verify", "check", "build", "pkg", "test"]);
const ALLOWED_TASK_TARGETS = new Set(["arm64", "x86_64", "wasm32", "wasm", "llvm", "metal-air"]);

/**
 * Resolves the pure-`al` compiler invocation from configuration, `~/.local/bin/al`,
 * or (only in trusted workspaces) `<workspace>/build/al`.
 */
function resolveAlCommand() {
  const isTrusted = vscode.workspace.isTrusted === true;
  const cfg = vscode.workspace.getConfiguration("al");
  const configured = cfg.get("executablePath", "al");
  if (isTrusted && configured && configured !== "al") {
    return { bin: configured, prefixArgs: [] };
  }
  if (isTrusted) {
    const folders = vscode.workspace.workspaceFolders || [];
    for (const folder of folders) {
      const wsRoot = path.resolve(folder.uri.fsPath);
      const localBuilt = path.resolve(wsRoot, "build", "al");
      if (fs.existsSync(localBuilt)) {
        return { bin: localBuilt, prefixArgs: [] };
      }
    }
  }
  const home = process.env.HOME || "";
  if (home) {
    const localBin = path.resolve(home, ".local", "bin", "al");
    if (fs.existsSync(localBin)) {
      return { bin: localBin, prefixArgs: [] };
    }
  }
  return { bin: "al", prefixArgs: [] };
}

/**
 * Runs an `al` CLI invocation, streams output to the `al` OutputChannel, and updates diagnostics.
 */
function runAl(args, cwd, output, diagnostics, targetUri, showOutput = true) {
  if (!vscode.workspace.isTrusted) {
    vscode.window.showWarningMessage("Trust this workspace before running al commands.");
    return Promise.resolve(false);
  }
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

function isWithinDir(rootDir, candidateDir) {
  const rel = path.relative(rootDir, candidateDir);
  return rel === "" || (!rel.startsWith("..") && !path.isAbsolute(rel));
}

function findPackageDir(startFile) {
  const resolvedStart = path.resolve(startFile);
  const folders = vscode.workspace.workspaceFolders || [];
  let boundaryRoot = null;
  for (const folder of folders) {
    const wsRoot = path.resolve(folder.uri.fsPath);
    if (isWithinDir(wsRoot, resolvedStart)) {
      boundaryRoot = wsRoot;
      break;
    }
  }
  let dir = path.dirname(resolvedStart);
  for (let i = 0; i < 6; i++) {
    if (boundaryRoot && !isWithinDir(boundaryRoot, dir)) break;
    const manifestPath = path.resolve(dir, "al.toml");
    if (path.dirname(manifestPath) === dir && fs.existsSync(manifestPath)) return dir;
    const parent = path.dirname(dir);
    if (parent === dir) break;
    dir = parent;
  }
  return path.dirname(resolvedStart);
}

class AlTaskProvider {
  provideTasks() {
    if (!vscode.workspace.isTrusted) return [];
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
    if (!vscode.workspace.isTrusted) return undefined;
    const def = task.definition;
    if (!def || def.type !== "al" || typeof def.command !== "string" || !ALLOWED_TASK_COMMANDS.has(def.command)) {
      return undefined;
    }
    const { bin, prefixArgs } = resolveAlCommand();
    const args = [...prefixArgs, def.command];
    if (typeof def.file === "string" && def.file.length > 0 && !def.file.startsWith("-")) {
      args.push(def.file);
    }
    if (typeof def.target === "string" && ALLOWED_TASK_TARGETS.has(def.target)) {
      args.push("--target", def.target);
    }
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
    const cfg = vscode.workspace.getConfiguration("al");
    const showBar = cfg.get("showStatusBar", true) && cfg.get("verificationDisplay", "badge") !== "off";
    const ed = vscode.window.activeTextEditor;
    if (showBar && ed && ed.document.languageId === "al") statusBar.show();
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

  const startTrustedLsp = () => {
    if (!vscode.workspace.isTrusted || lspClient) return;
    const { bin, prefixArgs } = resolveAlCommand();
    lspClient = new AlLspClient(bin, prefixArgs, diagnostics, output, statusBar);
    lspClient.start();
  };
  startTrustedLsp();
  if (typeof vscode.workspace.onDidGrantWorkspaceTrust === "function") {
    context.subscriptions.push(vscode.workspace.onDidGrantWorkspaceTrust(() => startTrustedLsp()));
  }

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
      const kindMap = { 23: vscode.SymbolKind.Struct, 10: vscode.SymbolKind.Enum, 11: vscode.SymbolKind.Interface, 12: vscode.SymbolKind.Function };
      return res.map((s) => {
        const r = new vscode.Range(s.range.start.line, s.range.start.character, s.range.end.line, s.range.end.character);
        return new vscode.DocumentSymbol(s.name, s.detail || "", kindMap[s.kind] ?? vscode.SymbolKind.Function, r, r);
      });
    }
  });

  const formattingProvider = vscode.languages.registerDocumentFormattingEditProvider(alSelector, {
    async provideDocumentFormattingEdits(doc, options) {
      if (!lspClient) return [];
      const res = await lspClient.request("textDocument/formatting", {
        textDocument: { uri: doc.uri.toString() },
        options: { tabSize: options.tabSize || 4, insertSpaces: options.insertSpaces !== false }
      });
      if (!Array.isArray(res)) return [];
      return res.map((ed) => {
        const r = new vscode.Range(ed.range.start.line, ed.range.start.character, ed.range.end.line, ed.range.end.character);
        return vscode.TextEdit.replace(r, ed.newText);
      });
    }
  });

  const completionProvider = vscode.languages.registerCompletionItemProvider(
    alSelector,
    {
      async provideCompletionItems(doc, pos) {
        if (!lspClient) return [];
        const res = await lspClient.request("textDocument/completion", {
          textDocument: { uri: doc.uri.toString() },
          position: { line: pos.line, character: pos.character }
        });
        if (!Array.isArray(res)) return [];
        return res.map((item) => {
          const ci = new vscode.CompletionItem(item.label, item.kind || vscode.CompletionItemKind.Text);
          ci.detail = item.detail || "";
          if (item.documentation && item.documentation.value) {
            ci.documentation = new vscode.MarkdownString(item.documentation.value);
          }
          return ci;
        });
      }
    },
    ".",
    ":"
  );

  const signatureProvider = vscode.languages.registerSignatureHelpProvider(
    alSelector,
    {
      async provideSignatureHelp(doc, pos) {
        if (!lspClient) return null;
        const res = await lspClient.request("textDocument/signatureHelp", {
          textDocument: { uri: doc.uri.toString() },
          position: { line: pos.line, character: pos.character }
        });
        if (!res || !Array.isArray(res.signatures) || res.signatures.length === 0) return null;
        const help = new vscode.SignatureHelp();
        help.activeSignature = res.activeSignature || 0;
        help.activeParameter = res.activeParameter || 0;
        help.signatures = res.signatures.map((s) => {
          const docMd = s.documentation && s.documentation.value ? new vscode.MarkdownString(s.documentation.value) : undefined;
          const sig = new vscode.SignatureInformation(s.label, docMd);
          sig.parameters = (s.parameters || []).map((p) => new vscode.ParameterInformation(p.label));
          return sig;
        });
        return help;
      }
    },
    "(",
    ","
  );

  const badges = new VerificationBadgeController(() => lspClient);
  setTimeout(() => badges.refreshAllVisible(), 350);

  const codeLensProvider = vscode.languages.registerCodeLensProvider(alSelector, {
    async provideCodeLenses(doc) {
      const mode = vscode.workspace.getConfiguration("al").get("verificationDisplay", "badge");
      if (!lspClient || mode !== "codelens") return [];
      const res = await lspClient.request("textDocument/codeLens", {
        textDocument: { uri: doc.uri.toString() }
      });
      if (!Array.isArray(res)) return [];
      const cmdMap = { "al.verify": "al.verifyFile", "al.test": "al.testFile" };
      return res.map((lens) => {
        const r = new vscode.Range(lens.range.start.line, lens.range.start.character, lens.range.end.line, lens.range.end.character);
        const rawCmd = (lens.command && lens.command.command) || "";
        return new vscode.CodeLens(r, { title: lens.command.title, command: cmdMap[rawCmd] || rawCmd });
      });
    }
  });

  const codeActionProvider = vscode.languages.registerCodeActionsProvider(alSelector, {
    async provideCodeActions(doc, range) {
      if (!lspClient) return [];
      const res = await lspClient.request("textDocument/codeAction", {
        textDocument: { uri: doc.uri.toString() },
        range: {
          start: { line: range.start.line, character: range.start.character },
          end: { line: range.end.line, character: range.end.character }
        }
      });
      if (!Array.isArray(res)) return [];
      return res.map((a) => {
        const act = new vscode.CodeAction(a.title, vscode.CodeActionKind.QuickFix);
        act.isPreferred = Boolean(a.isPreferred);
        if (a.edit && a.edit.changes) {
          const we = new vscode.WorkspaceEdit();
          for (const [uriStr, edits] of Object.entries(a.edit.changes)) {
            const targetUri = vscode.Uri.parse(uriStr);
            for (const ed of edits) {
              const r = new vscode.Range(ed.range.start.line, ed.range.start.character, ed.range.end.line, ed.range.end.character);
              we.replace(targetUri, r, ed.newText);
            }
          }
          act.edit = we;
        }
        return act;
      });
    }
  });

  const refProvider = vscode.languages.registerReferenceProvider(alSelector, {
    async provideReferences(doc, pos) {
      if (!lspClient) return [];
      const res = await lspClient.request("textDocument/references", {
        textDocument: { uri: doc.uri.toString() },
        position: { line: pos.line, character: pos.character }
      });
      if (!Array.isArray(res)) return [];
      return res.map((loc) =>
        new vscode.Location(
          vscode.Uri.parse(loc.uri),
          new vscode.Range(loc.range.start.line, loc.range.start.character, loc.range.end.line, loc.range.end.character)
        )
      );
    }
  });

  const renameProvider = vscode.languages.registerRenameProvider(alSelector, {
    async provideRenameEdits(doc, pos, newName) {
      if (!lspClient) return null;
      const res = await lspClient.request("textDocument/rename", {
        textDocument: { uri: doc.uri.toString() },
        position: { line: pos.line, character: pos.character },
        newName
      });
      if (!res || !res.changes) return null;
      const we = new vscode.WorkspaceEdit();
      for (const [uriStr, edits] of Object.entries(res.changes)) {
        const targetUri = vscode.Uri.parse(uriStr);
        for (const ed of edits) {
          const r = new vscode.Range(ed.range.start.line, ed.range.start.character, ed.range.end.line, ed.range.end.character);
          we.replace(targetUri, r, ed.newText);
        }
      }
      return we;
    }
  });

  const semanticLegend = new vscode.SemanticTokensLegend(
    ["keyword", "type", "function", "variable", "number", "string", "operator", "macro"],
    []
  );
  const semanticProvider = vscode.languages.registerDocumentSemanticTokensProvider(
    alSelector,
    {
      async provideDocumentSemanticTokens(doc) {
        if (!lspClient) return new vscode.SemanticTokens(new Uint32Array());
        const res = await lspClient.request("textDocument/semanticTokens/full", {
          textDocument: { uri: doc.uri.toString() }
        });
        const data = res && Array.isArray(res.data) ? res.data : [];
        return new vscode.SemanticTokens(new Uint32Array(data));
      }
    },
    semanticLegend
  );

  context.subscriptions.push(
    output,
    diagnostics,
    statusBar,
    badges,
    hoverProvider,
    defProvider,
    refProvider,
    renameProvider,
    semanticProvider,
    symProvider,
    formattingProvider,
    completionProvider,
    signatureProvider,
    codeLensProvider,
    codeActionProvider,
    vscode.workspace.onDidOpenTextDocument((doc) => {
      if (doc.languageId === "al" && lspClient) {
        lspClient.didOpen(doc);
        setTimeout(() => badges.refreshAllVisible(), 120);
      }
    }),
    vscode.workspace.onDidChangeTextDocument((ev) => {
      if (ev.document.languageId === "al" && lspClient) {
        lspClient.didChange(ev.document);
        setTimeout(() => badges.refreshAllVisible(), 150);
      }
    }),
    vscode.workspace.onDidCloseTextDocument((doc) => {
      if (doc.languageId === "al" && lspClient) lspClient.didClose(doc);
    }),
    vscode.window.onDidChangeActiveTextEditor((ed) => {
      updateStatusVisibility();
      if (ed && ed.document.languageId === "al") badges.refresh(ed);
    }),
    vscode.workspace.onDidChangeConfiguration((ev) => {
      if (ev.affectsConfiguration("al.verificationDisplay") || ev.affectsConfiguration("al.showStatusBar")) {
        updateStatusVisibility();
        badges.refreshAllVisible();
      }
    }),
    vscode.tasks.registerTaskProvider("al", new AlTaskProvider()),
    registerFileCmd("al.runFile", (f) => ["run", "--auto", f]),
    registerFileCmd("al.testFile", (f) => ["test", "--auto", f]),
    registerFileCmd("al.verifyFile", (f) => ["verify", "--auto", f]),
    registerFileCmd("al.verifyReport", (f) => ["verify", "--auto", f]),
    registerFileCmd("al.optNotes", (f) => ["build", "-O2", "--auto", f]),
    registerFileCmd("al.auditFile", (f) => ["verify", "--auto", f]),
    registerFileCmd("al.lintFile", (f) => ["lint", "--auto", f]),
    registerFileCmd("al.formatFile", (f) => ["format", "-i", f]),
    registerFileCmd("al.checkFile", (f) => ["check", "--auto", f]),
    registerFileCmd("al.buildArm64", (f) => ["build-obj", "-O2", "--auto", f]),
    registerFileCmd("al.buildX64", (f) => ["build-obj", "--target", "x86_64", "-O2", "--auto", f]),
    registerFileCmd("al.buildLLVM", (f) => ["emit-llvm", "--auto", f]),
    registerFileCmd("al.buildWasm", (f) => ["build-obj", "--target", "wasm32", "-O3", "--auto", f, "-o", f.replace(/\.al$/, ".o")]),
    vscode.commands.registerCommand("al.buildPackage", async () => {
      const doc = activeAlDocument();
      if (!doc) return;
      await doc.save();
      const pkgDir = findPackageDir(doc.uri.fsPath);
      await runAl(["pkg", "build", pkgDir, "--target", "macho"], pkgDir, output, diagnostics, doc.uri, true);
    }),
    vscode.commands.registerCommand("al.checkPackage", async () => {
      const doc = activeAlDocument();
      if (!doc) return;
      await doc.save();
      const pkgDir = findPackageDir(doc.uri.fsPath);
      await runAl(["pkg", "check", pkgDir], pkgDir, output, diagnostics, doc.uri, true);
    }),
    vscode.commands.registerCommand("al.treePackage", async () => {
      const doc = activeAlDocument();
      if (!doc) return;
      const pkgDir = findPackageDir(doc.uri.fsPath);
      await runAl(["pkg", "tree", pkgDir], pkgDir, output, diagnostics, doc.uri, true);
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
