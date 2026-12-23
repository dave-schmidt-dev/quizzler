import SwiftUI
import UIKit
import XCTest

/// Hosts a SwiftUI screen inside the headless test app and reads it the way
/// VoiceOver would: through the accessibility tree UIKit publishes.
///
/// This lets a unit test assert labels, values, sizes and order, and activate
/// a control, without XCUITest and without taking over a screen (INV-14).
@MainActor
final class HostedScreen {
    /// One accessibility element, read once.
    struct Element {
        let object: NSObject
        let identifier: String
        let label: String
        let value: String
        let traits: UIAccessibilityTraits
        let frame: CGRect
    }

    enum HostError: Error, CustomStringConvertible {
        case neverAppeared(String, onScreen: [String])
        case notActivated(String)

        var description: String {
            switch self {
            case .neverAppeared(let name, let onScreen): "\(name) never appeared; on screen: \(onScreen)"
            case .notActivated(let name): "\(name) refused activation"
            }
        }
    }

    /// How long to wait before calling something missing. Only a failure costs
    /// this much, and other work on the machine can slow a test tenfold.
    nonisolated static let patience: TimeInterval = 30

    private let window: UIWindow

    init(
        _ view: some View,
        size: CGSize = CGSize(width: 393, height: 852),
        contentSize: UIContentSizeCategory = .large
    ) async throws {
        try await Self.startAccessibility()
        let scene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene"
        )
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.traitOverrides.preferredContentSizeCategory = contentSize
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        window.layoutIfNeeded()
    }

    /// Takes the screen down so its tasks and timers stop with the test.
    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }

    var bounds: CGRect { window.bounds }

    /// Every accessibility element on screen, in reading order.
    var elements: [Element] {
        var found: [Element] = []
        Self.collect(from: window, into: &found)
        return found
    }

    /// The first element whose identifier or label is `name`.
    func find(_ name: String) -> Element? {
        let all = elements
        return all.first { $0.identifier == name } ?? all.first { $0.label == name }
    }

    func exists(_ name: String) -> Bool { find(name) != nil }

    /// Waits for `name`, then returns it.
    @discardableResult
    func require(_ name: String, timeout: TimeInterval = HostedScreen.patience) async throws -> Element {
        if await wait(timeout: timeout, until: { self.exists(name) }), let element = find(name) { return element }
        throw HostError.neverAppeared(name, onScreen: elements.map { $0.identifier.isEmpty ? $0.label : $0.identifier })
    }

    /// Waits for `name`, then activates it as a VoiceOver double tap would.
    func tap(_ name: String) async throws {
        try await require(name)
        // The tab bar publishes each button twice, and only one of them acts.
        let matches = elements.filter { $0.identifier == name || $0.label == name }
        guard matches.contains(where: { Self.activate($0.object) }) else { throw HostError.notActivated(name) }
        await settle()
    }

    /// Picks `option` from the menu picker called `name`. An open menu answers
    /// only real touches, so this performs the menu's own action.
    func choose(_ option: String, from name: String) async throws {
        let target = try await require(name).frame
        var offered: [UIAction] = []
        func gather(_ menu: UIMenu) {
            for child in menu.children {
                if let action = child as? UIAction { offered.append(action) }
                if let submenu = child as? UIMenu { gather(submenu) }
            }
        }
        func search(_ view: UIView) {
            if let button = view as? UIButton, let menu = button.menu,
               button.convert(button.bounds, to: nil).intersects(target) { gather(menu) }
            view.subviews.forEach(search)
        }
        search(window)
        guard let action = offered.first(where: { $0.title == option }) else {
            throw HostError.neverAppeared(option, onScreen: offered.map(\.title))
        }
        action.performWithSender(nil, target: nil)
        await settle()
    }

    /// Scrolls the tallest scroll view to its end, or back to its start.
    /// Returns how far the content moved.
    @discardableResult
    func scroll(toEnd: Bool = true) async -> CGFloat {
        var tallest: UIScrollView?
        func search(_ view: UIView) {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > tallest?.contentSize.height ?? 0 {
                tallest = scroll
            }
            view.subviews.forEach(search)
        }
        search(window)
        guard let tallest else { return 0 }
        let inset = tallest.adjustedContentInset
        let end = max(-inset.top, tallest.contentSize.height + inset.bottom - tallest.bounds.height)
        let start = tallest.contentOffset.y
        tallest.setContentOffset(CGPoint(x: tallest.contentOffset.x, y: toEnd ? end : -inset.top), animated: false)
        await settle()
        return tallest.contentOffset.y - start
    }

    /// Closes the sheet or popover on top, as a swipe down or an outside tap would.
    func dismissPresented() async {
        var top = window.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.presentingViewController?.dismiss(animated: false)
        await settle()
    }

    /// Polls `condition` until it holds or `timeout` passes.
    func wait(timeout: TimeInterval = HostedScreen.patience, until condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            guard Date() < deadline else { return false }
            await settle()
        }
        return true
    }

    private func settle() async {
        try? await Task.sleep(for: .milliseconds(30))
        window.layoutIfNeeded()
    }

    private static var accessibilityStarted = false

    /// SwiftUI builds its accessibility tree only while an assistive client is
    /// active, and a headless test has none. These are the switches XCUITest
    /// itself uses; they live in a system library, so they are looked up at run
    /// time and only ever in the test bundle.
    private static func startAccessibility() async throws {
        guard !accessibilityStarted else { return }
        let library = try XCTUnwrap(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW), "no accessibility library")
        for name in ["_AXSSetAutomationEnabled", "_AXSApplicationAccessibilitySetEnabled"] {
            let symbol = try XCTUnwrap(dlsym(library, name), "missing \(name)")
            typealias Switch = @convention(c) (Bool) -> Void
            unsafeBitCast(symbol, to: Switch.self)(true)
        }
        accessibilityStarted = true
        try await Task.sleep(for: .milliseconds(200))
    }

    /// SwiftUI controls answer `accessibilityActivate()`. The UIKit tab buttons
    /// SwiftUI borrows expect a touch, so they get the event it would send.
    private static func activate(_ object: NSObject) -> Bool {
        if object.accessibilityActivate() { return true }
        guard let control = object as? UIControl else { return false }
        control.sendActions(for: .touchUpInside)
        return true
    }

    private static func collect(from node: NSObject, into found: inout [Element]) {
        if node.accessibilityElementsHidden { return }
        if let view = node as? UIView, view.isHidden || view.alpha == 0 { return }
        if node.isAccessibilityElement {
            found.append(Element(
                object: node,
                identifier: (node as? UIAccessibilityIdentification)?.accessibilityIdentifier
                    ?? node.value(forKey: "accessibilityIdentifier") as? String ?? "",
                label: node.accessibilityLabel ?? "",
                value: node.accessibilityValue ?? "",
                traits: node.accessibilityTraits,
                frame: node.accessibilityFrame
            ))
            return
        }
        if let children = node.accessibilityElements {
            children.compactMap { $0 as? NSObject }.forEach { collect(from: $0, into: &found) }
        } else if let view = node as? UIView {
            view.subviews.forEach { collect(from: $0, into: &found) }
        }
    }
}
