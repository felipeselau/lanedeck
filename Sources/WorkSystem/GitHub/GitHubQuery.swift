struct GitHubQuery {
    var arguments: [String]

    init(_ names: [String], owner: String, name: String) {
        var declared = ["$owner: String!", "$name: String!"]
        var asked: [String] = []
        var values = [("owner", owner), ("name", name)]
        for (index, branch) in names.enumerated() {
            declared += ["$b\(index): String!", "$r\(index): String!"]
            values += [("b\(index)", branch), ("r\(index)", "refs/heads/\(branch)")]
            asked.append("""
            p\(index): pullRequests(headRefName: $b\(index), first: 5, orderBy: {field: UPDATED_AT, direction: DESC}) { nodes { ...pull } }
            r\(index): ref(qualifiedName: $r\(index)) { target { ...checks } }
            """)
        }
        let text = """
        query(\(declared.joined(separator: ", "))) {
        repository(owner: $owner, name: $name) {
        \(asked.joined(separator: "\n"))
        }
        }
        \(Self.fragments)
        """
        arguments = ["api", "graphql", "--hostname", "github.com", "-f", "query=\(text)"]
        for (key, value) in values { arguments += ["-f", "\(key)=\(value)"] }
    }

    private static let fragments = """
    fragment pull on PullRequest {
    number title url state isDraft headRefOid baseRefName isCrossRepository reviewDecision mergeable
    commits(last: 1) { nodes { commit { ...checks } } }
    }
    fragment checks on Commit {
    oid
    statusCheckRollup { state contexts(first: 100) { nodes {
    __typename
    ... on CheckRun { name conclusion startedAt checkSuite { workflowRun { event workflow { name } } } }
    ... on StatusContext { context state }
    } } }
    }
    """
}
