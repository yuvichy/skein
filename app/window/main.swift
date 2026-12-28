import AppKit

// A second one goes quietly.
guard let only = OnlyOne(NSTemporaryDirectory() + "io.github.yuvichy.notch-hub.lock") else { exit(0) }
let app = NSApplication.shared, delegate = App(home: NSHomeDirectory(), autopilot: NSHomeDirectory() + "/.local/bin/autopilot", cleaner: .claude, accounts: .claude)
app.setActivationPolicy(.accessory)
HubPanel.staysHidden = false
app.delegate = delegate
withExtendedLifetime((only, delegate)) { app.run() }
