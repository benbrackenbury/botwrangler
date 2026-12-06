import { parse as parseToml, stringify as stringifyToml } from "smol-toml";
import * as Effect from "effect/Effect";
import * as Exit from "effect/Exit";
import * as FileSystem from "effect/FileSystem";
import * as Path from "effect/Path";
import * as Result from "effect/Result";
import * as Schema from "effect/Schema";

import * as HostProcess from "./HostProcess.ts";
import { isWindowsAbsolutePath } from "./path.ts";
import { fromLenientJson } from "./schemaJson.ts";

export type SettingsDocumentFormat = "json" | "toml";

const MAX_INCLUDE_DEPTH = 16;
const MAX_INCLUDE_FILES = 32;

const decodeLenientJsonExit = Schema.decodeUnknownExit(fromLenientJson(Schema.Unknown));

export class SettingsDocumentError extends Schema.TaggedError<SettingsDocumentError>()(
  "SettingsDocumentError",
  {
    path: Schema.String,
    operation: Schema.Literals(["parse", "read", "include", "cycle", "depth", "stringify"]),
    reason: Schema.String,
    cause: Schema.optional(Schema.Defect()),
  },
) {
  override get message(): string {
    return `Settings ${this.operation} failed at ${this.path}: ${this.reason}`;
  }
}

export interface SettingsDocumentDirectives {
  readonly include: ReadonlyArray<string>;
  readonly reset: ReadonlyArray<string>;
  readonly nulls: ReadonlyArray<string>;
}

export interface ParsedSettingsDocument {
  readonly format: SettingsDocumentFormat;
  readonly directives: SettingsDocumentDirectives;
  readonly overlay: Record<string, unknown>;
}

export interface LoadedSettingsDocument {
  readonly rootPath: string;
  readonly format: SettingsDocumentFormat;
  readonly directives: SettingsDocumentDirectives;
  readonly overlay: Record<string, unknown>;
  readonly included: Record<string, unknown>;
  readonly merged: Record<string, unknown>;
  readonly files: ReadonlyArray<string>;
}

export type OverlayNormalizer = (overlay: Record<string, unknown>) => Record<string, unknown>;

const identityOverlay: OverlayNormalizer = (overlay) => overlay;

const emptySettingsDocumentDirectives: SettingsDocumentDirectives = {
  include: [],
  reset: [],
  nulls: [],
};

export function isPlainRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function detectSettingsDocumentFormat(filePath: string): SettingsDocumentFormat {
  return filePath.toLowerCase().endsWith(".toml") ? "toml" : "json";
}

export function settingsDocumentCandidates(
  configuredPath: string,
  path: Path.Path,
): readonly [string, string] {
  const extension = path.extname(configuredPath);
  const stem = extension.length > 0 ? configuredPath.slice(0, -extension.length) : configuredPath;
  const jsonPath = extension.toLowerCase() === ".json" ? configuredPath : `${stem}.json`;
  const tomlPath = extension.toLowerCase() === ".toml" ? configuredPath : `${stem}.toml`;
  return [jsonPath, tomlPath];
}

export function valuesEqual(left: unknown, right: unknown): boolean {
  if (Object.is(left, right)) return true;
  if (left === null || right === null || typeof left !== typeof right) return false;
  if (Array.isArray(left) || Array.isArray(right)) {
    if (!Array.isArray(left) || !Array.isArray(right) || left.length !== right.length) {
      return false;
    }
    return left.every((item, index) => valuesEqual(item, right[index]));
  }
  if (!isPlainRecord(left) || !isPlainRecord(right)) return false;
  const leftKeys = Object.keys(left);
  const rightKeys = Object.keys(right);
  if (leftKeys.length !== rightKeys.length) return false;
  return leftKeys.every((key) => Object.hasOwn(right, key) && valuesEqual(left[key], right[key]));
}

export function mergeSettingsLayers(
  base: Record<string, unknown>,
  overlay: Record<string, unknown>,
): Record<string, unknown> {
  const next: Record<string, unknown> = { ...base };
  for (const [key, value] of Object.entries(overlay)) {
    const existing = next[key];
    next[key] =
      isPlainRecord(existing) && isPlainRecord(value)
        ? mergeSettingsLayers(existing, value)
        : value;
  }
  return next;
}

export function overlayAgainstIncluded(
  desired: unknown,
  included: unknown,
): { readonly overlay: Record<string, unknown>; readonly reset: ReadonlyArray<string> } {
  const desiredRecord = isPlainRecord(desired) ? desired : {};
  const includedRecord = isPlainRecord(included) ? included : {};
  const overlay: Record<string, unknown> = {};
  const reset: string[] = [];

  for (const key of Object.keys(desiredRecord)) {
    if (valuesEqual(desiredRecord[key], includedRecord[key])) continue;
    const desiredValue = desiredRecord[key];
    const includedValue = includedRecord[key];
    if (isPlainRecord(desiredValue) && isPlainRecord(includedValue)) {
      const nested = overlayAgainstIncluded(desiredValue, includedValue);
      if (nested.reset.length > 0) {
        // Deep merge cannot drop an included nested key. Reset this object, then
        // write the desired nested value so the included siblings do not return.
        overlay[key] = desiredValue;
        reset.push(key);
      } else if (Object.keys(nested.overlay).length > 0) {
        overlay[key] = nested.overlay;
      }
      continue;
    }
    overlay[key] = desiredValue;
  }

  for (const key of Object.keys(includedRecord)) {
    if (!Object.hasOwn(desiredRecord, key)) reset.push(key);
  }

  return { overlay, reset };
}

function readStringList(value: unknown): ReadonlyArray<string> | undefined {
  if (typeof value === "string") {
    const trimmed = value.trim();
    return trimmed.length > 0 ? [value] : [];
  }
  if (!Array.isArray(value)) return undefined;
  if (!value.every((entry) => typeof entry === "string")) return undefined;
  return value.filter((entry) => entry.trim().length > 0);
}

function fromTomlValue(value: unknown): unknown {
  if (typeof value === "bigint") {
    if (value > Number.MAX_SAFE_INTEGER || value < Number.MIN_SAFE_INTEGER) {
      return value.toString();
    }
    return Number(value);
  }
  if (value instanceof Date) return value.toISOString();
  if (Array.isArray(value)) return value.map(fromTomlValue);
  if (isPlainRecord(value)) {
    return Object.fromEntries(
      Object.entries(value).map(([key, entry]) => [key, fromTomlValue(entry)]),
    );
  }
  return value;
}

function toTomlValue(value: unknown): unknown {
  if (value === null || value === undefined) return undefined;
  if (typeof value === "bigint") return Number(value);
  if (value instanceof Date) return value.toISOString();
  if (typeof value === "number" && !Number.isFinite(value)) return undefined;
  if (Array.isArray(value)) {
    return value.flatMap((entry) => {
      const next = toTomlValue(entry);
      return next === undefined ? [] : [next];
    });
  }
  if (isPlainRecord(value)) {
    return Object.fromEntries(
      Object.entries(value).flatMap(([key, entry]) => {
        const next = toTomlValue(entry);
        return next === undefined ? [] : [[key, next]];
      }),
    );
  }
  return value;
}

function parseObject(raw: string, format: SettingsDocumentFormat, filePath: string) {
  const withoutBom = raw.startsWith("\uFEFF") ? raw.slice(1) : raw;
  if (withoutBom.trim().length === 0) {
    return Result.succeed({} as Record<string, unknown>);
  }
  if (format === "json") {
    const decoded = decodeLenientJsonExit(withoutBom);
    if (Exit.isFailure(decoded)) {
      return Result.fail(
        new SettingsDocumentError({
          path: filePath,
          operation: "parse",
          reason: "Invalid JSON.",
          cause: decoded.cause,
        }),
      );
    }
    if (!isPlainRecord(decoded.value)) {
      return Result.fail(
        new SettingsDocumentError({
          path: filePath,
          operation: "parse",
          reason: "Settings files must be a JSON object.",
        }),
      );
    }
    return Result.succeed(decoded.value);
  }
  try {
    const parsed = fromTomlValue(parseToml(withoutBom));
    if (!isPlainRecord(parsed)) {
      return Result.fail(
        new SettingsDocumentError({
          path: filePath,
          operation: "parse",
          reason: "Settings files must be a TOML table.",
        }),
      );
    }
    return Result.succeed(parsed);
  } catch (cause) {
    return Result.fail(
      new SettingsDocumentError({
        path: filePath,
        operation: "parse",
        reason: cause instanceof Error ? cause.message : "Invalid TOML.",
        cause,
      }),
    );
  }
}

export function parseSettingsDocument(
  raw: string,
  format: SettingsDocumentFormat,
  filePath = "<memory>",
): Result.Result<ParsedSettingsDocument, SettingsDocumentError> {
  const parsed = parseObject(raw, format, filePath);
  if (Result.isFailure(parsed)) return Result.fail(parsed.failure);
  const { include: includeValue, reset: resetValue, nulls: nullsValue, ...rest } = parsed.success;
  const include = includeValue === undefined ? [] : readStringList(includeValue);
  const reset = resetValue === undefined ? [] : readStringList(resetValue);
  const nulls = nullsValue === undefined ? [] : readStringList(nullsValue);
  if (include === undefined) {
    return Result.fail(
      new SettingsDocumentError({
        path: filePath,
        operation: "parse",
        reason: "`include` must be a path or a list of paths.",
      }),
    );
  }
  if (reset === undefined) {
    return Result.fail(
      new SettingsDocumentError({
        path: filePath,
        operation: "parse",
        reason: "`reset` must be a list of setting names.",
      }),
    );
  }
  if (nulls === undefined) {
    return Result.fail(
      new SettingsDocumentError({
        path: filePath,
        operation: "parse",
        reason: "`nulls` must be a list of setting names.",
      }),
    );
  }
  return Result.succeed({
    format,
    directives: { include, reset, nulls },
    overlay: rest,
  });
}

function documentRecord(input: {
  readonly directives: SettingsDocumentDirectives;
  readonly overlay: Record<string, unknown>;
  readonly hoistNulls: boolean;
}): Record<string, unknown> {
  const overlay: Record<string, unknown> = {};
  const nulls = [...input.directives.nulls];
  for (const [key, value] of Object.entries(input.overlay)) {
    if (input.hoistNulls && value === null) {
      nulls.push(key);
      continue;
    }
    overlay[key] = value;
  }
  const document: Record<string, unknown> = {};
  if (input.directives.include.length === 1) {
    document.include = input.directives.include[0];
  } else if (input.directives.include.length > 1) {
    document.include = [...input.directives.include];
  }
  if (input.directives.reset.length > 0) {
    document.reset = [...input.directives.reset];
  }
  const uniqueNulls = [...new Set(nulls)];
  if (uniqueNulls.length > 0) {
    document.nulls = uniqueNulls;
  }
  return { ...document, ...overlay };
}

export function formatSettingsDocument(input: {
  readonly format: SettingsDocumentFormat;
  readonly directives: SettingsDocumentDirectives;
  readonly overlay: Record<string, unknown>;
  readonly path?: string;
}): Result.Result<string, SettingsDocumentError> {
  const filePath = input.path ?? "<memory>";
  const document = documentRecord({
    directives: input.directives,
    overlay: input.overlay,
    hoistNulls: input.format === "toml",
  });
  if (input.format === "json") {
    return Result.succeed(`${JSON.stringify(document, null, 2)}\n`);
  }
  try {
    const tomlValue = toTomlValue(document);
    if (!isPlainRecord(tomlValue)) {
      return Result.fail(
        new SettingsDocumentError({
          path: filePath,
          operation: "stringify",
          reason: "Settings files must be a TOML table.",
        }),
      );
    }
    const encoded = stringifyToml(tomlValue);
    return Result.succeed(encoded.endsWith("\n") ? encoded : `${encoded}\n`);
  } catch (cause) {
    return Result.fail(
      new SettingsDocumentError({
        path: filePath,
        operation: "stringify",
        reason: cause instanceof Error ? cause.message : "Could not write TOML.",
        cause,
      }),
    );
  }
}

export function applySettingsDocument(
  included: Record<string, unknown>,
  overlay: Record<string, unknown>,
  directives: SettingsDocumentDirectives,
): Record<string, unknown> {
  const withResets: Record<string, unknown> = { ...included };
  for (const key of directives.reset) {
    delete withResets[key];
  }
  const withNulls: Record<string, unknown> = { ...withResets };
  for (const key of directives.nulls) {
    withNulls[key] = null;
  }
  return mergeSettingsLayers(withNulls, overlay);
}

function expandSettingsIncludePath(spec: string, home: string, fromFile: string, path: Path.Path) {
  const trimmed = spec.trim();
  const expanded =
    trimmed === "~"
      ? home
      : trimmed.startsWith("~/") || trimmed.startsWith("~\\")
        ? path.join(home, trimmed.slice(2))
        : trimmed;
  if (path.isAbsolute(expanded) || isWindowsAbsolutePath(expanded)) {
    return path.normalize(expanded);
  }
  return path.resolve(path.dirname(fromFile), expanded);
}

const emptyLoaded = (rootPath: string, format: SettingsDocumentFormat): LoadedSettingsDocument => ({
  rootPath,
  format,
  directives: emptySettingsDocumentDirectives,
  overlay: {},
  included: {},
  merged: {},
  files: [rootPath],
});

const existsSettingsPath = (fs: FileSystem.FileSystem, filePath: string) =>
  fs.exists(filePath).pipe(
    Effect.mapError(
      (cause) =>
        new SettingsDocumentError({
          path: filePath,
          operation: "read",
          reason: "Could not check the settings file.",
          cause,
        }),
    ),
  );

export const resolveSettingsDocumentPath = Effect.fn("settingsDocument.resolvePath")(function* (
  configuredPath: string,
) {
  const fs = yield* FileSystem.FileSystem;
  const path = yield* Path.Path;
  const [jsonPath, tomlPath] = settingsDocumentCandidates(configuredPath, path);
  if (yield* existsSettingsPath(fs, jsonPath)) return jsonPath;
  if (yield* existsSettingsPath(fs, tomlPath)) return tomlPath;
  return configuredPath;
});

const loadParsedFile = Effect.fn("settingsDocument.loadParsedFile")(function* (filePath: string) {
  const fs = yield* FileSystem.FileSystem;
  const raw = yield* fs.readFileString(filePath).pipe(
    Effect.mapError(
      (cause) =>
        new SettingsDocumentError({
          path: filePath,
          operation: "read",
          reason: "Could not read the settings file.",
          cause,
        }),
    ),
  );
  return yield* Effect.fromResult(
    parseSettingsDocument(raw, detectSettingsDocumentFormat(filePath), filePath),
  );
});

export const loadSettingsDocument = (
  configuredPath: string,
  options?: { readonly normalizeOverlay?: OverlayNormalizer },
): Effect.Effect<
  LoadedSettingsDocument,
  SettingsDocumentError,
  FileSystem.FileSystem | Path.Path
> => {
  const normalizeOverlay = options?.normalizeOverlay ?? identityOverlay;
  return Effect.gen(function* () {
    const fs = yield* FileSystem.FileSystem;
    const path = yield* Path.Path;
    const home = yield* HostProcess.HomeDirectory;
    const rootPath = yield* resolveSettingsDocumentPath(configuredPath);
    if (!(yield* existsSettingsPath(fs, rootPath))) {
      return emptyLoaded(rootPath, detectSettingsDocumentFormat(rootPath));
    }

    const files: string[] = [];
    const seen = new Set<string>();

    function loadOne(
      filePath: string,
      stack: ReadonlyArray<string>,
    ): Effect.Effect<
      { readonly included: Record<string, unknown>; readonly document: ParsedSettingsDocument },
      SettingsDocumentError,
      FileSystem.FileSystem | Path.Path
    > {
      const remainingDepth = MAX_INCLUDE_DEPTH - stack.length;
      return Effect.gen(function* () {
        const resolved = path.resolve(filePath);
        if (stack.includes(resolved)) {
          return yield* new SettingsDocumentError({
            path: resolved,
            operation: "cycle",
            reason: "Settings include cycle.",
          });
        }
        if (remainingDepth <= 0) {
          return yield* new SettingsDocumentError({
            path: resolved,
            operation: "depth",
            reason: `Settings includes are nested more than ${MAX_INCLUDE_DEPTH} files deep.`,
          });
        }
        if (!seen.has(resolved)) {
          if (seen.size >= MAX_INCLUDE_FILES) {
            return yield* new SettingsDocumentError({
              path: resolved,
              operation: "include",
              reason: `Settings includes more than ${MAX_INCLUDE_FILES} files.`,
            });
          }
          seen.add(resolved);
          files.push(resolved);
        }
        if (!(yield* existsSettingsPath(fs, resolved))) {
          yield* Effect.logWarning("Settings include was not found.", {
            path: resolved,
          });
          return {
            included: {},
            document: {
              format: detectSettingsDocumentFormat(resolved),
              directives: emptySettingsDocumentDirectives,
              overlay: {},
            },
          };
        }
        const document = yield* loadParsedFile(resolved);
        const overlay = normalizeOverlay(document.overlay);
        let included: Record<string, unknown> = {};
        for (const spec of document.directives.include) {
          const childPath = expandSettingsIncludePath(spec, home, resolved, path);
          const child = yield* loadOne(childPath, [...stack, resolved]);
          included = applySettingsDocument(
            mergeSettingsLayers(included, child.included),
            child.document.overlay,
            child.document.directives,
          );
        }
        return { included, document: { ...document, overlay } };
      });
    }

    const root = yield* loadOne(rootPath, []);
    const merged = applySettingsDocument(
      root.included,
      root.document.overlay,
      root.document.directives,
    );
    return {
      rootPath,
      format: root.document.format,
      directives: root.document.directives,
      overlay: root.document.overlay,
      included: root.included,
      merged,
      files,
    } satisfies LoadedSettingsDocument;
  }).pipe(Effect.withSpan("settingsDocument.load"));
};

export function unwrapSettingsWrapper(overlay: Record<string, unknown>): Record<string, unknown> {
  if (!Object.hasOwn(overlay, "settings") || !isPlainRecord(overlay.settings)) return overlay;
  const { settings, ...rest } = overlay;
  return mergeSettingsLayers(rest, settings);
}

export function settingsDocumentNeedsOverlayWrite(loaded: LoadedSettingsDocument): boolean {
  return loaded.format === "toml" || loaded.directives.include.length > 0;
}

export function encodeSettingsDocumentWrite(input: {
  readonly loaded: LoadedSettingsDocument;
  readonly desired: Record<string, unknown>;
}): Result.Result<{ readonly path: string; readonly contents: string }, SettingsDocumentError> {
  const write = settingsDocumentNeedsOverlayWrite(input.loaded)
    ? overlayAgainstIncluded(input.desired, input.loaded.included)
    : { overlay: input.desired, reset: [] as const };
  const encoded = formatSettingsDocument({
    format: input.loaded.format,
    directives: {
      include: input.loaded.directives.include,
      reset: write.reset,
      nulls: [],
    },
    overlay: write.overlay,
    path: input.loaded.rootPath,
  });
  if (Result.isFailure(encoded)) return Result.fail(encoded.failure);
  return Result.succeed({ path: input.loaded.rootPath, contents: encoded.success });
}

export function settingsDocumentIncludeWatchPaths(
  configuredPath: string,
  files: ReadonlyArray<string>,
  path: Path.Path,
): ReadonlyArray<string> {
  const roots = new Set(
    [configuredPath, ...settingsDocumentCandidates(configuredPath, path)].map((file) =>
      path.resolve(file),
    ),
  );
  return files.filter((file) => !roots.has(path.resolve(file)));
}
