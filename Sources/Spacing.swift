import Foundation

struct Spacing: Equatable {
  // Tests use a fresh preferences suite, never the real global domain.
  #if ISOLATED_TESTS
    static let testID = "local.NotchShelf.tests." + UUID().uuidString
    static var domain: CFString { testID as CFString }
  #else
    static var domain: CFString { kCFPreferencesAnyApplication }
  #endif
  var space: Int?
  var padding: Int?
  static let keys = ["NSStatusItemSpacing", "NSStatusItemSelectionPadding"]
  static func current() -> Self {
    let values = keys.map {
      (CFPreferencesCopyValue(
        $0 as CFString, Self.domain, kCFPreferencesCurrentUser,
        kCFPreferencesCurrentHost) as? NSNumber)?.intValue
    }
    return Self(space: values[0], padding: values[1])
  }
  func commit() -> Bool {
    for (key, number) in zip(Self.keys, [space, padding]) {
      CFPreferencesSetValue(
        key as CFString, number.map { NSNumber(value: $0) }, Self.domain,
        kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
    return CFPreferencesSynchronize(
      Self.domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
      && Self.current() == self
  }
}
