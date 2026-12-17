// acp-keypad: the Tartarus keypad without Hammerspoon
// (openspec/changes/native-swift-paseo). Installed and switched with
// scripts/keypad-native.sh, which runs it as a LaunchAgent.
//
//   acp-keypad --repo <agent-control-plane checkout>
//   acp-keypad restore        (keys type again, lights off; for rollback)
//
// Exactly one program may own the keypad: this one runs only while
// config/local/keypad-owner says "native", and init.lua skips the
// Hammerspoon keypad modules in that case.
import AppKit
import ApplicationServices
import IOKit.hid
import KeypadCore

signal(SIGPIPE, SIG_IGN)
let args = Array(CommandLine.arguments.dropFirst())

if args.first == "restore" {
  let device = Tartarus()
  _ = device.start()
  RunLoop.main.run(until: Date().addingTimeInterval(0.3))
  device.restore()
  print("restored")
  exit(0)
}

guard let repoIndex = args.firstIndex(of: "--repo"), repoIndex + 1 < args.count else {
  FileHandle.standardError.write(Data("usage: acp-keypad --repo <dir> | restore\n".utf8))
  exit(64)
}
let repo = URL(fileURLWithPath: args[repoIndex + 1])
let ownerFile = repo.appendingPathComponent("config/local/keypad-owner")
let owner = (try? String(contentsOf: ownerFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
guard owner == "native" else {
  // Exit 0 so launchd (KeepAlive SuccessfulExit=false) does not restart it.
  log("not the keypad owner (owner=\(owner ?? "unset")), exiting")
  exit(0)
}

// One instance only.
let lockPath = FileManager.default.homeDirectoryForCurrentUser
  .appendingPathComponent("Library/Application Support/agent-control-plane")
try? FileManager.default.createDirectory(at: lockPath, withIntermediateDirectories: true)
let lockFD = open(lockPath.appendingPathComponent("keypad.lock").path, O_CREAT | O_RDWR, 0o600)
if lockFD < 0 || flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
  log("another acp-keypad is running, exiting")
  exit(0)
}

let configURL = repo.appendingPathComponent("config/local/keypad.json")
var config = KeypadConfig()
if let data = try? Data(contentsOf: configURL) {
  do { config = try JSONDecoder().decode(KeypadConfig.self, from: data) } catch { log("error config: \(error)") }
} else {
  log("no config/local/keypad.json; slots work without lead fallback or deep links")
}

let home = NSHomeDirectory()
let paseoPath = config.paseoPath ?? firstExisting([
  "\(home)/.local/bin/paseo", "/Applications/Paseo.app/Contents/Resources/bin/paseo",
]) ?? "\(home)/.local/bin/paseo"
let nodePath = config.nodePath ?? firstExisting(["/opt/homebrew/bin/node", "/usr/local/bin/node"])
let bridgeScript = repo.appendingPathComponent("gateway/src/bridge.ts").path
let sdkInstalled = FileManager.default.fileExists(atPath: repo.appendingPathComponent("gateway/node_modules/@getpaseo/client").path)
let provider = Provider(setting: config.provider)
let bridge = (provider == .paseo && nodePath != nil && sdkInstalled) ? Bridge(node: nodePath!, script: bridgeScript) : nil

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// Permissions this helper needs as its own program (not inherited from
// Hammerspoon): Input Monitoring to read the keypad, Accessibility to post
// shortcuts and read the Paseo window title.
let listen = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
let post = CGRequestPostEventAccess()
let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
log("permissions listen=\(listen) post=\(post) accessibility=\(trusted)")

let device = Tartarus()
let control: KeypadControl
switch provider {
case .paseo:
  control = Control(config: config, device: device, cli: PaseoCLI(path: paseoPath), bridge: bridge)
case .orca:
  let orcaPath = config.orcaPath ?? "/Applications/Orca.app/Contents/Resources/bin/orca"
  control = OrcaControl(config: config, device: device, cli: PaseoCLI(path: orcaPath, name: "orca", logsErrors: false, exactArguments: true))
}
log("provider=\(provider.rawValue)")
control.start()
let opened = device.start()
log("hid open=0x\(String(UInt32(bitPattern: opened), radix: 16))")

var signalSources: [DispatchSourceSignal] = []
for sig in [SIGINT, SIGTERM, SIGHUP] {
  signal(sig, SIG_IGN)
  let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
  source.setEventHandler {
    log("signal \(sig)")
    control.stop()
    exit(0)
  }
  source.resume()
  signalSources.append(source)
}
// SIGUSR1 writes a state line to the log (scripts/keypad-native.sh status).
signal(SIGUSR1, SIG_IGN)
let usr1 = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)
usr1.setEventHandler { log("state \(control.debugState)") }
usr1.resume()

app.run()
