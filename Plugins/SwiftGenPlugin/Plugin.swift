//
// SwiftGenPlugin
// Copyright © 2022 SwiftGen
// MIT Licence
//

import Foundation
import PackagePlugin

@main
struct SwiftGenPlugin: BuildToolPlugin {
  func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
    let fileManager = FileManager.default

    // Possible paths where there may be a config file (root of package, target dir.)
    let root = context.package.directoryURL.standardizedFileURL
    let source = target.directoryURL.standardizedFileURL
    let directories = root.path == source.path ? [root] : [root, source]
    let configurations = directories
      .map { $0.appending(path: "swiftgen.yml") }
      .filter { fileManager.fileExists(atPath: $0.path) }

    // Validate paths list
    guard validate(configurations: configurations, target: target) else {
      return []
    }

    // Clear the SwiftGen plugin's directory (in case of dangling files)
    fileManager.forceClean(directory: context.pluginWorkDirectoryURL)

    return try configurations.enumerated().map { index, configuration in
      let output = try outputDirectory(in: context.pluginWorkDirectoryURL, index: index, count: configurations.count)
      return try .swiftgen(using: configuration, context: context, target: target, output: output)
    }
  }
}

#if canImport(XcodeProjectPlugin)
import XcodeProjectPlugin

extension SwiftGenPlugin: XcodeBuildToolPlugin {
  func createBuildCommands(context: XcodePluginContext, target: XcodeTarget) throws -> [Command] {
    let fileManager = FileManager.default

    let project = context.xcodeProject.directoryURL.standardizedFileURL
    let shared = project.appending(path: "swiftgen.yml")
    var local = Set<URL>()
    var searched = Set<String>()
    for input in target.inputFiles where input.type == .source || input.type == .resource {
      var directory = input.url.standardizedFileURL.deletingLastPathComponent()
      // A visited directory has already contributed its nearest configuration.
      while directory.path.hasPrefix(project.path + "/"), searched.insert(directory.path).inserted {
        let config = directory.appending(path: "swiftgen.yml")
        if fileManager.fileExists(atPath: config.path) {
          local.insert(config)
          break
        }
        directory.deleteLastPathComponent()
      }
    }
    let configurations = (fileManager.fileExists(atPath: shared.path) ? [shared] : [])
      + local.filter { $0.path != shared.path }.sorted { $0.path < $1.path }

    // Validate paths list
    guard validate(configurations: configurations, target: target) else {
      return []
    }

    // Clear the SwiftGen plugin's directory (in case of dangling files)
    fileManager.forceClean(directory: context.pluginWorkDirectoryURL)

    return try configurations.enumerated().map { index, configuration in
      let output = try outputDirectory(in: context.pluginWorkDirectoryURL, index: index, count: configurations.count)
      return try .swiftgen(using: configuration, context: context, target: target, output: output)
    }
  }
}
private extension XcodeTarget {
  var productModuleName: String {
    // Xcode's default is $(PRODUCT_NAME:c99extidentifier). Its plugin API exposes the product name.
    let productName = product?.name ?? displayName
    return productName.unicodeScalars
      .enumerated()
      .map { index, scalar in
        let allowed = index == 0 ? CharacterSet.letters : CharacterSet.alphanumerics
        return allowed.contains(scalar) ? String(scalar) : "_"
      }
      .joined()
  }
}

#endif

// MARK: - Helpers

private extension SwiftGenPlugin {
  // Xcode registers every generated file for every prebuild output directory.
  // Separate directories prevent two configurations from registering the same files twice.
  func outputDirectory(in root: URL, index: Int, count: Int) throws -> URL {
    guard count > 1 else { return root }
    let directory = root.appending(path: "config-\(index)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
  }

  /// Validate the given list of configurations
  func validate(configurations: [URL], target: Target) -> Bool {
    guard !configurations.isEmpty else {
      Diagnostics.error("""
      No SwiftGen configurations found for target \(target.name). If you would like to generate sources for this \
      target include a `swiftgen.yml` in the target's source directory, or include a shared `swiftgen.yml` at the \
      package's root.
      """)
      return false
    }

    return true
  }

#if canImport(XcodeProjectPlugin)
  func validate(configurations: [URL], target: XcodeTarget) -> Bool {
    guard !configurations.isEmpty else {
      Diagnostics.error("""
        No SwiftGen configurations found for target \(target.displayName). Include a `swiftgen.yml` at the Xcode \
        project root or in a directory containing the target's sources.
        """)
      return false
    }

    return true
  }
#endif
}

private extension Command {
  static func swiftgen(
    using configuration: URL, context: PluginContext, target: Target, output: URL
  ) throws -> Command {
    .prebuildCommand(
      displayName: "SwiftGen BuildTool Plugin",
      executable: try context.tool(named: "swiftgen").url,
      arguments: [
        "config",
        "run",
        "--verbose",
        "--config", configuration.path
      ],
      environment: [
        "PROJECT_DIR": context.package.directoryURL.path,
        "TARGET_NAME": target.name,
        "PRODUCT_MODULE_NAME": target.moduleName,
        "DERIVED_SOURCES_DIR": output.path
      ],
      outputFilesDirectory: output
    )
  }

#if canImport(XcodeProjectPlugin)
  static func swiftgen(
    using configuration: URL, context: XcodePluginContext, target: XcodeTarget, output: URL
  ) throws -> Command {
    .prebuildCommand(
      displayName: "SwiftGen BuildTool Plugin",
      executable: try context.tool(named: "swiftgen").url,
      arguments: [
        "config",
        "run",
        "--verbose",
        "--config", configuration.path
      ],
      environment: [
        "PROJECT_DIR": context.xcodeProject.directoryURL.path,
        "TARGET_NAME": target.displayName,
        "PRODUCT_MODULE_NAME": target.productModuleName,
        "DERIVED_SOURCES_DIR": output.path
      ],
      outputFilesDirectory: output
    )
  }
#endif
}

private extension FileManager {
  /// Re-create the given directory
  func forceClean(directory: URL) {
    try? removeItem(at: directory)
    try? createDirectory(at: directory, withIntermediateDirectories: false)
  }
}

extension Target {
  /// Try to access the underlying `moduleName` property
  /// Falls back to target's name
  var moduleName: String {
    switch self {
    case let target as SourceModuleTarget:
      return target.moduleName
    default:
      return ""
    }
  }
}
