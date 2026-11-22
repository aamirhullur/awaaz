import Foundation

// ADR 0012 D41
guard CommandLine.arguments.count == 2,
    let watch = RelaunchWatch.live(bundle: URL(filePath: CommandLine.arguments[1]))
else { exit(64) }
watch.run()
