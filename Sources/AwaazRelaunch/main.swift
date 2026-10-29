import Foundation

// AwaazRelaunch <app bundle>: started by the app at launch (CrashRelaunch, in the Awaaz
// target) from Contents/Helpers, it waits for the app, its parent, to end and opens the bundle
// again if it crashed. See RelaunchWatch and RelaunchPolicy.
guard CommandLine.arguments.count == 2,
    let watch = RelaunchWatch.live(bundle: URL(filePath: CommandLine.arguments[1]))
else { exit(64) }
watch.run()
