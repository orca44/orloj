import AppKit

MainActor.assumeIsolated {
    let args = CommandLine.arguments
    if args.contains("--snapshot") || args.contains("--icon") || args.contains("--orb") {
        Prefs.register()
        Snapshot.run(args)
        exit(0)
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
