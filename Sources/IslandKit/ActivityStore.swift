struct ActivityStore {
    private(set) var activities: [Activity] = []

    var primary: Activity? { activities.first }
    var secondary: Activity? { activities.dropFirst().first }

    mutating func upsert(_ change: Activity) {
        guard let index = activities.firstIndex(where: { $0.id == change.id }) else {
            insert(change)
            return
        }
        let updated = activities[index].merged(with: change)
        guard updated.priority == activities[index].priority else {
            activities.remove(at: index)
            insert(updated)
            return
        }
        activities[index] = updated
    }

    mutating func promote(_ id: String) {
        guard let index = activities.firstIndex(where: { $0.id == id }) else { return }
        insert(activities.remove(at: index))
    }

    mutating func remove(_ id: String) {
        activities.removeAll { $0.id == id }
    }

    mutating func removeAll() {
        activities.removeAll()
    }

    private mutating func insert(_ activity: Activity) {
        let rank = activity.priority ?? 0
        let index = activities.firstIndex { ($0.priority ?? 0) <= rank } ?? activities.endIndex
        activities.insert(activity, at: index)
    }
}
