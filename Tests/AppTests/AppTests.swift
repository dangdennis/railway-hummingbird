@testable import App
import FluentPostgresDriver
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@Suite("Hummingbird App Tests", .serialized)
struct AppSwiftTests {
    private var testDatabase: SQLPostgresConfiguration {
        .init(
            hostname: ProcessInfo.processInfo.environment["TEST_DATABASE_HOST"] ?? "127.0.0.1",
            port: ProcessInfo.processInfo.environment["TEST_DATABASE_PORT"].flatMap(Int.init) ?? 5433,
            username: "tester",
            password: "tester",
            database: "hummingbird_test",
            tls: .disable
        )
    }

    struct TestArguments: AppArguments {
        var hostname: String { "localhost" }
        var port: Int { 8080 }
    }

    private struct TodoResponse: Decodable {
        let id: UUID
        let title: String
        let completed: Bool
        let url: String
    }

    @Test("Health check")
    func health() async throws {
        let app = try await buildApplication(TestArguments(), database: testDatabase)
        try await app.test(.router) { client in
            try await client.execute(uri: "/health", method: .get) { response in
                #expect(response.status == .ok)
            }
        }
    }

    @Test("Create, list, update, fetch and delete a todo")
    func todoLifecycle() async throws {
        let app = try await buildApplication(TestArguments(), database: testDatabase)
        try await app.test(.router) { client in
            let todo = try await client.execute(
                uri: "/api/todos",
                method: .post,
                headers: [.contentType: "application/json"],
                body: ByteBuffer(string: #"{"title":"Write tests"}"#)
            ) { response in
                try #require(response.status == .created)
                return try JSONDecoder().decode(TodoResponse.self, from: response.body)
            }
            let uri = "/api/todos/\(todo.id)"
            #expect(todo.title == "Write tests")
            #expect(!todo.completed)
            #expect(todo.url == "http://localhost\(uri)")

            try await client.execute(uri: "/api/todos", method: .get) { response in
                #expect(response.status == .ok)
                let todos = try JSONDecoder().decode([TodoResponse].self, from: response.body)
                #expect(todos.contains { $0.id == todo.id })
            }

            try await client.execute(
                uri: uri,
                method: .patch,
                headers: [.contentType: "application/json"],
                body: ByteBuffer(string: #"{"title":"Tests written","completed":true}"#)
            ) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: uri, method: .get) { response in
                #expect(response.status == .ok)
                let updated = try JSONDecoder().decode(TodoResponse.self, from: response.body)
                #expect(updated.title == "Tests written")
                #expect(updated.completed)
            }

            try await client.execute(uri: uri, method: .delete) { response in
                #expect(response.status == .ok)
            }
            try await client.execute(uri: uri, method: .get) { response in
                #expect(response.status == .noContent)
            }
        }
    }

    @Test("Editing a missing todo returns 404")
    func editMissingTodo() async throws {
        let app = try await buildApplication(TestArguments(), database: testDatabase)
        try await app.test(.router) { client in
            try await client.execute(
                uri: "/api/todos/\(UUID())",
                method: .patch,
                headers: [.contentType: "application/json"],
                body: ByteBuffer(string: #"{"completed":true}"#)
            ) { response in
                #expect(response.status == .notFound)
            }
        }
    }
}
