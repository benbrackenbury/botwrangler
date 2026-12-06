import * as NodeServices from "@effect/platform-node/NodeServices";
import { assert, describe, it } from "@effect/vitest";
import * as Effect from "effect/Effect";
import * as FileSystem from "effect/FileSystem";
import * as Layer from "effect/Layer";
import * as Path from "effect/Path";
import * as Result from "effect/Result";

import * as HostProcess from "./HostProcess.ts";
import {
  applySettingsDocument,
  encodeSettingsDocumentWrite,
  formatSettingsDocument,
  loadSettingsDocument,
  mergeSettingsLayers,
  overlayAgainstIncluded,
  parseSettingsDocument,
  settingsDocumentIncludeWatchPaths,
  valuesEqual,
} from "./settingsDocument.ts";

const layer = Layer.mergeAll(
  NodeServices.layer,
  Layer.succeed(HostProcess.HomeDirectory, "/home/ben"),
);

describe("settings documents", () => {
  it("parses JSON includes, comments, and trailing commas", () => {
    const parsed = parseSettingsDocument(
      `{
        // machine-local
        "include": "~/dotfiles/botwrangler/settings.toml",
        "environmentName": "Office",
      }`,
      "json",
    );
    assert.isTrue(Result.isSuccess(parsed));
    if (Result.isSuccess(parsed)) {
      assert.deepEqual(parsed.success.directives.include, ["~/dotfiles/botwrangler/settings.toml"]);
      assert.equal(parsed.success.overlay.environmentName, "Office");
    }
  });

  it("parses TOML tables as settings", () => {
    const parsed = parseSettingsDocument(
      `
include = ["~/dotfiles/botwrangler/settings.toml"]
environmentName = "Office"

[mcpServers.playwright]
command = "npx"
args = ["@playwright/mcp@latest"]
`,
      "toml",
    );
    assert.isTrue(Result.isSuccess(parsed));
    if (Result.isSuccess(parsed)) {
      assert.deepEqual(parsed.success.directives.include, ["~/dotfiles/botwrangler/settings.toml"]);
      assert.equal(parsed.success.overlay.environmentName, "Office");
      assert.deepEqual(parsed.success.overlay.mcpServers, {
        playwright: { command: "npx", args: ["@playwright/mcp@latest"] },
      });
    }
  });

  it("round-trips a TOML overlay that the UI would write", () => {
    const encoded = formatSettingsDocument({
      format: "toml",
      directives: {
        include: ["~/dotfiles/botwrangler/settings.toml"],
        reset: ["defaultModelSelection"],
        nulls: [],
      },
      overlay: {
        environmentName: "Office",
        workflowsEnabled: true,
        sidebarAutoSettleAfterDays: null,
      },
    });
    assert.isTrue(Result.isSuccess(encoded));
    if (!Result.isSuccess(encoded)) return;
    const parsed = parseSettingsDocument(encoded.success, "toml");
    assert.isTrue(Result.isSuccess(parsed));
    if (!Result.isSuccess(parsed)) return;
    assert.deepEqual(parsed.success.directives.include, ["~/dotfiles/botwrangler/settings.toml"]);
    assert.deepEqual(parsed.success.directives.reset, ["defaultModelSelection"]);
    assert.deepEqual(parsed.success.directives.nulls, ["sidebarAutoSettleAfterDays"]);
    assert.equal(parsed.success.overlay.environmentName, "Office");
    assert.equal(parsed.success.overlay.workflowsEnabled, true);
    assert.isFalse(Object.hasOwn(parsed.success.overlay, "sidebarAutoSettleAfterDays"));
  });

  it("merges included settings under a local overlay and reset", () => {
    const included = mergeSettingsLayers(
      { workflowsEnabled: true, environmentName: "Shared", defaultModelSelection: { model: "a" } },
      { keepAwakeWhileAgentsWork: false },
    );
    const merged = applySettingsDocument(
      included,
      { environmentName: "Office" },
      { include: [], reset: ["defaultModelSelection"], nulls: ["sidebarAutoSettleAfterDays"] },
    );
    assert.equal(merged.workflowsEnabled, true);
    assert.equal(merged.environmentName, "Office");
    assert.equal(merged.keepAwakeWhileAgentsWork, false);
    assert.isFalse(Object.hasOwn(merged, "defaultModelSelection"));
    assert.equal(merged.sidebarAutoSettleAfterDays, null);
  });

  it("writes only local overrides against included settings", () => {
    const { overlay, reset } = overlayAgainstIncluded(
      { workflowsEnabled: true, environmentName: "Office" },
      { workflowsEnabled: true, environmentName: "Shared", defaultModelSelection: { model: "a" } },
    );
    assert.deepEqual(overlay, { environmentName: "Office" });
    assert.deepEqual(reset, ["defaultModelSelection"]);
    assert.isTrue(valuesEqual({ a: 1, b: [2] }, { a: 1, b: [2] }));
  });

  it("replaces a nested object when an included nested key is dropped", () => {
    const included = {
      mcpServers: {
        playwright: { command: "npx" },
        github: { url: "https://example.test" },
      },
    };
    const desired = {
      mcpServers: {
        playwright: { command: "npx" },
      },
    };
    const { overlay, reset } = overlayAgainstIncluded(desired, included);
    assert.deepEqual(reset, ["mcpServers"]);
    assert.deepEqual(overlay, desired);
    const merged = applySettingsDocument(included, overlay, {
      include: [],
      reset,
      nulls: [],
    });
    assert.deepEqual(merged, desired);
  });

  it("watches included files in the same directory as the root", () => {
    const path = {
      resolve: (file: string) => file,
      extname: (file: string) => {
        const index = file.lastIndexOf(".");
        return index >= 0 ? file.slice(index) : "";
      },
    };
    const extras = settingsDocumentIncludeWatchPaths(
      "/home/ben/.botwrangler/userdata/settings.json",
      [
        "/home/ben/.botwrangler/userdata/settings.json",
        "/home/ben/.botwrangler/userdata/global.toml",
        "/home/ben/dotfiles/botwrangler/settings.toml",
      ],
      path as never,
    );
    assert.deepEqual(extras, [
      "/home/ben/.botwrangler/userdata/global.toml",
      "/home/ben/dotfiles/botwrangler/settings.toml",
    ]);
  });

  it.layer(layer)("loads nested includes from disk", (it) => {
    it.effect("applies global then machine-local files", () =>
      Effect.gen(function* () {
        const fs = yield* FileSystem.FileSystem;
        const path = yield* Path.Path;
        const directory = yield* fs.makeTempDirectoryScoped({ prefix: "t3-settings-document-" });
        const globalPath = path.join(directory, "global.toml");
        const localPath = path.join(directory, "settings.json");
        yield* fs.writeFileString(
          globalPath,
          `
workflowsEnabled = true
environmentName = "Shared"
`,
        );
        yield* fs.writeFileString(
          localPath,
          JSON.stringify(
            {
              include: "./global.toml",
              environmentName: "Office",
            },
            null,
            2,
          ),
        );

        const loaded = yield* loadSettingsDocument(localPath);
        assert.equal(loaded.format, "json");
        assert.deepEqual(loaded.directives.include, ["./global.toml"]);
        assert.equal(loaded.merged.workflowsEnabled, true);
        assert.equal(loaded.merged.environmentName, "Office");
        assert.equal(loaded.files.length, 2);
      }),
    );

    it.effect("uses a toml file when json is absent", () =>
      Effect.gen(function* () {
        const fs = yield* FileSystem.FileSystem;
        const path = yield* Path.Path;
        const directory = yield* fs.makeTempDirectoryScoped({ prefix: "t3-settings-toml-root-" });
        const jsonPath = path.join(directory, "settings.json");
        const tomlPath = path.join(directory, "settings.toml");
        yield* fs.writeFileString(tomlPath, `workflowsEnabled = true\n`);

        const loaded = yield* loadSettingsDocument(jsonPath);
        assert.equal(loaded.rootPath, tomlPath);
        assert.equal(loaded.format, "toml");
        assert.equal(loaded.merged.workflowsEnabled, true);
      }),
    );

    it.effect("rejects include cycles", () =>
      Effect.gen(function* () {
        const fs = yield* FileSystem.FileSystem;
        const path = yield* Path.Path;
        const directory = yield* fs.makeTempDirectoryScoped({ prefix: "t3-settings-cycle-" });
        const a = path.join(directory, "a.toml");
        const b = path.join(directory, "b.toml");
        yield* fs.writeFileString(a, `include = "./b.toml"\n`);
        yield* fs.writeFileString(b, `include = "./a.toml"\n`);
        const error = yield* loadSettingsDocument(a).pipe(Effect.flip);
        assert.equal(error.operation, "cycle");
      }),
    );

    it.effect("encodes a local overlay without rewriting included keys", () =>
      Effect.gen(function* () {
        const fs = yield* FileSystem.FileSystem;
        const path = yield* Path.Path;
        const directory = yield* fs.makeTempDirectoryScoped({ prefix: "t3-settings-overlay-" });
        const globalPath = path.join(directory, "global.toml");
        const localPath = path.join(directory, "settings.toml");
        yield* fs.writeFileString(
          globalPath,
          `workflowsEnabled = true\nenvironmentName = "Shared"\n`,
        );
        yield* fs.writeFileString(
          localPath,
          `include = "./global.toml"\nenvironmentName = "Office"\n`,
        );
        const loaded = yield* loadSettingsDocument(localPath);
        const encoded = encodeSettingsDocumentWrite({
          loaded,
          desired: { workflowsEnabled: true, environmentName: "Studio" },
        });
        assert.isTrue(Result.isSuccess(encoded));
        if (!Result.isSuccess(encoded)) return;
        const parsed = parseSettingsDocument(encoded.success.contents, "toml");
        assert.isTrue(Result.isSuccess(parsed));
        if (!Result.isSuccess(parsed)) return;
        assert.deepEqual(parsed.success.directives.include, ["./global.toml"]);
        assert.equal(parsed.success.overlay.environmentName, "Studio");
        assert.isFalse(Object.hasOwn(parsed.success.overlay, "workflowsEnabled"));
      }),
    );
  });
});
