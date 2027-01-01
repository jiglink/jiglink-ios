# Adding Jiglink to an iOS app

For a coding agent that adds the SDK to a SwiftUI or UIKit app and checks it. Do the steps in order; each ends with how to see it worked. The full guide for people: `https://jiglink.com/developers/sdk-ios`.

## For an agent: ask the person for everything at once

An agent needs four things from the person and can do the rest itself. Ask for all of them in one message:

> 1. **An account.** Sign in at https://jiglink.com/login with your mail address: a code comes by mail. No password, and no card for test links.
> 2. **A project.** Make one for this app, or tell me the name of the one you have.
> 3. **A test key.** In the project, switch to **Test**, open **Settings**, **API keys**, press **New secret key** and tick **Read**, **Write** and **Admin**. Put the key (`jig_sk_test_…`) into the environment variable `JIGLINK_API_KEY`. Do not paste it into this chat or into the code.
> 4. **For an iPhone app, your Apple Team ID:** ten letters and digits, at developer.apple.com, under Account, Membership details.

**What it costs.** Test links work without a card for the first 200 clicks of a project. Live links need a card on file, also in a month that costs nothing: up to 25,000 clicks a month cost $0. All prices: https://jiglink.com/pricing.

**What the agent does with the key.** `getMe` answers the project's id. `getEnvironment` answers the SDK key (`sdkKey`) and the `hosts` that go into the app. `updateEnvironment` sets the apps: the bundle ID with the Team ID, the package name with its SHA-256 fingerprints. `createLink` makes a test link, `createLinkTest` says where it leads, and `getIntegration` says what is still missing. Call them at `https://api.jiglink.com/v1`, or as tools of the MCP server `https://api.jiglink.com/mcp`, where they are named `get_me`, `get_environment` and so on.

## What the project and the app need

- The project's **SDK key** (`jig_pk_test_…` while testing, `jig_pk_live_…` for the App Store) and its **host**: `<project>.test-jiglink.app` in test, `<project>.jiglink.app` in live. Both are in the dashboard, at the foot of the project's Home. Secret keys are elsewhere: Settings → API keys. With an API key, `getEnvironment` (MCP: `get_environment`) answers both, as `sdkKey` and `hosts`. Each host has an alternate, `<project>-alternate.…`, which the app lists too. Never put a secret key (`jig_sk_…`, `jig_org_…`) into an app.
- In the project, the app's **bundle ID with its Apple Team ID** (Settings → General, under All apps, or `updateEnvironment` / `createProject` with an iOS app). Without them iOS does not open the app for a link.
- If the environment has a **custom domain** (`listCustomDomains`, MCP: `list_custom_domains`; or the dashboard's Settings → Custom domain), its name, like `go.example.com`. The app names it twice in step 2: in Associated Domains and in `linkDomains`.

## Requirements

iOS 15 or later, Swift 5.10 or later (Swift 6 language mode works), Xcode 16 or later. No other dependency.

## 1. Install

The SDK is a Swift package at `https://github.com/jiglink/jiglink-ios`; its library product is `Jiglink`.

**Xcode project** (`MyApp.xcodeproj/project.pbxproj`), when you cannot click in Xcode: add four objects and three references. Use any 24-character hexadecimal ids not yet in the file.

```text
/* in objects = { … } */
AA0000000000000000000001 /* XCRemoteSwiftPackageReference */ = {isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/jiglink/jiglink-ios"; requirement = {kind = upToNextMinorVersion; minimumVersion = 0.1.1; }; };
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

**Package.swift**: `.package(url: "https://github.com/jiglink/jiglink-ios", .upToNextMinor(from: "0.1.1"))` and `.product(name: "Jiglink", package: "jiglink-ios")` in the target's dependencies.

**CocoaPods**, by the repository's address (CocoaPods' own index takes no new pods since December 2026): `pod 'Jiglink', :git => 'https://github.com/jiglink/jiglink-ios.git', :tag => '0.1.1'` in the app's target, then `pod install`.

Check: `import Jiglink` resolves in the app's sources.

## 2. Configure

**Associated Domains.**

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

**The key and the host**, once, before the first link: in the `init` of the SwiftUI `App`, or in `application(_:didFinishLaunchingWithOptions:)`.

```swift
Jiglink.configure(key: "jig_pk_test_…", host: "myapp.test-jiglink.app")
```

With a custom domain, configure with options (SwiftUI and UIKit alike). Without `linkDomains`, the app opens for a link on that domain and hears no link:

```swift
var options = Jiglink.Options()
options.linkDomains = ["go.example.com"]
Jiglink.configure(key: "jig_pk_live_…", host: "myapp.jiglink.app", options: options)
```

The SDK takes links only on its project's hosts and on the domains named there, exactly as written, so that the app's own web links stay the app's.

**Links while Jiglink does not answer** (off by default). With the option `deliversFromAddress`, a long link (its values in its address, no code) that opened the app is delivered from its address when Jiglink does not answer within 2 seconds, fails, or there is no network; the opening is reported later and not delivered again. Set `options.deliversFromAddress = true` in the options above. Short links and deferred links still wait. Leave it off when the environment requires signed links (`signedLinks` of `getEnvironment`): only Jiglink can check a signature.

Check: `CODE_SIGN_ENTITLEMENTS` names an existing file, and the file is a valid plist (`plutil -lint MyApp/MyApp.entitlements`).

## 3. Listen

SwiftUI: hand every address the system gives to the SDK, and start when the first view appears. `LinkModel` is in step 4. If the app has its own `App` and `ContentView`, keep them and add the `init`, the model and the three modifiers on the root view.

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
```

UIKit: the scene delegate in step 4.

What the listener hears:

- every link, each once, on the main thread: the one that opened the app, the one from before the install (deferred), each later one, and one that arrived before `start(onLink:)`;
- `nil` once per start that brought none, at the latest after 5 seconds.

A `DeepLink` has `url`, `data` (`[String: String]`), `structured` (`[String: JSONValue]?`, nested JSON), `matchType` (`.direct`, `.referrer`, `.exact`, `.bestEffort`, `.unknown`), `isFirstSession`, `withheld` (names left out of an uncertain match), `clickedAt`, `secondsSinceClick`, `signalsAgreed`, `branchParameters` (Branch's words).

Also on `Jiglink.shared`: `firstLink()`, `latestLink()`, `resolve(url:)` (a scanned link's data; nothing counted), `installId()`, `resetForTesting()` (test keys only) and `eraseMyData()` (the person's right to erasure; afterwards the install is new).

Check: the app builds once step 4 is written.

## 4. Open the right screen

A link names its screen in `$deeplink_path`; its other values stand beside it in `data`. The sample opens event 42 for a link made with `{"$deeplink_path": "/event", "event": "42"}`. Use the app's own router and its own paths, and log a path the app does not know. Ask the person which screens links should open when the repository does not say it.

SwiftUI, with `NavigationStack` (iOS 16 or later; for iOS 15 show the chosen `Screen` with the navigation the app has):

```swift
enum Screen: Hashable {
  case event(id: String)
  case welcome
}

@MainActor
final class LinkModel: ObservableObject {
  @Published var path: [Screen] = []
  private var started = false

  func start() {
    if started { return }
    started = true
    Jiglink.shared.start { link in
      if let link { self.open(link) } // nil: this start brought no link
    }
  }

  private func open(_ link: DeepLink) {
    switch link.data["$deeplink_path"] {
    case "/event": path = [.event(id: link.data["event"] ?? "")]
    case "/welcome": path = [.welcome]
    case let unknown: print("Jiglink: this app has no screen for", unknown ?? "a link without $deeplink_path")
    }
  }
}

struct ContentView: View {
  @ObservedObject var links: LinkModel

  var body: some View {
    NavigationStack(path: $links.path) {
      Text("Home")
        .navigationDestination(for: Screen.self) { screen in
          switch screen {
          case .event(let id): Text("Event \(id)")
          case .welcome: Text("Welcome")
          }
        }
    }
  }
}
```

UIKit, the scene delegate (an app without scenes hands over the same from `application(_:continue:restorationHandler:)` and `application(_:open:options:)`, and a SwiftUI app with `@UIApplicationDelegateAdaptor` may configure in its delegate):

```swift
import Jiglink
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
  var window: UIWindow?
  private static var started = false

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    for activity in connectionOptions.userActivities { Jiglink.shared.handle(userActivity: activity) }
    for context in connectionOptions.urlContexts { Jiglink.shared.handle(url: context.url) }
    if Self.started { return }
    Self.started = true
    Jiglink.shared.start { [weak self] link in
      if let link { self?.open(link) } // nil: this start brought no link
    }
  }

  private func open(_ link: DeepLink) {
    let home = window?.rootViewController as? UINavigationController

    switch link.data["$deeplink_path"] {
    case "/event": home?.pushViewController(EventViewController(id: link.data["event"] ?? ""), animated: true)
    case "/welcome": home?.pushViewController(WelcomeViewController(), animated: true)
    case let unknown: print("Jiglink: this app has no screen for", unknown ?? "a link without $deeplink_path")
    }
  }

  func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    Jiglink.shared.handle(userActivity: userActivity)
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    for context in URLContexts { Jiglink.shared.handle(url: context.url) }
  }
}
```

Does a screen need a signed-in person? Keep the screen in a variable and open it after the sign-in: a link is heard once.

Check: the app builds, and a start without a link shows the app's first screen as before.

## 5. The paste button

**Do not skip this step: without it no link survives an install on an iPhone**, unless the app reads the clipboard itself or best-effort matching is switched on for iOS (off by default). The App Store hands no link over, so the Bridge page copies the link, and Apple's paste button brings it into the app: an exact match. Add this view:

```swift
struct PasteLinkButton: View {
  @State private var offered = false

  var body: some View {
    VStack {
      if #available(iOS 16.0, *), offered {
        JiglinkPasteButton(onFinish: { _ in
          Task { offered = await Jiglink.shared.offersPaste() }
        })
        .frame(width: 180, height: 50)
      }
    }
    .task { offered = await Jiglink.shared.offersPaste() }
  }
}
```

Put it on the first screen people see, for example `VStack(spacing: 16) { Text("Home"); PasteLinkButton() }` in the `ContentView` above. It shows itself only when there is something to paste (iOS 16 or later); the link comes to the listener with match `exact`, once. In UIKit the same button is `JiglinkPasteView`. `background` and `foreground` give it the app's colours, which must contrast. An app that moves from another service takes what is no address of the project (`owns(pasted:)`) in `onOther`, hands it to that service's SDK, and turns the old SDK's own clipboard read off: one button, no question from iOS.

Check: the button's view is on the first screen. It stays hidden at an ordinary start; that is right.

## 6. Check

- **The SDK's own check.** In a debug build, run `await Jiglink.shared.validateIntegration()` and print or show the result, for example in `.task { for problem in await Jiglink.shared.validateIntegration() { print("Jiglink:", problem) } }`. An empty list is right. It checks the key's shape, that the key belongs to the host, that both hosts serve an association file naming this bundle ID, and the same of each domain in `linkDomains` (one that is not active yet does not answer). It cannot read the entitlements: step 2 is checked by reading the files. It also logs the install id.
- **A start the server refused** (a key of the other environment, a wrong host) is said once in the device's log, `Jiglink: the server refused this app's start (sdk.key_invalid) …`. Nothing more is asked with that key and host; once they are mended, the next start is still the first launch: the app need not be deleted. A release build with the live key over a debug build with the test key is the live environment's first launch too.
- **The integration check.** `getIntegration` for the project and environment (MCP: `get_integration`; in the dashboard, the setup's last step). `association.passed` says the hosts' files name the app; `link.passed` that a test link leads somewhere; `app.passed` that an app with the SDK has started in that environment (true only after the app ran once with the key). `missing` lists what did not pass.
- **The Link tester.** `createLinkTest` with `{"url": "<a link of the project>"}` (MCP: `create_link_test`). For the iPhone rows, `whenInstalled` is `opens_app` when iOS will open the app, and `association.ios` lists `<team>.<bundle>` of each app the host opens.
- On a phone: tap a link of the project in Messages or Notes; the app opens on the right screen, with match `direct`. Safari opens instead? Delete the app and install it again, because iOS reads the association file at the install, from a copy of Apple's that can be a day old; then `https://jiglink.com/developers/universal-links-open-safari`. Deferred: delete the app, tap a link, install, start: the link arrives with first session true. With a test key, `resetForTesting()` makes the next start a first launch again. On an iPhone the link comes over the install only through Apple's paste button: press the button on the Bridge page before the install, and tap Paste in the app.
