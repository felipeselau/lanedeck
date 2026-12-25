import Foundation

struct ServerProgram {
    var name: String

    init(_ arguments: ProcessArguments) {
        name = (arguments.executable as NSString).lastPathComponent
    }

    func isTool(listeningOn ports: [Int]) -> Bool { false }
}
