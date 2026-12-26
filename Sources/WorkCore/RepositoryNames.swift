import Foundation

extension Repository {
    public init(at commonDirectory: String) {
        self.init(commonDirectory: commonDirectory, name: "")
        let last = (folder as NSString).lastPathComponent
        name = last.hasSuffix(".git") ? String(last.dropLast(4)) : last
    }
}

public enum RepositoryNames {
    public static func distinct(_ repositories: [Repository]) -> [Repository.ID: String] {
        var names: [Repository.ID: String] = [:]
        let known = Dictionary(repositories.map { ($0.id, $0) }) { first, _ in first }.values
        for alike in Dictionary(grouping: known, by: { $0.name.lowercased() }).values {
            for repository in alike {
                let others = alike.filter { $0.id != repository.id }
                var above = Array(repository.folder.split(separator: "/").map(String.init).dropLast())
                var name = repository.name
                var depth = 0
                while let folder = above.popLast(), others.contains(where: { ends($0, with: repository, depth: depth) }) {
                    name = folder + "/" + name
                    depth += 1
                }
                names[repository.id] = name
            }
        }
        return names
    }

    private static func ends(_ other: Repository, with repository: Repository, depth: Int) -> Bool {
        func tail(_ repository: Repository) -> [String] {
            repository.folder.split(separator: "/").dropLast().suffix(depth).map { $0.lowercased() }
        }
        return tail(other) == tail(repository)
    }
}
