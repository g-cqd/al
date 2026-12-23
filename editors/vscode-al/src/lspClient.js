"use strict";

const vscode = require("vscode");
const { spawn } = require("child_process");

/**
 * Zero-dependency JSON-RPC 2.0 Content-Length LSP client connecting VS Code directly to `al lsp`.
 */
class AlLspClient {
  constructor(bin, prefixArgs, diagnostics, output, statusBar) {
    this.bin = bin;
    this.prefixArgs = prefixArgs;
    this.diagnostics = diagnostics;
    this.output = output;
    this.statusBar = statusBar;
    this.proc = null;
    this.buffer = Buffer.alloc(0);
    this.nextId = 1;
    this.pending = new Map();
  }

  start() {
    if (this.proc) return;
    this.proc = spawn(this.bin, [...this.prefixArgs, "lsp"], { stdio: ["pipe", "pipe", "pipe"] });
    this.proc.stdout.on("data", (chunk) => this._onData(chunk));
    this.proc.stderr.on("data", (chunk) => this.output.append(`[al-lsp] ${chunk.toString("utf8")}`));
    this.proc.on("exit", () => {
      this.proc = null;
      for (const { resolve } of this.pending.values()) resolve(null);
      this.pending.clear();
    });

    this.request("initialize", {
      processId: process.pid,
      rootUri: null,
      capabilities: {}
    }).then(() => {
      this.notify("initialized", {});
      for (const doc of vscode.workspace.textDocuments) {
        if (doc.languageId === "al") this.didOpen(doc);
      }
    });
  }

  stop() {
    if (!this.proc) return;
    try {
      this.notify("exit", {});
      this.proc.kill();
    } catch (_) {
      // ignore teardown race
    }
    this.proc = null;
  }

  didOpen(doc) {
    this.notify("textDocument/didOpen", {
      textDocument: { uri: doc.uri.toString(), languageId: "al", version: doc.version, text: doc.getText() }
    });
  }

  didChange(doc) {
    this.notify("textDocument/didChange", {
      textDocument: { uri: doc.uri.toString(), version: doc.version },
      contentChanges: [{ text: doc.getText() }]
    });
  }

  didSave(doc) {
    this.notify("textDocument/didSave", {
      textDocument: { uri: doc.uri.toString() },
      text: doc.getText()
    });
  }

  didClose(doc) {
    this.notify("textDocument/didClose", { textDocument: { uri: doc.uri.toString() } });
  }

  request(method, params) {
    if (!this.proc) return Promise.resolve(null);
    const id = this.nextId++;
    return new Promise((resolve) => {
      this.pending.set(id, { resolve });
      this._send({ jsonrpc: "2.0", id, method, params });
    });
  }

  notify(method, params) {
    if (!this.proc) return;
    this._send({ jsonrpc: "2.0", method, params });
  }

  _send(payload) {
    const body = Buffer.from(JSON.stringify(payload), "utf8");
    const header = Buffer.from(`Content-Length: ${body.length}\r\n\r\n`, "utf8");
    try {
      this.proc.stdin.write(header);
      this.proc.stdin.write(body);
    } catch (_) {
      // server closed
    }
  }

  _onData(chunk) {
    const MAX_BUFFER_BYTES = 16 * 1024 * 1024;
    if (this.buffer.length + chunk.length > MAX_BUFFER_BYTES) {
      this.buffer = Buffer.alloc(0);
      return;
    }
    this.buffer = Buffer.concat([this.buffer, chunk]);
    while (true) {
      const sep = this.buffer.indexOf("\r\n\r\n");
      if (sep === -1) break;
      const headerText = this.buffer.slice(0, sep).toString("ascii");
      const match = /Content-Length:\s*(\d+)/i.exec(headerText);
      if (!match) {
        this.buffer = this.buffer.slice(sep + 4);
        continue;
      }
      const len = parseInt(match[1], 10);
      if (!Number.isFinite(len) || len < 0 || len > MAX_BUFFER_BYTES) {
        this.buffer = Buffer.alloc(0);
        break;
      }
      const start = sep + 4;
      if (this.buffer.length < start + len) break;
      const bodyText = this.buffer.slice(start, start + len).toString("utf8");
      this.buffer = this.buffer.slice(start + len);
      try {
        this._dispatch(JSON.parse(bodyText));
      } catch (_) {
        // ignore malformed frame
      }
    }
  }

  _dispatch(msg) {
    if (msg.id !== undefined && this.pending.has(msg.id)) {
      const { resolve } = this.pending.get(msg.id);
      this.pending.delete(msg.id);
      resolve(msg.result ?? null);
      return;
    }
    if (msg.method === "textDocument/publishDiagnostics" && msg.params) {
      const uri = vscode.Uri.parse(msg.params.uri);
      const diags = (msg.params.diagnostics || []).map((d) => {
        const range = new vscode.Range(d.range.start.line, d.range.start.character, d.range.end.line, d.range.end.character);
        const sev = d.severity === 2 ? vscode.DiagnosticSeverity.Warning : vscode.DiagnosticSeverity.Error;
        const diag = new vscode.Diagnostic(range, d.message, sev);
        diag.source = d.source || "al-lsp";
        return diag;
      });
      this.diagnostics.set(uri, diags);
      const errors = diags.filter((d) => d.severity === vscode.DiagnosticSeverity.Error).length;
      if (this.statusBar) {
        this.statusBar.text = errors === 0 ? "$(pass) al proven" : `$(error) al (${errors} issues)`;
      }
    }
  }
}

module.exports = { AlLspClient };
