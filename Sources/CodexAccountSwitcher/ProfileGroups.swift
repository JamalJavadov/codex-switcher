import Foundation

struct ProfileGroups {
    let identities: [UUID: CodexAccountIdentity]

    func duplicates(of id: UUID) -> Set<UUID> {
        guard let key = identities[id]?.key else { return [] }
        return Set(identities.compactMap { $0.value.key == key ? $0.key : nil })
    }

    func sharedWorkspaceCount(for id: UUID) -> Int {
        guard let key = identities[id]?.key else { return 0 }
        return Set(identities.values.compactMap(\.key).filter { $0.workspace == key.workspace }).count
    }

    func usageTargets(_ profiles: [AccountProfile], active: UUID?) -> [AccountProfile] {
        var workspaces = Set<String>()
        let ordered = profiles.filter { $0.id == active } + profiles.filter { $0.id != active }
        return ordered.filter {
            guard let workspace = identities[$0.id]?.key?.workspace else { return false }
            return workspaces.insert(workspace).inserted
        }
    }
}
