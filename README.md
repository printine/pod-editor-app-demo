# @printine/pod-editor Flutter integration example

A minimal Flutter app for iPhone and Android that embeds [`@printine/pod-editor`](https://www.npmjs.com/package/@printine/pod-editor), the Printine product designer, and shows both ways to personalize print-on-demand products:

- **Full Custom**: the complete `PrintineDesigner` editor, full screen. Shoppers design every print area themselves.
- **Semi-custom**: shoppers change only what an approved design allows. The form is native Flutter; the preview is rendered by `PrintineSemiRenderer`.

<p align="center">
  <img src="docs/screenshots/full-custom.png" width="260" alt="Full Custom: the complete editor on a running shoe">
  &nbsp;&nbsp;
  <img src="docs/screenshots/semi-custom.png" width="260" alt="Semi-custom: live preview of a hat above the native personalization form">
</p>

The code is meant to be read and copied: keep the parts you need (most of `lib/app/pod/`, `lib/app/editor/` and `tools/pod-web/`) and replace the rest with your own app.

For a complete store app built on the same SDK, see [printine/store-app-demo](https://github.com/printine/store-app-demo).

## Contents

- [Getting started](#getting-started)
- [Use your own server](#use-your-own-server)
- [Build a release](#build-a-release)
- [How it works](#how-it-works)
- [Project structure](#project-structure)
- [Integration notes](#integration-notes)
- [Updating the SDK](#updating-the-sdk)
- [Test](#test)
- [Contributing](#contributing)

## Getting started

You need:

- Flutter 3.24.5
- Node.js 22.12 or newer
- **iPhone:** a Mac with Xcode and CocoaPods; iOS 13 or newer
- **Android:** Android SDK 36 and NDK 27.0.12077973; Android 7.0 (API 24) or newer

```sh
npm ci --prefix tools/pod-web
flutter pub get
node tool/flutter_with_pod.mjs run
```

The last command builds the editor web pages into `assets/pod/` and then runs `flutter run`. `assets/pod/` is not in Git, so build it once before using plain `flutter run`:

```sh
npm run build --prefix tools/pod-web
```

### Troubleshooting

- `Install the locked POD dependencies first`: run `npm ci --prefix tools/pod-web`.
- The editor does not load after you changed `tools/pod-web/`: `assets/pod/` is missing or stale. Rebuild it with `npm run build --prefix tools/pod-web`, then restart the app (a hot reload does not pick up new assets).

## Use your own server

The app uses the demo store at `https://demo.printine.dev`. To use your own compatible store server:

```sh
node tool/flutter_with_pod.mjs run --dart-define=PRINTINE_API_BASE_URL=https://shop.example.com
```

The address must start with `https://` and have no path. The endpoints are listed in [`lib/app/config.dart`](lib/app/config.dart).

The two demo products are set in `DemoProducts` in the same file: a Full Custom product (running shoes) and a semi-custom product (a flat brim hat). Replace them with product IDs from your store. Each product must use the matching customization mode (`full_custom` or `easy_customize`) and have at least one variant. The semi-custom form shows the area and field names the designer entered for the design.

## Build a release

`tool/flutter_with_pod.mjs` also wraps `flutter build`, so the web pages are always rebuilt first:

```sh
node tool/flutter_with_pod.mjs build apk --dart-define=PRINTINE_API_BASE_URL=https://shop.example.com
node tool/flutter_with_pod.mjs build ipa --dart-define=PRINTINE_API_BASE_URL=https://shop.example.com
```

Before you ship your own build:

- Change the application ID `com.printine.editorminimal` (`android/app/build.gradle`, and the bundle identifier in Xcode) and the app name and icons.
- Android release builds are signed with the debug key; set up your own [signing configuration](https://docs.flutter.dev/deployment/android#sign-the-app).
- iOS asks for photo library access with the text in `NSPhotoLibraryUsageDescription` (`ios/Runner/Info.plist`); adjust it to your app.

## How it works

The SDK is a React web component, so the editor runs in a WebView. The app packages small web pages that mount the SDK, serves them from a local HTTP server, and keeps every server request on the native side.

```
Flutter                                     WebView (tools/pod-web)               Store server
───────                                     ───────────────────────               ────────────
HomePage
  └─ loadProduct() ──────────────────────────────────────────────────────────────▶ GET  /api/store/products/{id}
PodEditorSurface
  ├─ PodSession.prepare() ───────────────────────────────────────────────────────▶ POST /api/store/customizations (Full Custom draft)
  │                                                                              ▶ GET  /api/store/customization-context
  ├─ PodHost: http://127.0.0.1:{port}/{session}/
  │    ├─ full-editor.html, semi-preview.html, assets/*  ◀── loaded by the WebView
  │    ├─ context                    ◀── initialize(): basePlate, design data, locale
  │    ├─ library/fonts|colors|shapes|clipart-categories|images ── adapters ─────▶ /api/v1/editor/*, customization-images
  │    ├─ resource/{n}               ◀── images and fonts; server URLs are rewritten to these
  │    ├─ upload                     ◀── adapters.uploadImage ────────────────────▶ POST /api/store/customization-images
  │    └─ preview, save              ◀── onSave / PrintineHost.save() ───────────▶ PUT customizations/{id} or POST easy-customizations, then .../preview
  ├─ JavaScript channel "Printine"   ◀── editor.ready, editor.saved, editor.cancelled, editor.pickImage, preview.rendered, ...
  └─ runJavaScript(PrintineHost.*)   ──▶ picked (gallery photo), updateFields (semi-custom form), changeView, save
```

Why a local server instead of loading files directly: the SDK loads images and fonts in Web Workers and with `fetch`, which need a real `http` origin. Serving everything from one loopback origin also means the WebView never needs CORS, cookies or credentials; the native `ApiClient` sends the guest cookie.

### Full Custom

1. The home page loads the demo product and opens `PodEditorPage` for its first variant.
2. `PodSession` creates a draft and loads its customization context.
3. `full-editor.html` mounts `PrintineDesigner` with the context's `basePlate` and the adapters in `library.js`.
4. Tapping a file input asks Flutter to pick a gallery photo (`editor.pickImage`); Flutter hands the bytes back through `selection/{id}`, and the SDK uploads it through `adapters.uploadImage`.
5. On Done, the page renders a preview if the SDK did not provide one, posts it and the design data to `PodHost`, and `PodSession.save()` writes the next draft revision and its preview.
6. The page closes with a `PodDesign` (draft ID, revision, preview URL), and the home page confirms the save.

### Semi-custom

1. `SemiCustomPage` embeds `PodEditorSurface`, which loads the context of the approved design.
2. `semi-preview.html` builds the editable fields from each object's `customConfig` and sends them to Flutter (`editor.fields`). `EasyCustomizationPanel` shows them as a native form.
3. Every change is sent back with `PrintineHost.updateFields()`. Text is re-fitted with `updateText()`, and the view is re-rendered with `PrintineSemiRenderer`.
4. The demo does not save semi-custom designs; a store would call `PrintineHost.save()` once the current version has a rendered preview (`preview.rendered`), and `PodSession.save()` would create the result.

## Project structure

```
lib/app/
  editor/          WebView editor (start with pod_editor.dart) and the native semi-custom form
  pod/             Local HTTP server, editing session and store requests
  network/         HTTP client and errors
  pages/           Home and semi-custom pages
  config.dart      Server address, endpoints and demo product IDs
tools/pod-web/     Web pages that mount the SDK (Vite + React)
tool/              Script that builds the web pages, then runs Flutter
```

## Integration notes

- **Guest cookie**: drafts and "My images" belong to the guest cookie the server sets. This app keeps it in memory, so each launch starts as a new guest. A real app should persist it, or authenticate the shopper.
- **Only the native side talks to the server**: `PodHost` rewrites server image and font URLs to `resource/{n}` and only forwards store-owned paths. The WebView may only navigate to its own entry page.
- **Pick photos natively**: file inputs behave differently in iOS and Android WebViews, so the page forwards file input taps to Flutter, which uses `image_picker`.
- **Uncertain saves**: if a draft write fails in a way that may have reached the server, the session refuses to save again until the editor is reopened, so newer data is never overwritten.
- **Approved photos are optional**: the semi-custom page can show approved product photos for unedited views (`galleryImages`). This app passes none, so every view is rendered from the design.

## Updating the SDK

The app pins one exact version of `@printine/pod-editor` (currently `0.1.19`), and the native side and the web pages check that they were built for the same version. To upgrade, change the version in all of these places:

- `tools/pod-web/package.json` (then run `npm install --prefix tools/pod-web` to update the lock file)
- `tools/pod-web/scripts/verify-build.mjs` and `tools/pod-web/scripts/generate-loading.mjs`
- `tools/pod-web/src/bridge.js`
- `lib/app/pod/pod_session.dart` (`sdkVersion`)

Then rebuild the web pages and run all tests. Check the SDK's changelog in `tools/pod-web/node_modules/@printine/pod-editor/` for breaking changes; `verify-build.mjs` also checks how the SDK bundles its Web Workers, so a new version may need changes there.

## Test

```sh
npm run build --prefix tools/pod-web
flutter analyze
flutter test
npm test --prefix tools/pod-web
```

## Contributing

Issues and pull requests are welcome. This is a reference app, so changes that keep it small and easy to read are preferred over new features.

1. Fork the repository and create a branch.
2. Make your change, and add or update tests where it makes sense.
3. Run the commands in [Test](#test); `flutter analyze` must report no issues.
4. Open a pull request that explains what changed and why.

Do not commit `assets/pod/` (it is generated), `node_modules/`, or local files such as `android/local.properties`.

## Documentation

- npm package: [@printine/pod-editor](https://www.npmjs.com/package/@printine/pod-editor)
- SDK docs shipped with the package: `tools/pod-web/node_modules/@printine/pod-editor/docs/`
- Complete store app: [printine/store-app-demo](https://github.com/printine/store-app-demo)
- Printine developer docs: [developers.printine.dev](https://developers.printine.dev/)

## License

[Apache License 2.0](LICENSE)
