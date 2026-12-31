# Jiglink for iOS

Deep links that survive the install: the link that opened your app, and the one that was tapped before the app was installed. iOS 15 and later, Swift 5.10 and later, no other dependency.

## Install

In Xcode: File → Add Package Dependencies…, enter `https://github.com/jiglink/jiglink-ios`, and add the library `Jiglink` to your app's target. In a `Package.swift`:

```swift
.package(url: "https://github.com/jiglink/jiglink-ios", .upToNextMinor(from: "0.1.0"))
```

With CocoaPods, in the `Podfile`:

```ruby
pod 'Jiglink', :git => 'https://github.com/jiglink/jiglink-ios.git', :tag => '0.1.0'
```

## Use

```swift
import Jiglink
import SwiftUI

@main
struct MyApp: App {
  init() {
    Jiglink.configure(key: "jig_pk_test_…", host: "myapp.test-jiglink.app")
  }

  var body: some Scene {
    WindowGroup {
      ContentView()
        .onOpenURL { Jiglink.shared.handle(url: $0) }
    }
  }
}
```

The key and the host stand on your project's Home in the [dashboard](https://jiglink.com). Associated Domains, listening for links, the paste button and the checks are in the guide.

## More

- [The guide](https://jiglink.com/developers/sdk-ios), step by step, and [all of the documentation](https://jiglink.com/developers).
- [`AGENTS.md`](https://github.com/jiglink/jiglink-ios/blob/main/AGENTS.md): the same for a coding agent that adds the SDK to your app.
- Questions and bugs: an issue in this repository, or hello@jiglink.com. A security problem: to that address, not as an issue.

The code is under the MIT license. It is developed elsewhere and copied here at each release.
