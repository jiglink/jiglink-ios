# Adding Jiglink to an iOS app

For a coding agent that adds the SDK to a SwiftUI or UIKit app and checks it. Do the steps in order; each ends with how to see it worked. The full guide for people: `https://jiglink.com/developers/sdk-ios`.

## What you need from the developer

- The project's **SDK key** (`jig_pk_test_…` while testing, `jig_pk_live_…` for the App Store) and its **host**: `<project>.test-jiglink.app` in test, `<project>.jiglink.app` in live. Both are in the dashboard, at the foot of the project's Home. Secret keys are elsewhere: Settings → API keys. With an API key, `getEnvironment` (MCP: `get_environment`) answers both, as `sdkKey` and `hosts`. Each host has an alternate, `<project>-alternate.…`, which the app lists too. Never put a secret key (`jig_sk_…`, `jig_org_…`) into an app.
- In the project, the app's **bundle ID with its Apple Team ID** (Settings → General, under All apps, or `updateEnvironment` / `createProject` with an iOS app). Without them iOS does not open the app for a link.
- If the environment has a **custom domain** (`listCustomDomains`, MCP: `list_custom_domains`; or the dashboard's Settings → Custom domain), its name, like `go.example.com`. The app names it in step 2 and in step 3's `linkDomains`.

## Requirements

iOS 15 or later, Swift 5.10 or later (Swift 6 language mode works), Xcode 16 or later. No other dependency.

## 1. Install

The SDK is a Swift package at `https://github.com/jiglink/jiglink-ios`; its library product is `Jiglink`.

**Xcode project** (`MyApp.xcodeproj/project.pbxproj`), when you cannot click in Xcode: add four objects and three references. Use any 24-character hexadecimal ids not yet in the file.

```text
/* in objects = { … } */
AA0000000000000000000001 /* XCRemoteSwiftPackageReference */ = {isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/jiglink/jiglink-ios"; requirement = {kind = upToNextMinorVersion; minimumVersion = 0.1.0; }; };
AA0000000000000000000002 /* Jiglink */ = {isa = XCSwiftPackageProductDependency; package = AA0000000000000000000001; productName = Jiglink; };
AA0000000000000000000003 /* Jiglink in Frameworks */ = {isa = PBXBuildFile; productRef = AA0000000000000000000002; };

/* in the PBXProject object */
packageReferences = (AA0000000000000000000001);

/* in the app's PBXNativeTarget */
packageProductDependencies = (AA0000000000000000000002);

/* in the files of the app target's PBXFrameworksBuildPhase (add the phase to the target's buildPhases if it has none) */
files = (AA0000000000000000000003);
```

If one of those lists exists already, add the id to it. In Xcode instead: File → Add Package Dependencies…, enter the address, add `Jiglink` to the app target.

**Package.swift**: `.package(url: "https://github.com/jiglink/jiglink-ios", .upToNextMinor(from: "0.1.0"))` and `.product(name: "Jiglink", package: "jiglink-ios")` in the target's dependencies.

**CocoaPods**, by the repository's address (CocoaPods' own index takes no new pods since December 2026): `pod 'Jiglink', :git => 'https://github.com/jiglink/jiglink-ios.git', :tag => '0.1.0'` in the app's target, then `pod install`.

Check: `import Jiglink` resolves in the app's sources.

## 2. Associated Domains

Create the entitlements file beside the app's sources, for example `MyApp/MyApp.entitlements`, with the host and its alternate of every environment the app uses:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.developer.associated-domains</key>
  <array>
    <string>applinks:myapp.test-jiglink.app</string>
    <string>applinks:myapp-alternate.test-jiglink.app</string>
    <string>applinks:myapp.jiglink.app</string>
    <string>applinks:myapp-alternate.jiglink.app</string>
  </array>
</dict>
</plist>
```

Then set the app target's build setting `CODE_SIGN_ENTITLEMENTS = MyApp/MyApp.entitlements;` (path from the folder that holds the `.xcodeproj`) in every build configuration of the app target (Debug and Release) in `project.pbxproj`. If the project already has an entitlements file, add the array to it instead. With Xcode's synchronized folders (`PBXFileSystemSynchronizedRootGroup`), a new `.entitlements` file in the app's folder needs no other entry. The app needs no URL scheme.

A custom domain gets its own line here, `<string>applinks:go.example.com</string>`; the alternate host stays.

Check: the setting names an existing file, and the file is a valid plist (`plutil -lint MyApp/MyApp.entitlements`).

## 3. Configure, hand over, listen

SwiftUI: the `@main` app configures in its `init`, hands every address the system gives to the SDK, and starts listening when the first view appears. A complete file that shows the link on screen:

```swift
import Jiglink
import SwiftUI

@main
struct MyApp: App {
  @StateObject private var links = LinkModel()

  init() {
    Jiglink.configure(key: "jig_pk_test_…", host: "myapp.test-jiglink.app")
  }

  var body: some Scene {
    WindowGroup {
      ContentView(links: links)
        .onOpenURL { Jiglink.shared.handle(url: $0) }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { Jiglink.shared.handle(userActivity: $0) }
        .task { links.start() }
    }
  }
}

@MainActor
final class LinkModel: ObservableObject {
  @Published var link: DeepLink?
  @Published var answered = false
  private var started = false

  func start() {
    if started { return }
    started = true
    Jiglink.shared.start { link in
      self.answered = true
      if let link { self.link = link }
    }
  }
}

struct ContentView: View {
  @ObservedObject var links: LinkModel

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let link = links.link {
        Text("Link: \(link.url)")
        Text("Data: \(link.data.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: "&"))")
        Text("Match: \(link.matchType.rawValue), first session: \(String(link.isFirstSession))")
      } else {
        Text(links.answered ? "No link" : "Waiting for a link")
      }
    }
    .padding()
  }
}
```

If the app already has a `ContentView` and an `App` struct, keep them and add: the `init` with `Jiglink.configure(key:host:)`, the three modifiers on the root view, the `LinkModel`, and the text that shows `links.link` in the existing view.

UIKit: `Jiglink.configure(key:host:)` in `application(_:didFinishLaunchingWithOptions:)`. In the scene delegate's `scene(_:willConnectTo:options:)`, pass each of `connectionOptions.userActivities` to `Jiglink.shared.handle(userActivity:)` and each of `connectionOptions.urlContexts` to `Jiglink.shared.handle(url: context.url)`, then call `Jiglink.shared.start { link in … }` once per process. `scene(_:continue:)` and `scene(_:openURLContexts:)` hand over the same way. A SwiftUI app with `@UIApplicationDelegateAdaptor` may configure in its delegate instead of `init`.

With a custom domain, configure with options (SwiftUI and UIKit alike). Without `linkDomains`, the app opens for a link on that domain and hears no link:

```swift
var options = Jiglink.Options()
options.linkDomains = ["go.example.com"]
Jiglink.configure(key: "jig_pk_live_…", host: "myapp.jiglink.app", options: options)
```

The SDK takes links only on its project's hosts and on the domains named there, exactly as written, so that the app's own web links stay the app's.

**Links while Jiglink does not answer** (off by default). With the option `deliversFromAddress`, a long link (its values in its address, no code) that opened the app is delivered from its address when Jiglink does not answer within 2 seconds, fails, or there is no network; the opening is reported later and not delivered again. Set `options.deliversFromAddress = true` in the options above. Short links and deferred links still wait. Leave it off when the environment requires signed links (`signedLinks` of `getEnvironment`): only Jiglink can check a signature.

What the listener hears:

- every link, each once, on the main thread: the one that opened the app, the one from before the install (deferred), each later one, and one that arrived before `start(onLink:)`;
- `nil` once per start that brought none, at the latest after 5 seconds.

A `DeepLink` has `url`, `data` (`[String: String]`), `structured` (`[String: JSONValue]?`, nested JSON), `matchType` (`.direct`, `.referrer`, `.exact`, `.bestEffort`, `.unknown`), `isFirstSession`, `withheld` (names left out of an uncertain match), `clickedAt`, `secondsSinceClick`, `signalsAgreed`, `branchParameters` (Branch's words).

Also on `Jiglink.shared`: `firstLink()`, `latestLink()`, `resolve(url:)` (a scanned link's data; nothing counted), `installId()`, `resetForTesting()` (test keys only), `eraseMyData()` (the person's right to erasure; afterwards the install is new), and `offersPaste()` with `JiglinkPasteButton` (SwiftUI) or `JiglinkPasteView` (UIKit), iOS 16 and later: Apple's paste button for the link the Bridge page copied before the App Store, an exact match, delivered once (another press delivers nothing). Write `JiglinkPasteButton(onFinish: { delivered in … })`; its `onOther` gets what was pasted when it is no address of the project (`owns(pasted:)`), so an app moving from another service hands that service's link to its SDK and turns the old SDK's own clipboard read off: one button, no question from iOS.

Check: the app builds; at a start without a link the screen goes from "Waiting for a link" to "No link" within 5 seconds.

## 4. Check it worked

- **The SDK's own check.** In a debug build, run `await Jiglink.shared.validateIntegration()` and print or show the result, for example in `.task { for problem in await Jiglink.shared.validateIntegration() { print("Jiglink:", problem) } }`. An empty list is right. It checks the key's shape, that the key belongs to the host, that both hosts serve an association file naming this bundle ID, and the same of each domain in `linkDomains` (one that is not active yet does not answer). It cannot read the entitlements: step 2 is checked by reading the files. It also logs the install id.
- **A start the server refused** (a key of the other environment, a wrong host) is said once in the device's log, `Jiglink: the server refused this app's start (sdk.key_invalid) …`. Nothing more is asked with that key and host; once they are mended, the next start is still the first launch: the app need not be deleted. A release build with the live key over a debug build with the test key is the live environment's first launch too.
- **The integration check.** `getIntegration` for the project and environment (MCP: `get_integration`; in the dashboard, the setup's last step). `association.passed` says the hosts' files name the app; `link.passed` that a test link leads somewhere; `app.passed` that an app with the SDK has started in that environment (true only after the app ran once with the key). `missing` lists what did not pass.
- **The Link tester.** `createLinkTest` with `{"url": "<a link of the project>"}` (MCP: `create_link_test`). For the iPhone rows, `whenInstalled` is `opens_app` when iOS will open the app, and `association.ios` lists `<team>.<bundle>` of each app the host opens.
- On a phone: tap a link of the project; the app opens and shows it with match `direct`. Deferred: delete the app, tap a link, install, start: the link arrives with first session true. With a test key, `resetForTesting()` makes the next start a first launch again. On an iPhone the link comes over the install only through Apple's paste button: press the button on the Bridge page before the install, and tap Paste in the app.
