import Foundation
import HarnessDBus
@testable import HarnessLinux
import Testing

struct SecretServiceTests {
    @Test func anItemIsFiledByOwnerAndAddress() throws {
        let filed = try #require(SecretService(owner: "dev").attributes("http://localhost:8000/v1").elements)
        #expect(filed.count == 3)
        #expect(SecretService(owner: "dev").attributes("a") != SecretService(owner: "release").attributes("a"))
    }

    /// Runs only in a private desktop with an unlocked keyring, which the variable says there is.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OTTO_TEST_KEYRING"] == "1"))
    func aKeyIsKeptChangedAndForgotten() async throws {
        let (store, other) = (SecretService(owner: "test"), SecretService(owner: "other"))
        let address = "http://localhost:8000/v1"
        #expect(await store.problem() == nil)
        #expect(try await store.key(for: address) == nil)
        try await store.keep("first", for: address)
        try await store.keep("second", for: address)
        #expect(try await store.key(for: address) == "second")
        #expect(await store.standing(of: address) == .readable)
        #expect(await store.addresses() == [address])
        #expect(await other.addresses().isEmpty)
        #expect(try await store.key(for: "http://localhost:9000/v1") == nil)
        #expect(try await other.key(for: address) == nil)
        try await store.keep("", for: address)
        #expect(try await store.key(for: address) == nil)
        #expect(await store.standing(of: address) == .none)
        #expect(await store.addresses().isEmpty)
    }
}
