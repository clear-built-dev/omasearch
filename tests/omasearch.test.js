"use strict";

const { describe, it } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { execFileSync } = require("node:child_process");

const ROOT = path.resolve(__dirname, "..");

function loadSearchLib() {
  let code = fs.readFileSync(path.join(ROOT, "OmasearchSearch.js"), "utf8");
  code = code.replace(/^\.pragma library\s*/m, "");
  return new Function(
    code +
      "\nreturn { stripJsonc, parseMenuActions, buildGuardScript, shellQuote, isDestructiveAction, builtInCommands, tryInstantDateCalc, looksLikeMath, looksLikeUrl, parseQuery, shortenPath, parentDir, baseName, isSubsequence, isWithinOneTypo, scoreText, learnedBonus, frecencyBonus, matchWindowForApp, fileIconFor, buildActionsForItem, parseGrepLine, GREP_RESULT_LIMIT, GREP_SNIPPET_LIMIT, WEB_SHORTCUTS };"
  )();
}

const api = loadSearchLib();
const i18n = JSON.parse(fs.readFileSync(path.join(ROOT, "i18n/en.json"), "utf8"));
const mockStrings = {
  t: (k) => (k in i18n ? i18n[k] : k),
  tn: (k, n) => {
    const entry = i18n[k];
    if (!entry) return k;
    return n === 1 ? entry.one : entry.other;
  },
};

describe("stripJsonc", () => {
  it("strips full-line, inline, block comments, and trailing commas", () => {
    const input = `{
      // full-line comment
      "url": "https://example.com/a//b/*c*/,}", // inline comment
      /* block
         comment */
      "arr": [1, 2, /* inner */ 3, ],
      "quote": "say \\"hi\\" // not comment",
    }`;
    const parsed = JSON.parse(api.stripJsonc(input));
    assert.equal(parsed.url, "https://example.com/a//b/*c*/,}");
    assert.deepEqual(parsed.arr, [1, 2, 3]);
    assert.equal(parsed.quote, 'say "hi" // not comment');
  });
});

describe("parseMenuActions", () => {
  it("builds breadcrumbs and indexes aliases", () => {
    const raw = `{
      "appearance": { "label": "Appearance" },
      "appearance.top-bar": { "label": "Menu Bar" },
      "appearance.top-bar.hide": {
        "label": "Hide Bar",
        "aliases": ["hide", "bar"],
        "action": "omarchy-toggle-bar",
        "when": "! omarchy-toggle-enabled bar-off",
      },
      // submenu without action should be skipped
      "setup": { "label": "Setup" },
    }`;
    const actions = api.parseMenuActions(raw);
    assert.equal(actions.length, 1);
    assert.equal(actions[0].id, "appearance.top-bar.hide");
    assert.equal(actions[0].detail, "Appearance › Menu Bar");
    assert.match(actions[0].searchText, /\bhide bar\b/);
    assert.match(actions[0].searchText, /appearance menu bar/);
  });

  it("handles invalid JSON and empty strings safely", () => {
    assert.deepEqual(api.parseMenuActions(""), []);
    assert.deepEqual(api.parseMenuActions("{not json"), []);
    assert.deepEqual(api.parseMenuActions("[]"), []);
  });
});

describe("buildGuardScript", () => {
  it("returns empty string when there are no guards", () => {
    assert.equal(api.buildGuardScript([]), "");
    assert.equal(api.buildGuardScript([{ id: "a", when: "", checked: "", disabled: "" }]), "");
  });

  it("quotes ids safely and emits valid runnable bash", () => {
    const script = api.buildGuardScript([
      { id: "test.it's", when: "true", checked: "false", disabled: "true" },
    ]);
    const out = execFileSync("bash", ["-c", script], { encoding: "utf8" }).trim().split("\n");
    assert.deepEqual(out, ["W:test.it's=1", "C:test.it's=0", "D:test.it's=1"]);
  });

  it("shards large guard sets across parallel workers cleanly", () => {
    const actions = [];
    for (let i = 0; i < 20; i++) {
      actions.push({ id: `item.${i}`, when: i % 2 === 0 ? "true" : "false", checked: "", disabled: "" });
    }
    const script = api.buildGuardScript(actions, 4);
    assert.match(script, /trap 'rm -rf "\$_d"' EXIT TERM INT/);
    execFileSync("bash", ["-n", "-c", script]);
    const out = execFileSync("bash", ["-c", script], { encoding: "utf8" }).trim().split("\n");
    assert.equal(out.length, 20);
    assert.ok(out.includes("W:item.0=1"));
    assert.ok(out.includes("W:item.1=0"));
  });
});

describe("parseQuery", () => {
  const home = "/home/tester";

  it("detects every search mode", () => {
    assert.equal(api.parseQuery("", home).mode, "all");
    assert.equal(api.parseQuery("firefox", home).mode, "all");

    const p1 = api.parseQuery("~", home);
    assert.equal(p1.mode, "path");
    assert.equal(p1.pathDir, home);
    assert.equal(p1.pathFilter, "");

    const p2 = api.parseQuery("~/Work/om", home);
    assert.equal(p2.mode, "path");
    assert.equal(p2.pathDir, "/home/tester/Work");
    assert.equal(p2.pathFilter, "om");

    assert.equal(api.parseQuery("'report", home).mode, "files");
    assert.equal(api.parseQuery("f report", home).mode, "files");
    assert.equal(api.parseQuery("w term", home).mode, "windows");
    assert.equal(api.parseQuery("=", home).mode, "calc");
    assert.equal(api.parseQuery("= 2+2", home).term, "2+2");
    assert.equal(api.parseQuery("=2+2", home).mode, "calc");
    assert.equal(api.parseQuery("> ls -la", home).mode, "shell");
    assert.equal(api.parseQuery(">ls", home).term, "ls");
    assert.equal(api.parseQuery("? TODO", home).mode, "grep");
    assert.equal(api.parseQuery("?TODO", home).term, "TODO");
    assert.equal(api.parseQuery("?", home).mode, "all");

    for (const prefix of Object.keys(api.WEB_SHORTCUTS)) {
      const q = api.parseQuery(`${prefix} omarchy`, home);
      assert.equal(q.mode, "web");
      assert.equal(q.term, "omarchy");
    }
  });
});

describe("looksLikeUrl", () => {
  it("accepts real URLs, domains, localhost, and IPv4 with port/path", () => {
    for (const u of [
      "https://example.com",
      "http://localhost:8080/api",
      "localhost:3000",
      "127.0.0.1",
      "192.168.1.10:8080",
      "www.example.com",
      "github.com",
      "archlinux.org",
      "foo.dev",
      "foo.io",
      "sub.domain.co.uk",
      "example.sh/docs",
      "myhost.local:4000",
    ]) {
      assert.equal(api.looksLikeUrl(u), true, `expected URL: ${u}`);
    }
  });

  it("rejects plugin IDs, app IDs, filenames, versions, and invalid IPs", () => {
    for (const s of [
      "clearbuilt.omasearch",
      "org.gnome.Files",
      "systemd.service",
      "README.md",
      "script.sh",
      "main.rs",
      "config.json",
      "v1.2",
      "hello world.com",
      "999.999.999.999",
      "omarchy",
    ]) {
      assert.equal(api.looksLikeUrl(s), false, `expected non-URL: ${s}`);
    }
  });
});

describe("looksLikeMath & tryInstantDateCalc", () => {
  it("detects math and conversion queries", () => {
    assert.equal(api.looksLikeMath("2+2"), true);
    assert.equal(api.looksLikeMath("-5 + 3"), true);
    assert.equal(api.looksLikeMath("100 usd to eur"), true);
    assert.equal(api.looksLikeMath("sqrt(16)"), true);
    assert.equal(api.looksLikeMath("255 to hex"), true);
    assert.equal(api.looksLikeMath("now to unix"), true);
    assert.equal(api.looksLikeMath("firefox"), false);
  });

  it("computes instant date/epoch conversions", () => {
    assert.match(api.tryInstantDateCalc("now to unix").value, /^\d{10}$/);
    assert.equal(api.tryInstantDateCalc("unix 1700000000").value, "2023-11-14 22:13:20 UTC");
    assert.equal(api.tryInstantDateCalc("1700000000000 to date").value, "2023-11-14 22:13:20 UTC");
    assert.ok(api.tryInstantDateCalc("7 days from now").value.length > 0);
    assert.equal(api.tryInstantDateCalc("2+2"), null);
  });
});

describe("scoreText & ranking", () => {
  it("ranks exact > prefix > word boundary > substring > acronym > subsequence > typo", () => {
    const exact = api.scoreText("Files", "Files", "files");
    const prefix = api.scoreText("Files App", "Files App", "files");
    const wb = api.scoreText("My Files", "My Files", "files");
    const sub = api.scoreText("Profiles", "Profiles", "files");
    const acr = api.scoreText("Visual Studio Code", "Visual Studio Code", "vsc");
    const subseq = api.scoreText("Firefox", "Firefox", "ffx");
    const typo = api.scoreText("Firefox", "Firefox", "firefxo");

    assert.ok(exact > prefix);
    assert.ok(prefix > wb);
    assert.ok(wb > sub);
    assert.ok(acr > 0);
    assert.ok(subseq > 0);
    assert.ok(typo > 0);
    assert.equal(api.scoreText("Calculator", "Calculator", "zzzzz"), -1);
  });

  it("supports typo tolerance in multi-term queries", () => {
    assert.ok(api.scoreText("Visual Studio Code", "Visual Studio Code", "visula code") > 0);
    assert.equal(api.scoreText("Visual Studio Code", "Visual Studio Code", "visula missing"), -1);
  });

  it("applies learned and frecency bonuses", () => {
    assert.equal(api.learnedBonus({ ff: "app:firefox" }, "FF", "app:firefox"), 15000);
    assert.equal(api.learnedBonus({ ff: "app:firefox" }, "ff", "app:chrome"), 0);
    const recent = api.frecencyBonus({ "app:ff": { count: 5, lastUsed: Date.now() } }, "app:ff");
    assert.ok(recent > 0 && recent <= 3500);
  });
});

describe("window matching, paths, actions, and destructive guard", () => {
  it("matches running windows to desktop apps", () => {
    const wins = [
      { address: "0x1", appClass: "org.mozilla.firefox", initialClass: "", title: "GitHub" },
      { address: "0x2", appClass: "chrome-app.hey.com__-Default", initialClass: "", title: "HEY — Inbox" },
    ];
    assert.equal(api.matchWindowForApp("firefox.desktop", "Firefox", wins).address, "0x1");
    assert.equal(api.matchWindowForApp("omarchy-webapp-hey.desktop", "HEY", wins).address, "0x2");
    assert.equal(api.matchWindowForApp("kitty.desktop", "Kitty", wins), null);
  });

  it("handles path helpers and destructive action classification", () => {
    assert.equal(api.shortenPath("/home/tester/Docs/a.md", "/home/tester"), "~/Docs/a.md");
    assert.equal(api.parentDir("/home/tester/Docs/a.md"), "/home/tester/Docs");
    assert.equal(api.parentDir("/top"), "/");
    assert.equal(api.baseName("/home/tester/Docs/"), "Docs");
    assert.equal(api.isDestructiveAction("system.shutdown", "run-action"), true);
    assert.equal(api.isDestructiveAction("win:1", "close-window"), true);
    assert.equal(api.isDestructiveAction("appearance.theme", "run-action"), false);
  });

  it("builds actions with copyable detail for every item kind", () => {
    const cases = [
      { kind: "app", label: "Firefox", desktopId: "firefox.desktop", address: "0x1" },
      { kind: "app", label: "GIMP", desktopId: "gimp.desktop", address: "" },
      { kind: "window", label: "Term", address: "0x2" },
      { kind: "folder", path: "/home/tester/Work" },
      { kind: "file", path: "/home/tester/Work/notes.md" },
      { kind: "grep", path: "/home/tester/Work/notes.md", grepLine: "42" },
      { kind: "calc", calcExpr: "2+2", calcValue: "4" },
      { kind: "action", command: "omarchy-toggle-bar" },
      { kind: "builtin", icon: "󰅌", detail: "Clipboard" },
      { kind: "shell", command: "ls -la" },
      { kind: "web", url: "https://example.com" },
    ];
    for (const item of cases) {
      const actions = api.buildActionsForItem(item, mockStrings);
      assert.ok(actions.length > 0, `expected actions for ${item.kind}`);
      for (const act of actions) {
        assert.ok(act.id && act.label, `missing id/label on ${item.kind}`);
        assert.ok(typeof act.detail === "string" && act.detail.length > 0, `missing detail on ${item.kind}:${act.id}`);
      }
    }
  });
});

describe("plugin manifest, i18n, and UI safety", () => {
  const qml = fs.readFileSync(path.join(ROOT, "Omasearch.qml"), "utf8");
  const bar = fs.readFileSync(path.join(ROOT, "OmasearchBarWidget.qml"), "utf8");
  const js = fs.readFileSync(path.join(ROOT, "OmasearchSearch.js"), "utf8");
  const manifest = JSON.parse(fs.readFileSync(path.join(ROOT, "manifest.json"), "utf8"));

  it("has valid manifest entry points", () => {
    assert.equal(manifest.schemaVersion, 1);
    assert.ok(fs.existsSync(path.join(ROOT, manifest.entryPoints.menu)));
    assert.ok(fs.existsSync(path.join(ROOT, manifest.entryPoints.barWidget)));
  });

  it("sets textFormat: Text.PlainText on every Text element (markup-safe)", () => {
    const textBlocks = [...qml.matchAll(/\bText\s*\{[^}]*\}/g)].map((m) => m[0]);
    assert.ok(textBlocks.length > 0);
    for (const block of textBlocks) {
      assert.match(block, /textFormat:\s*Text\.PlainText/, `Text block missing PlainText:\n${block}`);
    }
  });

  it("handles markup-shaped untrusted input as plain data in search/actions", () => {
    const payload = '<img src="https://example.invalid/tracker">';
    const actions = api.buildActionsForItem({ kind: "file", path: `/tmp/${payload}` }, mockStrings);
    assert.equal(actions[0].detail, `/tmp/${payload}`);
    assert.equal(api.looksLikeUrl(payload), false);
  });

  it("defines every referenced i18n key and all mode labels", () => {
    const all = qml + "\n" + bar + "\n" + js;
    for (const m of all.matchAll(/strings\.tn?\(\s*"([^"]+)"\s*[,)]/g)) {
      assert.ok(m[1] in i18n, `missing i18n key: ${m[1]}`);
    }
    for (const m of all.matchAll(/labelKey:\s*"([^"]+)"/g)) {
      assert.ok(m[1] in i18n, `missing labelKey: ${m[1]}`);
    }
    for (const mode of ["all", "files", "path", "windows", "calc", "grep", "shell", "web"]) {
      assert.ok(`mode.${mode}` in i18n, `missing mode.${mode}`);
    }
  });

  it("keeps bare NumberAnimation durations absent and key fixes wired", () => {
    assert.equal([...qml.matchAll(/NumberAnimation\s*\{[^}]*\}/g)].length, 0);
    assert.match(qml, /\["qalc", "-t", "--", q\.term\]/);
    assert.match(qml, /plocate -i -l 40 -0 --/);
    assert.match(qml, /function launchEditorAtLine\(/);
    assert.match(qml, /if \(root\.actionsOpen\)/);
  });

  it("streams rg output with a column cap and stops at the result limit", () => {
    const rgBlock = qml.match(/Process \{\s*id: rgProc[\s\S]*?\n  \}\n/)[0];
    assert.match(rgBlock, /SplitParser/);
    assert.doesNotMatch(rgBlock, /StdioCollector/);
    assert.match(rgBlock, /GREP_RESULT_LIMIT\) rgProc\.running = false/);
    assert.match(qml, /"--max-columns", "200", "--max-columns-preview"/);
  });

  it("passes saved history to the state writer over stdin, not argv", () => {
    const writer = qml.match(/Process \{\s*id: stateWriter[\s\S]*?\n  \}\n/)[0];
    assert.match(writer, /stdinEnabled: true/);
    assert.match(writer, /sys\.stdin\.buffer\.read\(\)/);
    assert.match(writer, /root\.statePath\n    \]/);
    assert.doesNotMatch(writer, /sys\.argv\[2\]/);
    assert.doesNotMatch(qml, /execArgv\(\[\s*"python3"/);
  });
});

describe("parseGrepLine", () => {
  it("parses path, line number, and snippet", () => {
    assert.deepEqual(api.parseGrepLine("/home/u/a.txt:12:  hello: world  "), {
      path: "/home/u/a.txt",
      line: "12",
      snippet: "hello: world",
    });
  });

  it("rejects lines without path and line separators", () => {
    assert.equal(api.parseGrepLine(""), null);
    assert.equal(api.parseGrepLine("no separators"), null);
    assert.equal(api.parseGrepLine(":12:text"), null);
    assert.equal(api.parseGrepLine("/a.txt:only-one"), null);
  });

  it("truncates long snippets", () => {
    const hit = api.parseGrepLine(`/a.txt:1:${"x".repeat(500)}`);
    assert.equal(hit.snippet.length, api.GREP_SNIPPET_LIMIT + 1);
    assert.ok(hit.snippet.endsWith("…"));
    assert.equal(api.GREP_RESULT_LIMIT, 30);
  });
});
