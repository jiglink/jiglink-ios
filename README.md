# Jiglink for iOS

Jiglink is a deep linking service for iOS and Android apps: one link opens the right screen of your app, also when the app has to be installed first (deferred deep linking). This is its SDK for iOS: your app hears the link that opened it, and the link that was tapped before the app was installed.

**What you need:** a free project at [jiglink.com](https://jiglink.com/login). Test links work without a card for a project's first 200 clicks. Live links need a card on file, also in a month that costs $0: a month of up to 25,000 clicks costs $0, one of up to 300,000 costs $9 ([prices](https://jiglink.com/pricing)).

**Lowest versions:** iOS 15, Swift 5.10, Xcode 16. No other dependency.

## Install

In Xcode: File → Add Package Dependencies…, enter `https://github.com/jiglink/jiglink-ios`, and add the library `Jiglink` to your app's target. In a `Package.swift`:

```swift
.package(url: "https://github.com/jiglink/jiglink-ios", .upToNextMinor(from: "0.1.1"))
```

With CocoaPods, in the `Podfile`:

```ruby
pod 'Jiglink', :git => 'https://github.com/jiglink/jiglink-ios.git', :tag => '0.1.1'
```

In the app's entitlements (Signing & Capabilities, Associated Domains), the project's two hosts:

```xml
<key>com.apple.developer.associated-domains</key>
<array>
  <string>applinks:myapp.test-jiglink.app</string>
  <string>applinks:myapp-alternate.test-jiglink.app</string>
</array>
```

## Use

A whole SwiftUI app: it configures the SDK, hears every link, reads the place to open, and offers Apple's paste button to a new install.

```swift
import Jiglink
import SwiftUI

@main
struct MyApp: App {
  @State private var place = "Waiting for a link"
  @State private var offersPaste = false

  init() {
    Jiglink.configure(key: "jig_pk_test_…", host: "myapp.test-jiglink.app")
  }

  var body: some Scene {
    WindowGroup {
      VStack {
        Text(place)
        if #available(iOS 16.0, *), offersPaste {
          JiglinkPasteButton(onFinish: { _ in offersPaste = false })
            .frame(width: 180, height: 50)
        }
      }
      .onOpenURL { Jiglink.shared.handle(url: $0) }
      .task {
        Jiglink.shared.start { link in
          // nil: this start brought no link.
          place = link.map { $0.data["$deeplink_path"] ?? $0.url } ?? "No link"
        }
        offersPaste = await Jiglink.shared.offersPaste()
      }
    }
  }
}
```

The key and the host stand at the foot of your project's Home in the [dashboard](https://jiglink.com/login). The app lists both of the project's hosts: `myapp` and `myapp-alternate`.

## How a link survives the install

- **iOS:** the App Store hands nothing over, so the Bridge page copies the link and the person brings it into the app with Apple's paste button, without a question from iOS (iOS 16 and later). A certain match.

Without either, Jiglink can compare the network and the device of recent taps: a guess, marked as one (`.bestEffort`). It is on for Android and off for iOS, until you change it in the project's settings.

## More

- [The guide for iOS](https://jiglink.com/developers/sdk-ios), step by step: custom domains, live and test builds, the checks. [All guides](https://jiglink.com/developers).
- [The API's reference](https://jiglink.com/developers/reference), for a backend that makes links, and [prices](https://jiglink.com/pricing).
- [`AGENTS.md`](https://github.com/jiglink/jiglink-ios/blob/main/AGENTS.md): the same for a coding agent that adds the SDK to your app.
- [The source](https://github.com/jiglink/jiglink-ios), under the MIT license. It is developed elsewhere and copied there at each release.
- Questions and bugs: an issue in that repository, or hello@jiglink.com. A security problem: to that address, not as an issue.
