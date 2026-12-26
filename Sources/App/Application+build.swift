import FluentPostgresDriver
import Foundation
import Hummingbird
import HummingbirdFluent

public protocol AppArguments {
    var hostname: String { get }
    var port: Int { get }
}

func buildApplication(
    _ arguments: some AppArguments,
    database: SQLPostgresConfiguration? = nil
) async throws -> some ApplicationProtocol {
    let logger = Logger(label: "todos-fluent")
    let fluent = Fluent(logger: logger)

    let postgresConfig = database ?? SQLPostgresConfiguration(
        hostname: ProcessInfo.processInfo.environment["DATABASE_HOST"] ?? "localhost",
        port: ProcessInfo.processInfo.environment["DATABASE_PORT"].flatMap(Int.init) ?? 5432,
        username: ProcessInfo.processInfo.environment["DATABASE_USERNAME"] ?? "hummingbird",
        password: ProcessInfo.processInfo.environment["DATABASE_PASSWORD"] ?? "hummingbird",
        database: ProcessInfo.processInfo.environment["DATABASE_NAME"] ?? "hummingbird",
        tls: .disable
    )

    fluent.databases.use(
        DatabaseConfigurationFactory.postgres(configuration: postgresConfig),
        as: .psql
    )

    await fluent.migrations.add(CreateTodo())

    try await fluent.migrate()

    let router = Router()

    router.add(middleware: LogRequestsMiddleware(.info))

    router.add(middleware: FileMiddleware(logger: logger))
    router.add(
        middleware: CORSMiddleware(
            allowOrigin: .originBased,
            allowHeaders: [.contentType],
            allowMethods: [.get, .options, .post, .delete, .patch]
        ))

    router.get("/") { _, _ in
        return "Welcome to Hummingbird Todos!"
    }

    router.get("/health") { _, _ in
        return HTTPResponse.Status.ok
    }

    TodoController<BasicRequestContext>(fluent: fluent).addRoutes(to: router.group("api/todos"))

    var app = Application(
        router: router,
        configuration: .init(address: .hostname(arguments.hostname, port: arguments.port))
    )
    app.addServices(fluent)
    return app
}
