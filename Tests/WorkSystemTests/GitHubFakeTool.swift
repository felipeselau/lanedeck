import Foundation

final class FakeGitHubTool {
    struct Call {
        var arguments: [String]
        var environment: Set<String>
        var directory: String

        var fields: [String: String] {
            var found: [String: String] = [:]
            for (flag, value) in zip(arguments, arguments.dropFirst()) where flag == "-f" {
                let parts = value.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                found[String(parts[0])] = String(parts[1])
            }
            return found
        }
        var query: String { fields["query"] ?? "" }
        var variables: [String: String] { fields.filter { $0.key != "query" } }
    }

    let folder: URL
    let tool: URL

    init(_ answers: String..., errors: String = "", status: Int32 = 0, before: String = ":") throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("fake gh \(UUID().uuidString)")
        tool = folder.appendingPathComponent("gh")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, answer) in answers.enumerated() {
            try Data(answer.utf8).write(to: folder.appendingPathComponent("answer-\(index + 1)"))
        }
        try Data(errors.utf8).write(to: folder.appendingPathComponent("errors"))
        let script = """
        #!/bin/sh
        here=$(dirname "$0")
        number=1
        while [ -e "$here/arguments-$number" ]; do number=$((number + 1)); done
        printf '%s\\0' "$@" > "$here/arguments-$number"
        env > "$here/environment-$number"
        pwd -P > "$here/directory-$number"
        \(before)
        [ -e "$here/answer-$number" ] && cat "$here/answer-$number"
        cat "$here/errors" >&2
        exit \(status)
        """
        try Data(script.utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    var calls: [Call] {
        var found: [Call] = []
        while let data = try? Data(contentsOf: folder.appendingPathComponent("arguments-\(found.count + 1)")) {
            let number = found.count + 1
            let arguments = data.split(separator: 0, omittingEmptySubsequences: false).dropLast().map { String(decoding: $0, as: UTF8.self) }
            found.append(Call(
                arguments: arguments,
                environment: Set(read("environment-\(number)").components(separatedBy: "\n")),
                directory: read("directory-\(number)").trimmingCharacters(in: .newlines)
            ))
        }
        return found
    }

    private func read(_ name: String) -> String {
        (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
    }
}
