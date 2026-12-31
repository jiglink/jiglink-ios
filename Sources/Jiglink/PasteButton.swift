#if canImport(UIKit) && canImport(SwiftUI)
  import SwiftUI
  import UIKit
  import UniformTypeIdentifiers

  /// Apple's paste button, which reads the clipboard without asking the person, wired to Jiglink (iOS 16 and later), for
  /// UIKit. Show it when `Jiglink.shared.offersPaste()` says so.
  @available(iOS 16.0, *)
  public final class JiglinkPasteView: UIView {
    private let onFinish: @MainActor @Sendable (Bool) -> Void
    private let onOther: (@MainActor @Sendable (String) -> Void)?

    /// `onFinish`: true when a link was delivered. `onOther`: what was pasted, when it is no address of this project (see
    /// `Jiglink.owns(pasted:)`), so that the app can hand it on, for example to the service Jiglink replaces; then
    /// `onFinish` is not called. Without it such a paste ends as `onFinish(false)`. `background` and `foreground`: the
    /// app's own colours for the button, which iOS still draws; they must contrast, or iOS does not take the tap.
    /// `onFinish` has no default, so that a trailing closure is `onFinish` in Swift 5 as in Swift 6 (Swift 5 matched it
    /// to `onOther`, the last closure).
    public init(
      onFinish: @escaping @MainActor @Sendable (Bool) -> Void,
      onOther: (@MainActor @Sendable (String) -> Void)? = nil,
      background: UIColor? = nil,
      foreground: UIColor? = nil
    ) {
      self.onFinish = onFinish
      self.onOther = onOther
      super.init(frame: .zero)
      pasteConfiguration = UIPasteConfiguration(
        acceptableTypeIdentifiers: [UTType.url.identifier, UTType.plainText.identifier])

      let configuration = UIPasteControl.Configuration()
      configuration.displayMode = .iconAndLabel
      if let background { configuration.baseBackgroundColor = background }
      if let foreground { configuration.baseForegroundColor = foreground }
      let control = UIPasteControl(configuration: configuration)
      // This view itself: the control looks for its target in the responder chain, and keeps no other alive.
      control.target = self
      control.accessibilityIdentifier = "jiglink-paste"
      control.translatesAutoresizingMaskIntoConstraints = false
      addSubview(control)
      NSLayoutConstraint.activate([
        control.leadingAnchor.constraint(equalTo: leadingAnchor), control.trailingAnchor.constraint(equalTo: trailingAnchor),
        control.topAnchor.constraint(equalTo: topAnchor), control.bottomAnchor.constraint(equalTo: bottomAnchor),
      ])
    }

    /// Without a closure: the link comes through `onLink` alone.
    public convenience init() { self.init(onFinish: { _ in }) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("made in code") }

    public override func paste(itemProviders: [NSItemProvider]) {
      let finish = onFinish
      let other = onOther
      guard let provider = itemProviders.first else { return finish(false) }
      _ = provider.loadObject(ofClass: NSString.self) { value, _ in
        let text = value as? String ?? ""
        Task { @MainActor in
          if let other, !text.isEmpty, !Jiglink.shared.owns(pasted: text) { return other(text) }
          finish(await Jiglink.shared.accept(pasted: text))
        }
      }
    }
  }

  /// The same for SwiftUI.
  @available(iOS 16.0, *)
  public struct JiglinkPasteButton: UIViewRepresentable {
    private let onFinish: @MainActor @Sendable (Bool) -> Void
    private let onOther: (@MainActor @Sendable (String) -> Void)?

    private let background: UIColor?
    private let foreground: UIColor?

    /// As `JiglinkPasteView`'s.
    public init(
      onFinish: @escaping @MainActor @Sendable (Bool) -> Void,
      onOther: (@MainActor @Sendable (String) -> Void)? = nil,
      background: UIColor? = nil,
      foreground: UIColor? = nil
    ) {
      self.onFinish = onFinish
      self.onOther = onOther
      self.background = background
      self.foreground = foreground
    }

    /// Without a closure: the link comes through `onLink` alone.
    public init() { self.init(onFinish: { _ in }) }

    public func makeUIView(context: Context) -> JiglinkPasteView {
      JiglinkPasteView(onFinish: onFinish, onOther: onOther, background: background, foreground: foreground)
    }
    public func updateUIView(_ view: JiglinkPasteView, context: Context) {}
  }
#endif
