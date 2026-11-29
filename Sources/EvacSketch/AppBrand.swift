import AppKit

enum AppBrand {
    static let name = "安疏图"
    static let englishName = "EvacPlan"
    static let fullName = "\(name)（\(englishName)）"

    @MainActor static let icon: NSImage? = {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "AppIcon", withExtension: "icns") else { return nil }
        return NSImage(contentsOf: url)
    }()
}
