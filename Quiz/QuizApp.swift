//
//  QuizApp.swift
//  Quiz
//
//  Created by Shunmugavelu, Vinoth on 3/2/26.
//

import SwiftUI
import SwiftData

@main
struct QuizApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            Item.self,
            QuizQuestionEntity.self,
            PlayerProfileEntity.self,
        ])
        let modelConfiguration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            // Recover from incompatible local store migrations by resetting local store files.
            clearDefaultStoreFiles()
            do {
                return try ModelContainer(for: schema, configurations: [modelConfiguration])
            } catch {
                fatalError("Could not create ModelContainer after reset: \(error)")
            }
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)
    }

    private static func clearDefaultStoreFiles() {
        let fileManager = FileManager.default
        guard let appSupportDirectory = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }

        let storeURL = appSupportDirectory.appendingPathComponent("default.store")
        let candidateURLs = [
            storeURL,
            storeURL.appendingPathExtension("shm"),
            storeURL.appendingPathExtension("wal")
        ]

        for url in candidateURLs {
            if fileManager.fileExists(atPath: url.path) {
                try? fileManager.removeItem(at: url)
            }
        }
    }
}
