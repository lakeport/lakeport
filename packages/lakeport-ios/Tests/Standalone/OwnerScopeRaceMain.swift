import Foundation

@main struct OwnerScopeTests {
    static func main() {
        let closed = LakeportOwnerScope(); closed.close()
        var count = 0
        let late = closed.register { count += 1 }
        precondition(count == 1 && !late.isActive && !late.finish())
        closed.close(); precondition(count == 1)
        for _ in 0..<1000 {
            let owner = LakeportOwnerScope()
            let lock = NSLock()
            var outcomes = 0
            let token = owner.register { lock.lock(); outcomes += 1; lock.unlock() }
            DispatchQueue.concurrentPerform(iterations: 2) { i in
                if i == 0 { if token.finish() { lock.lock(); outcomes += 1; lock.unlock() } }
                else { owner.close() }
            }
            precondition(outcomes == 1 && !token.isActive)
        }
        for _ in 0..<1000 {
            let owner = LakeportOwnerScope()
            let lock = NSLock()
            var outcomes = 0
            DispatchQueue.concurrentPerform(iterations: 2) { i in
                if i == 0 { _ = owner.register { lock.lock(); outcomes += 1; lock.unlock() } }
                else { owner.close() }
            }
            owner.close()
            precondition(outcomes == 1)
        }
        let owner = LakeportOwnerScope()
        let token = owner.register { preconditionFailure("unregistered callback ran") }
        token.unregister(); token.unregister(); owner.close()
        print("PASS production Swift owner scope: terminal and register/revoke races, idempotence")
    }
}
