import Foundation

enum Recipe {
    private static let beside = ["node_modules": "package.json", "target": "Cargo.toml", ".build": "Package.swift"]

    static func proof(for path: String, in root: String) -> String? {
        let folder = root + "/" + path
        guard DiskPath.isRealDirectory(folder) else { return nil }
        let name = DiskPath.name(of: path)
        if name == ".venv", isFile(folder + "/pyvenv.cfg") { return "pyvenv.cfg" }
        guard let proof = beside[name], isFile(DiskPath.parent(of: folder) + "/" + proof) else { return nil }
        return proof
    }

    private static func isFile(_ path: String) -> Bool { DiskPath.information(path).map { $0.st_mode & S_IFMT == S_IFREG } ?? false }
}
