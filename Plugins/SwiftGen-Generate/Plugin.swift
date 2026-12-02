//
// SwiftGenPlugin
// Copyright © 2022 SwiftGen
// MIT Licence
//

import Foundation
import PackagePlugin

@main
struct SwiftGenPlugin: CommandPlugin {
  func performCommand(context: PluginContext, arguments: [String]) async throws {
    let swiftgen = try context.tool(named: "swiftgen")
    var options = ArgumentExtractor(arguments)
    let selectedTargets = options.extractOption(named: "target")
    let sourceTargets = context.package.targets.compactMap { $0 as? SourceModuleTarget }
    let toolArguments = options.remainingArguments
    let verbosity = ["--quiet", "-q", "--normal", "--verbose", "-v"]
    if let first = toolArguments.first(where: { !verbosity.contains($0) }) {
      let configShortcut = first == "--config" || first == "-c" || first.hasPrefix("--config=")
      let arguments = configShortcut ? ["config", "run"] + toolArguments : toolArguments
      if let name = selectedTargets.first {
        guard Set(selectedTargets).count == 1 else {
          Diagnostics.error("Manual SwiftGen commands accept a single --target.")
          return
        }
        guard let target = sourceTargets.first(where: { $0.name == name }) else {
          Diagnostics.error("Unknown SwiftGen source target: \(name)")
          return
        }
        try swiftgen.run(arguments: arguments, environment: env(context: context, target: target))
      } else {
        try swiftgen.run(arguments: arguments, environment: env(context: context))
      }
      return
    }

    let fileManager = FileManager.default

    let root = context.package.directoryURL.standardizedFileURL
    let configuration = root.appending(path: "swiftgen.yml")
    if fileManager.fileExists(atPath: configuration.path) {
      try swiftgen.run(configuration, verbosity: toolArguments, environment: env(context: context))
    }

    // check each target
    for target in sourceTargets where selectedTargets.isEmpty || selectedTargets.contains(target.name) {
      let directory = target.directoryURL.standardizedFileURL
      guard directory.path != root.path else { continue }
      let configuration = directory.appending(path: "swiftgen.yml")
      if fileManager.fileExists(atPath: configuration.path) {
        try swiftgen.run(configuration, verbosity: toolArguments, environment: env(context: context, target: target))
      }
    }
  }
}

private extension SwiftGenPlugin {
  // Environment content for correct code generation
  func env(context: PluginContext, target: SourceModuleTarget? = nil) -> [String: String] {
    [
      "PROJECT_DIR": context.package.directoryURL.path,
      "TARGET_NAME": target?.name ?? "",
      "PRODUCT_MODULE_NAME": target?.moduleName ?? "",
      "DERIVED_SOURCES_DIR": context.pluginWorkDirectoryURL.path
    ]
  }
}

private extension PluginContext.Tool {
  /// Invoke the tool with the given configuration
  func run(_ configuration: URL, verbosity: [String], environment: [String: String]) throws {
    try run(
      arguments: [
        "config",
        "run",
        "--config",
        configuration.path
      ] + verbosity,
      environment: environment
    )
  }

  /// Invoke the tool with given list of arguments
  func run(arguments: [String], environment: [String: String]) throws {
    let task = Process()
    task.executableURL = url
    task.arguments = arguments
    task.environment = environment

    try task.run()
    task.waitUntilExit()

    // Check whether the subprocess invocation was successful.
    if task.terminationReason == .exit && task.terminationStatus == 0 {
      // do something?
    } else {
      let problem = "\(task.terminationReason):\(task.terminationStatus)"
      Diagnostics.error("\(name) invocation failed: \(problem)")
    }
  }
}
