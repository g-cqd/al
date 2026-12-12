"use strict";

const vscode = require("vscode");

const CHECKBOX_SVG =
  "data:image/svg+xml," +
  encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">' +
      '<rect x="1.5" y="1.5" width="13" height="13" rx="3" fill="#16a34a" fill-opacity="0.16" stroke="#22c55e" stroke-width="1.4"/>' +
      '<path d="M4.5 8.2l2.3 2.3 4.7-5" fill="none" stroke="#22c55e" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/>' +
      "</svg>"
  );

/**
 * Renders subtle checkbox badges (gutter checkbox + compact end-of-line pill) for FormalSAT / IC3
 * verified symbols when `al.verificationDisplay` is `"badge"`, and clears them when `"off"` or `"codelens"`.
 */
class VerificationBadgeController {
  constructor(getClient) {
    this.getClient = getClient;
    this.verifiedDecoration = vscode.window.createTextEditorDecorationType({
      gutterIconPath: vscode.Uri.parse(CHECKBOX_SVG),
      gutterIconSize: "80%",
      after: {
        contentText: " ☑ verified",
        color: new vscode.ThemeColor("testing.iconPassed"),
        fontStyle: "normal",
        margin: "0 0 0 10px"
      }
    });
  }

  getMode() {
    return vscode.workspace.getConfiguration("al").get("verificationDisplay", "badge");
  }

  async refresh(editor) {
    if (!editor || editor.document.languageId !== "al") return;
    if (this.getMode() !== "badge") {
      editor.setDecorations(this.verifiedDecoration, []);
      return;
    }
    const client = this.getClient();
    if (!client) return;
    const lenses = await client.request("textDocument/codeLens", {
      textDocument: { uri: editor.document.uri.toString() }
    });
    if (!Array.isArray(lenses)) {
      editor.setDecorations(this.verifiedDecoration, []);
      return;
    }
    const items = [];
    for (const lens of lenses) {
      const title = (lens.command && lens.command.title) || "";
      if (!title.includes("PROVEN") && !title.includes("VERIFIED")) continue;
      const lineIdx = Math.min(lens.range.start.line, Math.max(0, editor.document.lineCount - 1));
      const line = editor.document.lineAt(lineIdx);
      const endPos = line.range.end;
      items.push({
        range: new vscode.Range(endPos, endPos),
        hoverMessage: new vscode.MarkdownString(`**☑ Verified**\n\n\`${title}\``)
      });
    }
    editor.setDecorations(this.verifiedDecoration, items);
  }

  refreshAllVisible() {
    for (const editor of vscode.window.visibleTextEditors) {
      if (editor.document.languageId === "al") {
        this.refresh(editor);
      }
    }
  }

  dispose() {
    this.verifiedDecoration.dispose();
  }
}

module.exports = { VerificationBadgeController };
