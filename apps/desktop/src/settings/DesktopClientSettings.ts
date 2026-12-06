import {
  ClientSettingsSchema,
  DEFAULT_CLIENT_SETTINGS,
  type ClientSettings,
} from "@t3tools/contracts";
import { fromLenientJson } from "@t3tools/shared/schemaJson";
import {
  encodeSettingsDocumentWrite,
  loadSettingsDocument,
  resolveSettingsDocumentPath,
  settingsDocumentCandidates,
  settingsDocumentIncludeWatchPaths,
  settingsDocumentNeedsOverlayWrite,
  unwrapSettingsWrapper,
  valuesEqual,
} from "@t3tools/shared/settingsDocument";
import { resolveSymlinkTarget } from "@t3tools/shared/symlink";
import * as Context from "effect/Context";
import * as SecureRandom from "effect/crypto/SecureRandom";
import * as Deferred from "effect/Deferred";
import * as Duration from "effect/Duration";
import * as Effect from "effect/Effect";
import * as Exit from "effect/Exit";
import * as FileSystem from "effect/FileSystem";
import * as Layer from "effect/Layer";
import * as Option from "effect/Option";
import * as Path from "effect/Path";
import * as PubSub from "effect/PubSub";
import * as Ref from "effect/Ref";
import * as Schema from "effect/Schema";
import * as Scope from "effect/Scope";
import * as Stream from "effect/Stream";

import * as DesktopEnvironment from "../app/DesktopEnvironment.ts";

const ClientSettingsJson = fromLenientJson(ClientSettingsSchema);
const decodeClientSettingsValue = Schema.decodeUnknownEffect(ClientSettingsSchema);
const encodeClientSettingsJson = Schema.encodeEffect(ClientSettingsJson);

export class DesktopClientSettingsReadError extends Schema.TaggedError<DesktopClientSettingsReadError>()(
  "DesktopClientSettingsReadError",
  {
    operation: Schema.Literals(["read-file", "decode-document"]),
    path: Schema.String,
    cause: Schema.Defect(),
  },
) {
  override get message(): string {
    return `Desktop client settings read failed during ${this.operation} at ${this.path}.`;
  }
}

const DesktopClientSettingsWriteOperation = Schema.Literals([
  "create-temporary-file-name",
  "resolve-symlink",
  "encode-document",
  "create-directory",
  "write-temporary-file",
  "replace-settings-file",
]);

export class DesktopClientSettingsWriteError extends Schema.TaggedError<DesktopClientSettingsWriteError>()(
  "DesktopClientSettingsWriteError",
  {
    operation: DesktopClientSettingsWriteOperation,
    path: Schema.String,
    cause: Schema.Defect(),
  },
) {
  override get message(): string {
    return `Desktop client settings write failed during ${this.operation} at ${this.path}.`;
  }
}

export class DesktopClientSettings extends Context.Service<
  DesktopClientSettings,
  {
    readonly get: Effect.Effect<Option.Option<ClientSettings>, DesktopClientSettingsReadError>;
    readonly set: (
      settings: ClientSettings,
    ) => Effect.Effect<void, DesktopClientSettingsWriteError>;
    readonly subscribeChanges: Effect.Effect<
      Stream.Stream<Option.Option<ClientSettings>>,
      never,
      Scope.Scope
    >;
  }
>()("@t3tools/desktop/settings/DesktopClientSettings") {}

function sparseClientSettings(settings: ClientSettings): Record<string, unknown> {
  const overlay: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(settings)) {
    if (!valuesEqual(value, DEFAULT_CLIENT_SETTINGS[key as keyof ClientSettings])) {
      overlay[key] = value;
    }
  }
  return overlay;
}

const readClientSettings = Effect.fn("desktop.clientSettings.read")(function* (
  settingsPath: string,
) {
  const fileSystem = yield* FileSystem.FileSystem;
  const rootPath = yield* resolveSettingsDocumentPath(settingsPath).pipe(
    Effect.mapError(
      (error) =>
        new DesktopClientSettingsReadError({
          operation: error.operation === "read" ? "read-file" : "decode-document",
          path: error.path,
          cause: error.cause ?? error,
        }),
    ),
  );
  const exists = yield* fileSystem.exists(rootPath).pipe(
    Effect.mapError(
      (cause) =>
        new DesktopClientSettingsReadError({
          operation: "read-file",
          path: settingsPath,
          cause,
        }),
    ),
  );
  if (!exists) return Option.none();
  const loaded = yield* loadSettingsDocument(settingsPath, {
    normalizeOverlay: unwrapSettingsWrapper,
  }).pipe(
    Effect.mapError(
      (error) =>
        new DesktopClientSettingsReadError({
          operation: error.operation === "read" ? "read-file" : "decode-document",
          path: error.path,
          cause: error.cause ?? error,
        }),
    ),
  );
  return yield* decodeClientSettingsValue(unwrapSettingsWrapper(loaded.merged)).pipe(
    Effect.asSome,
    Effect.mapError(
      (cause) =>
        new DesktopClientSettingsReadError({
          operation: "decode-document",
          path: loaded.rootPath,
          cause,
        }),
    ),
  );
});

const writeEncodedClientSettings = Effect.fnUntraced(function* (input: {
  readonly fileSystem: FileSystem.FileSystem;
  readonly path: Path.Path;
  readonly settingsPath: string;
  readonly encoded: string;
  readonly suffix: string;
}): Effect.fn.Return<void, DesktopClientSettingsWriteError> {
  const targetPath = yield* resolveSymlinkTarget(input.settingsPath).pipe(
    Effect.provideService(FileSystem.FileSystem, input.fileSystem),
    Effect.provideService(Path.Path, input.path),
    Effect.mapError(
      (cause) =>
        new DesktopClientSettingsWriteError({
          operation: "resolve-symlink",
          path: input.settingsPath,
          cause,
        }),
    ),
  );
  const directory = input.path.dirname(targetPath);
  const tempPath = `${targetPath}.${process.pid}.${input.suffix}.tmp`;
  yield* input.fileSystem.makeDirectory(directory, { recursive: true }).pipe(
    Effect.mapError(
      (cause) =>
        new DesktopClientSettingsWriteError({
          operation: "create-directory",
          path: directory,
          cause,
        }),
    ),
  );
  yield* Effect.gen(function* () {
    yield* input.fileSystem
      .writeFileString(
        tempPath,
        input.encoded.endsWith("\n") ? input.encoded : `${input.encoded}\n`,
      )
      .pipe(
        Effect.mapError(
          (cause) =>
            new DesktopClientSettingsWriteError({
              operation: "write-temporary-file",
              path: tempPath,
              cause,
            }),
        ),
      );
    yield* input.fileSystem.rename(tempPath, targetPath).pipe(
      Effect.mapError(
        (cause) =>
          new DesktopClientSettingsWriteError({
            operation: "replace-settings-file",
            path: input.settingsPath,
            cause,
          }),
      ),
    );
  }).pipe(Effect.ensuring(input.fileSystem.remove(tempPath, { force: true }).pipe(Effect.ignore)));
});

const writeClientSettings = Effect.fnUntraced(function* (input: {
  readonly fileSystem: FileSystem.FileSystem;
  readonly path: Path.Path;
  readonly settingsPath: string;
  readonly settings: ClientSettings;
  readonly suffix: string;
}) {
  const loaded = yield* loadSettingsDocument(input.settingsPath, {
    normalizeOverlay: unwrapSettingsWrapper,
  }).pipe(
    Effect.mapError(
      (cause) =>
        new DesktopClientSettingsWriteError({
          operation: "encode-document",
          path: cause.path,
          cause,
        }),
    ),
  );
  const encoded = settingsDocumentNeedsOverlayWrite(loaded)
    ? yield* Effect.fromResult(
        encodeSettingsDocumentWrite({
          loaded,
          desired: sparseClientSettings(input.settings),
        }),
      ).pipe(
        Effect.mapError(
          (cause) =>
            new DesktopClientSettingsWriteError({
              operation: "encode-document",
              path: input.settingsPath,
              cause,
            }),
        ),
      )
    : {
        path: input.settingsPath,
        contents: `${yield* encodeClientSettingsJson(input.settings).pipe(
          Effect.mapError(
            (cause) =>
              new DesktopClientSettingsWriteError({
                operation: "encode-document",
                path: input.settingsPath,
                cause,
              }),
          ),
        )}\n`,
      };
  return yield* writeEncodedClientSettings({
    fileSystem: input.fileSystem,
    path: input.path,
    settingsPath: encoded.path,
    encoded: encoded.contents,
    suffix: input.suffix,
  });
});

const watchSettingsFiles = (
  fileSystem: FileSystem.FileSystem,
  path: Path.Path,
  filePath: string,
  ready: Deferred.Deferred<void>,
) => {
  const directory = path.dirname(filePath);
  const [jsonPath, tomlPath] = settingsDocumentCandidates(filePath, path);
  const names = new Set([
    path.basename(jsonPath),
    path.basename(tomlPath),
    path.basename(filePath),
  ]);
  const markReady = () => Deferred.doneUnsafe(ready, Exit.void);
  return fileSystem.watch(directory, { onReady: markReady }).pipe(
    Stream.filter((event) => names.has(event.path) || names.has(path.basename(event.path))),
    Stream.as(undefined),
    Stream.ensuring(Effect.sync(markReady)),
  );
};

export const make = Effect.gen(function* () {
  const environment = yield* DesktopEnvironment.DesktopEnvironment;
  const fileSystem = yield* FileSystem.FileSystem;
  const path = yield* Path.Path;
  const random = yield* SecureRandom.SecureRandom;
  const changesPubSub = yield* PubSub.unbounded<Option.Option<ClientSettings>>();
  const watcherScope = yield* Scope.make("sequential");
  yield* Effect.addFinalizer(() => Scope.close(watcherScope, Exit.void));

  const provideFiles = <A, E, R>(effect: Effect.Effect<A, E, R>) =>
    effect.pipe(
      Effect.provideService(FileSystem.FileSystem, fileSystem),
      Effect.provideService(Path.Path, path),
    );

  const get = provideFiles(readClientSettings(environment.clientSettingsPath)).pipe(
    Effect.withSpan("desktop.clientSettings.get"),
  );

  const emitChange = (settings: Option.Option<ClientSettings>) =>
    PubSub.publish(changesPubSub, settings).pipe(Effect.asVoid);

  yield* Effect.gen(function* () {
    const ready = yield* Deferred.make<void>();
    const includeKeyPubSub = yield* PubSub.unbounded<string>();
    const reload = get.pipe(
      Effect.tap(emitChange),
      Effect.tap((settings) =>
        Option.match(settings, {
          onNone: () => PubSub.publish(includeKeyPubSub, ""),
          onSome: () =>
            loadSettingsDocument(environment.clientSettingsPath).pipe(
              Effect.flatMap((loaded) =>
                PubSub.publish(
                  includeKeyPubSub,
                  [...loaded.files]
                    .map((file) => path.resolve(file))
                    .sort()
                    .join("\0"),
                ),
              ),
              Effect.catch(() => PubSub.publish(includeKeyPubSub, "")),
            ),
        }),
      ),
      Effect.ignoreCause({ log: true }),
    );
    const rootEvents = watchSettingsFiles(
      fileSystem,
      path,
      environment.clientSettingsPath,
      ready,
    ).pipe(Stream.ignoreCause({ log: true }));
    const includeEvents = Stream.fromPubSub(includeKeyPubSub).pipe(
      Stream.changes,
      Stream.map((key) => (key.length === 0 ? [] : key.split("\0"))),
      Stream.switchMap((files) => {
        const extras = settingsDocumentIncludeWatchPaths(
          environment.clientSettingsPath,
          files,
          path,
        );
        if (extras.length === 0) return Stream.never;
        return extras
          .map((file) => {
            const includeReady = Deferred.makeUnsafe<void>();
            return watchSettingsFiles(fileSystem, path, file, includeReady).pipe(
              Stream.ignoreCause({ log: true }),
            );
          })
          .reduce((left, right) => Stream.merge(left, right));
      }),
    );
    yield* Stream.merge(rootEvents, includeEvents).pipe(
      Stream.debounce(Duration.millis(100)),
      Stream.runForEach(() => reload),
    );
  }).pipe(Effect.scoped, Effect.ignoreCause({ log: true }), Effect.forkIn(watcherScope));

  return DesktopClientSettings.of({
    get,
    set: Effect.fn("desktop.clientSettings.set")(function (settings) {
      return random.uuidV4().pipe(
        Effect.map((uuid) => uuid.replace(/-/g, "")),
        Effect.flatMap((suffix) =>
          provideFiles(
            writeClientSettings({
              fileSystem,
              path,
              settingsPath: environment.clientSettingsPath,
              settings,
              suffix,
            }),
          ),
        ),
        Effect.tap(() => emitChange(Option.some(settings))),
      );
    }),
    get subscribeChanges() {
      return PubSub.subscribe(changesPubSub).pipe(
        Effect.map((subscription) => Stream.fromSubscription(subscription)),
      );
    },
  });
});

export const layer = Layer.effect(DesktopClientSettings, make);

export const layerTest = (initialSettings: Option.Option<ClientSettings> = Option.none()) =>
  Layer.effect(
    DesktopClientSettings,
    Effect.gen(function* () {
      const settingsRef = yield* Ref.make(initialSettings);
      return DesktopClientSettings.of({
        get: Ref.get(settingsRef),
        set: Effect.fn("DesktopClientSettings.set")(function (settings) {
          return Ref.set(settingsRef, Option.some(settings));
        }),
        subscribeChanges: Effect.succeed(Stream.empty),
      });
    }),
  );
